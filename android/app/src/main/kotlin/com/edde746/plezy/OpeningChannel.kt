package com.edde746.plezy

import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

/**
 * The sound of the app's opening (lib/opening/), and whether this start is one the person made.
 *
 * It stays quiet on a phone that is on silent or vibrate, and while something else is playing.
 */
internal class OpeningChannel(private val activity: Activity) {
  companion object {
    private const val TAG = "OpeningChannel"
    private const val CHANNEL = "com.plezy/opening"
    private const val SOUND = "assets/opening/opening.wav"
    private const val PIECE_MS = 20
    private const val FADE_PIECES = 4
  }

  private class Playing(val begin: Long) {
    @Volatile var stop = false
  }

  private var playing: Playing? = null

  /** Android closed the app while it was in the background and now puts it back as it was. */
  private var restored = false

  fun onCreate(savedInstanceState: Bundle?) {
    restored = savedInstanceState != null
  }

  fun attach(messenger: BinaryMessenger) {
    MethodChannel(messenger, CHANNEL).setMethodCallHandler(::onMethodCall)
  }

  private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "isRestored" -> result.success(restored)

      "play" -> {
        stop()
        if (isWelcome()) {
          val started = Playing(SystemClock.elapsedRealtime())
          playing = started
          thread(name = "opening-sound", priority = Thread.MAX_PRIORITY) {
            try {
              play(started)
            } catch (error: Exception) {
              // The picture goes on without it.
              Log.w(TAG, "The opening has no sound", error)
            }
          }
        }
        result.success(null)
      }

      "stop" -> {
        stop()
        result.success(null)
      }

      else -> result.notImplemented()
    }
  }

  fun stop() {
    playing?.stop = true
    playing = null
  }

  private fun isWelcome(): Boolean {
    val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    return audio.ringerMode == AudioManager.RINGER_MODE_NORMAL && !audio.isMusicActive
  }

  private fun play(playing: Playing) {
    val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(SOUND)
    val wave = WaveFile.read(activity.assets.open(key).use { it.readBytes() }) ?: return
    val channels = if (wave.channels == 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
    val pieceSize = wave.rate * PIECE_MS / 1000 * wave.channels
    val smallest = AudioTrack.getMinBufferSize(wave.rate, channels, AudioFormat.ENCODING_PCM_16BIT)
    if (smallest <= 0) return
    val track = AudioTrack.Builder()
      .setAudioAttributes(
        AudioAttributes.Builder()
          .setUsage(AudioAttributes.USAGE_MEDIA)
          .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
          .build()
      )
      .setAudioFormat(
        AudioFormat.Builder()
          .setSampleRate(wave.rate)
          .setChannelMask(channels)
          .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
          .build()
      )
      .setBufferSizeInBytes(maxOf(smallest, pieceSize * 2 * 4))
      .setTransferMode(AudioTrack.MODE_STREAM)
      .build()
    try {
      if (track.state != AudioTrack.STATE_INITIALIZED) return
      track.play()
      // Getting here took a moment: the sound starts where the picture is now.
      val late = SystemClock.elapsedRealtime() - playing.begin
      var position = (late * wave.rate / 1000).toInt() * wave.channels
      var volume = if (position == 0) 1f else 0f
      var fading = 0
      val piece = ShortArray(pieceSize)
      while (position < wave.samples.size && fading < FADE_PIECES) {
        if (playing.stop) fading++
        val target = 1f - fading.toFloat() / FADE_PIECES
        for (i in piece.indices) {
          val gain = volume + (target - volume) * i / piece.size
          piece[i] = if (position + i < wave.samples.size) (wave.samples[position + i] * gain).toInt().toShort() else 0
        }
        volume = target
        position += pieceSize
        if (track.write(piece, 0, piece.size) < 0) return
      }
      // It still plays out what it was given.
      track.stop()
      Thread.sleep(250)
    } finally {
      track.release()
    }
  }
}

/** The sound in a 16-bit wave file. */
internal class WaveFile(val rate: Int, val channels: Int, val samples: ShortArray) {
  companion object {
    fun read(bytes: ByteArray): WaveFile? {
      val data = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
      if (bytes.size < 12 || name(bytes, 0) != "RIFF") return null
      var rate = 0
      var channels = 0
      var at = 12
      while (at + 8 <= bytes.size) {
        val size = data.getInt(at + 4)
        val start = at + 8
        if (size < 0 || size > bytes.size - start) return null
        when (name(bytes, at)) {
          "fmt " -> {
            if (size < 16 || data.getShort(start).toInt() != 1 || data.getShort(start + 14).toInt() != 16) return null
            channels = data.getShort(start + 2).toInt()
            rate = data.getInt(start + 4)
          }

          "data" -> {
            if (rate <= 0 || channels !in 1..2) return null
            val samples = ShortArray(size / 2)
            data.position(start)
            data.asShortBuffer().get(samples)
            return WaveFile(rate, channels, samples)
          }
        }
        at = start + size + (size and 1)
      }
      return null
    }

    private fun name(bytes: ByteArray, at: Int) = String(bytes, at, 4, Charsets.US_ASCII)
  }
}
