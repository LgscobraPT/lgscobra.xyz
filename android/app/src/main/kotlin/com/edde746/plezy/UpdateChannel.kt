package com.edde746.plezy

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Hands a downloaded update to Android's installer, which asks the person before it acts. */
internal class UpdateChannel(private val activity: Activity) {
  companion object {
    private const val CHANNEL = "com.plezy/updates"
    private const val APK = "application/vnd.android.package-archive"
  }

  fun attach(messenger: BinaryMessenger) {
    MethodChannel(messenger, CHANNEL).setMethodCallHandler(::onMethodCall)
  }

  private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    val path = call.argument<String>("path")
    if (call.method != "install" || path == null) {
      result.notImplemented()
      return
    }
    val uri = FileProvider.getUriForFile(activity, "xyz.lgscobra.app.fileprovider", File(path))
    val intent = Intent(Intent.ACTION_VIEW)
      .setDataAndType(uri, APK)
      .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    try {
      activity.startActivity(intent)
      result.success(null)
    } catch (error: ActivityNotFoundException) {
      result.error("NO_INSTALLER", error.message, null)
    }
  }
}
