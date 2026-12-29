package com.edde746.plezy

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import dev.fluttercommunity.plus.device_info.DeviceInfoPlusPlugin
import dev.fluttercommunity.plus.packageinfo.PackageInfoPlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** The notifications about new episodes, and the check that runs while the app is closed. */
internal object EpisodeAlerts {
  const val METHOD_CHANNEL = "com.plezy/episode_alerts"
  private const val NOTIFICATION_CHANNEL = "episode_alerts"
  private const val WORK = "episode_alerts"
  private const val HOURS_BETWEEN_CHECKS = 1L

  fun show(context: Context, call: MethodCall) {
    val link = call.argument<String>("link") ?: return
    val manager = NotificationManagerCompat.from(context)
    if (!manager.areNotificationsEnabled()) return
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      // Creating it again only takes over the name, in the language of now.
      manager.createNotificationChannel(
        NotificationChannel(
          NOTIFICATION_CHANNEL,
          call.argument<String>("channel"),
          NotificationManager.IMPORTANCE_DEFAULT
        )
      )
    }
    // DeepLinkPlugin hands the link to Dart, whether this starts the app or not.
    val open = Intent(Intent.ACTION_VIEW, Uri.parse(link), context, PlezyActivity::class.java)
      .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    val body = call.argument<String>("body")
    val notification = NotificationCompat.Builder(context, NOTIFICATION_CHANNEL)
      .setSmallIcon(R.drawable.ic_stat_notification)
      .setContentTitle(call.argument<String>("title"))
      .setContentText(body)
      .setStyle(NotificationCompat.BigTextStyle().bigText(body))
      .setContentIntent(
        PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
      )
      .setAutoCancel(true)
      .build()
    try {
      // One per link: later episodes of a series replace its earlier notice.
      manager.notify(link, 0, notification)
    } catch (error: SecurityException) {
      Log.w("EpisodeAlerts", "Not allowed to notify", error)
    }
  }

  fun setBackgroundChecks(context: Context, enabled: Boolean) {
    val work = WorkManager.getInstance(context)
    if (!enabled) {
      work.cancelUniqueWork(WORK)
      return
    }
    val request = PeriodicWorkRequestBuilder<EpisodeAlertsWorker>(HOURS_BETWEEN_CHECKS, TimeUnit.HOURS)
      .setInitialDelay(HOURS_BETWEEN_CHECKS, TimeUnit.HOURS)
      .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
      .build()
    work.enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, request)
  }
}

internal class EpisodeAlertsChannel(private val activity: Activity) {
  fun attach(messenger: BinaryMessenger) {
    MethodChannel(messenger, EpisodeAlerts.METHOD_CHANNEL).setMethodCallHandler { call, result ->
      when (call.method) {
        "show" -> EpisodeAlerts.show(activity.applicationContext, call)
        "setBackgroundChecks" ->
          EpisodeAlerts.setBackgroundChecks(activity.applicationContext, call.arguments == true)
        "askPermission" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
          activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 0)
        }
        else -> {
          result.notImplemented()
          return@setMethodCallHandler
        }
      }
      result.success(null)
    }
  }
}

/**
 * Looks for new episodes while the app is closed: runs `checkEpisodesInBackground`
 * of `lib/main.dart` in an engine without a screen.
 */
internal class EpisodeAlertsWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
  companion object {
    private const val DART_FUNCTION = "checkEpisodesInBackground"
    private val LONGEST_CHECK = TimeUnit.MINUTES.toMillis(5)

    /** The app looks by itself while it is on the screen. */
    @Volatile
    var appVisible = false
  }

  override suspend fun doWork(): Result = withContext(Dispatchers.Main) {
    if (appVisible) return@withContext Result.success()
    val loader = FlutterInjector.instance().flutterLoader()
    loader.startInitialization(applicationContext)
    loader.ensureInitializationComplete(
      applicationContext,
      FlutterEngineArguments.of(applicationContext).toTypedArray()
    )
    // Only the plugins the check needs: others, such as the downloader, expect
    // to belong to the app's own engine.
    val engine = FlutterEngine(applicationContext, null, false)
    try {
      engine.plugins.add(SharedPreferencesPlugin())
      engine.plugins.add(PackageInfoPlugin())
      engine.plugins.add(DeviceInfoPlusPlugin())
      val finished = CompletableDeferred<Unit>()
      MethodChannel(engine.dartExecutor.binaryMessenger, EpisodeAlerts.METHOD_CHANNEL)
        .setMethodCallHandler { call, result ->
          when (call.method) {
            "show" -> {
              EpisodeAlerts.show(applicationContext, call)
              result.success(null)
            }
            "finished" -> {
              result.success(null)
              finished.complete(Unit)
            }
            else -> result.notImplemented()
          }
        }
      engine.dartExecutor.executeDartEntrypoint(
        DartExecutor.DartEntrypoint(loader.findAppBundlePath(), DART_FUNCTION)
      )
      withTimeoutOrNull(LONGEST_CHECK) { finished.await() }
    } finally {
      engine.destroy()
    }
    // The next hour tries again on its own.
    Result.success()
  }
}
