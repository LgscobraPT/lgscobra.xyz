package com.edde746.plezy.clips

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaFormat
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.PixelCopy
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.ColorInfo
import androidx.media3.common.Format
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.mediacodec.MediaCodecAdapter
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer
import androidx.media3.exoplayer.video.VideoRendererEventListener
import io.flutter.view.TextureRegistry
import java.util.ArrayList

/** One piece of a title at a time, on [texture]. Used on the main thread only. */
@OptIn(UnstableApi::class)
internal class ClipPlayer(
  context: Context,
  private val texture: TextureRegistry.SurfaceProducer,
  private val sources: ProgressiveMediaSource.Factory,
  private val tell: (Map<String, Any?>) -> Unit
) : Player.Listener {
  companion object {
    private const val TAG = "ClipPlayer"

    /** How often the colours of the picture are read, and into how many fields. */
    private const val LIGHT_EVERY_MS = 330L
    private const val LIGHT_COLUMNS = 8
    private const val LIGHT_ROWS = 5

    /** Pixels per field in each direction. */
    private const val LIGHT_GRAIN = 4
  }

  private val main = Handler(Looper.getMainLooper())
  private val loading = ClipLoadControl()
  private val player = ExoPlayer.Builder(context, ClipRenderersFactory(context), sources)
    .setLoadControl(loading)
    .setHandleAudioBecomingNoisy(true)
    .build()

  /** Counts the pieces opened, so that late news of an earlier one is recognised. */
  private var turn = 0
  private var began = C.TIME_UNSET
  private var hasPicture = false
  private var sound = false
  private var lastReport: List<Any?>? = null
  private var nextLight = 0L
  private var readingLight = false
  private var released = false

  init {
    player.addListener(this)
    player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
      .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
      .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
      .build()
    texture.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
      override fun onSurfaceAvailable() = player.setVideoSurface(texture.surface)
      override fun onSurfaceCleanup() = player.setVideoSurface(null)
    })
    player.setVideoSurface(texture.surface)
  }

  val isLoading: Boolean get() = player.isLoading

  fun open(turn: Int, url: String, startMs: Long, lengthMs: Long, aheadMs: Long, play: Boolean, sound: Boolean) {
    this.turn = turn
    began = C.TIME_UNSET
    hasPicture = false
    lastReport = null
    loading.aim(aheadUs = aheadMs * 1000, endUs = (startMs + lengthMs) * 1000)
    setSound(sound)
    player.setMediaSource(KeyframeStartSource(sources.createMediaSource(MediaItem.fromUri(url))), startMs)
    player.playWhenReady = play
    player.prepare()
  }

  fun play() {
    player.playWhenReady = true
  }

  fun pause() {
    player.playWhenReady = false
  }

  /** From the start of the piece. */
  fun again() {
    if (began != C.TIME_UNSET) player.seekTo(began)
    play()
  }

  fun keepAhead(aheadMs: Long) = loading.keepAhead(aheadMs * 1000)

  /** Without sound there is no audio to decode, and nobody else has to stop playing theirs. */
  fun setSound(on: Boolean) {
    if (on == sound) return
    sound = on
    val movie = AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MOVIE).build()
    player.setAudioAttributes(movie, on)
    player.trackSelectionParameters = player.trackSelectionParameters.buildUpon()
      .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, !on)
      .build()
  }

  /** Lets go of the piece, but not of the player. */
  fun close() {
    turn = 0
    hasPicture = false
    player.stop()
    player.clearMediaItems()
  }

  fun release() {
    released = true
    main.removeCallbacksAndMessages(null)
    player.removeListener(this)
    player.release()
    texture.release()
  }

  fun report(kbps: Int) {
    if (turn == 0 || player.playbackState == Player.STATE_IDLE) return
    val report = listOf(player.currentPosition, player.totalBufferedDuration, kbps)
    if (report != lastReport) {
      lastReport = report
      tell("at", "position" to report[0], "ahead" to report[1], "kbps" to kbps)
    }
    if (hasPicture && player.isPlaying) readLight()
  }

  override fun onVideoSizeChanged(size: VideoSize) {
    if (size.width == 0 || size.height == 0) return
    tell("size", "aspect" to size.width.toDouble() * size.pixelWidthHeightRatio / size.height)
  }

  override fun onRenderedFirstFrame() {
    if (began == C.TIME_UNSET) began = player.currentPosition
    if (hasPicture) return
    hasPicture = true
    tell("picture", "position" to player.currentPosition)
    readLight()
  }

  override fun onPlaybackStateChanged(state: Int) {
    when (state) {
      Player.STATE_BUFFERING -> tell("waiting", "waits" to true)
      Player.STATE_READY -> tell("waiting", "waits" to false)
      Player.STATE_ENDED -> tell("ended")
    }
  }

  override fun onPlayerError(error: PlaybackException) = tell("error", "message" to "${error.errorCodeName}: ${error.cause ?: error.message}")

  private fun tell(what: String, vararg more: Pair<String, Any?>) {
    if (turn != 0 && !released) tell(mapOf("what" to what, "turn" to turn, *more))
  }

  /** The colours of the picture as it is now, a few fields of them, to light the page with. */
  private fun readLight() {
    val now = SystemClock.uptimeMillis()
    val surface = texture.surface
    if (readingLight || now < nextLight || !surface.isValid) return
    nextLight = now + LIGHT_EVERY_MS
    readingLight = true
    val turn = turn
    val copy = Bitmap.createBitmap(LIGHT_COLUMNS * LIGHT_GRAIN, LIGHT_ROWS * LIGHT_GRAIN, Bitmap.Config.ARGB_8888)
    try {
      PixelCopy.request(surface, copy, { status ->
        readingLight = false
        if (status == PixelCopy.SUCCESS && turn == this.turn) {
          tell("light", "columns" to LIGHT_COLUMNS, "rows" to LIGHT_ROWS, "rgb" to fieldsOf(copy))
        }
        copy.recycle()
      }, main)
    } catch (e: IllegalArgumentException) {
      // The surface went away between the check and the request.
      Log.w(TAG, "No picture to read", e)
      readingLight = false
    }
  }

  private fun fieldsOf(copy: Bitmap): ByteArray {
    val pixels = IntArray(copy.width * copy.height)
    copy.getPixels(pixels, 0, copy.width, 0, 0, copy.width, copy.height)
    val sums = IntArray(LIGHT_COLUMNS * LIGHT_ROWS * 3)
    for ((i, pixel) in pixels.withIndex()) {
      val field = (i / copy.width / LIGHT_GRAIN * LIGHT_COLUMNS + i % copy.width / LIGHT_GRAIN) * 3
      sums[field] += Color.red(pixel)
      sums[field + 1] += Color.green(pixel)
      sums[field + 2] += Color.blue(pixel)
    }
    return ByteArray(sums.size) { (sums[it] / (LIGHT_GRAIN * LIGHT_GRAIN)).toByte() }
  }
}

/** Has the decoder turn HDR into what a texture of the app can show, where it knows how to. */
@OptIn(UnstableApi::class)
private class ClipRenderersFactory(context: Context) : DefaultRenderersFactory(context) {
  init {
    setEnableDecoderFallback(true)
    setExtensionRendererMode(EXTENSION_RENDERER_MODE_ON)
  }

  override fun buildVideoRenderers(
    context: Context,
    extensionRendererMode: Int,
    mediaCodecSelector: MediaCodecSelector,
    enableDecoderFallback: Boolean,
    eventHandler: Handler,
    eventListener: VideoRendererEventListener,
    allowedVideoJoiningTimeMs: Long,
    out: ArrayList<Renderer>
  ) {
    out.add(
      ClipVideoRenderer(
        MediaCodecVideoRenderer.Builder(context)
          .setCodecAdapterFactory(codecAdapterFactory)
          .setMediaCodecSelector(mediaCodecSelector)
          .setAllowedJoiningTimeMs(allowedVideoJoiningTimeMs)
          .setEnableDecoderFallback(enableDecoderFallback)
          .setEventHandler(eventHandler)
          .setEventListener(eventListener)
          .setMaxDroppedFramesToNotify(MAX_DROPPED_VIDEO_FRAME_COUNT_TO_NOTIFY)
      )
    )
  }
}

@OptIn(UnstableApi::class)
private class ClipVideoRenderer(builder: Builder) : MediaCodecVideoRenderer(builder) {
  override fun getMediaFormat(
    format: Format,
    codecMimeType: String,
    codecMaxValues: CodecMaxValues,
    codecOperatingRate: Float,
    deviceNeedsNoPostProcessWorkaround: Boolean,
    tunnelingAudioSessionId: Int
  ): MediaFormat {
    val mediaFormat = super.getMediaFormat(
      format,
      codecMimeType,
      codecMaxValues,
      codecOperatingRate,
      deviceNeedsNoPostProcessWorkaround,
      tunnelingAudioSessionId
    )
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && ColorInfo.isTransferHdr(format.colorInfo)) {
      mediaFormat.setInteger(MediaFormat.KEY_COLOR_TRANSFER_REQUEST, MediaFormat.COLOR_TRANSFER_SDR_VIDEO)
    }
    return mediaFormat
  }
}
