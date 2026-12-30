package com.edde746.plezy.clips

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.mkv.MatroskaExtractor
import com.edde746.plezy.exoplayer.CuelessSeekExtractorWrapper
import com.edde746.plezy.exoplayer.ExoPlayerCore
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry

/**
 * Small players for the pages one swipes through (lib/swipe/clip_player.dart).
 *
 * Each draws on a texture of its own, so its picture moves along with its page,
 * and the piece of the next title can be ready before anyone gets to it.
 */
@OptIn(UnstableApi::class)
class ClipPlayersPlugin :
  FlutterPlugin,
  MethodChannel.MethodCallHandler {
  companion object {
    private const val CHANNEL = "com.plezy/clips"
    private const val TICK_MS = 250L

    /** Asks the loader this often whether to go on; by default once a megabyte, seconds on a slow line. */
    private const val LOADING_STEP_BYTES = 64 * 1024
  }

  private val main = Handler(Looper.getMainLooper())
  private val players = LinkedHashMap<Long, ClipPlayer>()
  private val line = LineSpeed()
  private lateinit var context: Context
  private lateinit var textures: TextureRegistry
  private var channel: MethodChannel? = null
  private val sources by lazy { mediaSources() }

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    context = binding.applicationContext
    textures = binding.textureRegistry
    channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    channel?.setMethodCallHandler(null)
    channel = null
    main.removeCallbacksAndMessages(null)
    players.values.forEach { it.release() }
    players.clear()
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    if (call.method == "create") {
      val texture = textures.createSurfaceProducer()
      val id = texture.id()
      players[id] = ClipPlayer(context, texture, sources) { event -> channel?.invokeMethod("event", event + ("id" to id)) }
      if (players.size == 1) main.postDelayed(::tick, TICK_MS)
      result.success(id)
      return
    }
    val id = call.argument<Number>("id")?.toLong()
    // It may have been let go in the meantime.
    val player = players[id] ?: return result.success(null)
    when (call.method) {
      "open" -> player.open(
        turn = call.argument<Int>("turn")!!,
        url = call.argument<String>("url")!!,
        startMs = call.argument<Number>("start")!!.toLong(),
        lengthMs = call.argument<Number>("length")!!.toLong(),
        aheadMs = call.argument<Number>("ahead")!!.toLong(),
        play = call.argument<Boolean>("play")!!,
        sound = call.argument<Boolean>("sound")!!
      )
      "play" -> player.play()
      "pause" -> player.pause()
      "again" -> player.again()
      "ahead" -> player.keepAhead(call.argument<Number>("ahead")!!.toLong())
      "sound" -> player.setSound(call.argument<Boolean>("on")!!)
      "close" -> player.close()
      "release" -> {
        players.remove(id)
        player.release()
      }
      else -> return result.notImplemented()
    }
    result.success(null)
  }

  private fun tick() {
    if (players.isEmpty()) return
    line.measure(loading = players.values.any { it.isLoading })
    players.values.forEach { it.report(line.kbps) }
    main.postDelayed(::tick, TICK_MS)
  }

  private fun mediaSources(): ProgressiveMediaSource.Factory {
    val http = ExoPlayerCore.httpDataSourceFactory(context)
    val extractors = ExtractorsFactory {
      DefaultExtractorsFactory().createExtractors()
        .map { if (it is MatroskaExtractor) CuelessSeekExtractorWrapper(it) else it }
        .toTypedArray()
    }
    return ProgressiveMediaSource.Factory(DefaultDataSource.Factory(context, http).setTransferListener(line), extractors)
      .setContinueLoadingCheckIntervalBytes(LOADING_STEP_BYTES)
  }
}
