package com.edde746.plezy.shared

import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.PixelCopy
import android.view.SurfaceView
import java.nio.ByteBuffer

/**
 * Small copies of what the film shows, for the scenes on the pause screen.
 *
 * The compositor shrinks the picture while it copies it, so the player's own
 * work goes on untouched. Subtitles lie on a plane of their own and stay out.
 */
internal object PictureCapture {
  private const val TAG = "PictureCapture"

  /**
   * Answers on the main thread with `width`, `height` and `rgba`, or with null
   * while there is no picture to copy. Call it on the main thread.
   */
  fun capture(view: SurfaceView?, longestSide: Int, onDone: (Map<String, Any>?) -> Unit) {
    val size = view?.let { sizeFor(it.width, it.height, longestSide) }
    if (view == null || size == null || !view.holder.surface.isValid) {
      onDone(null)
      return
    }
    try {
      // Twice the size, halved below: smoother than one large step.
      val copy = Bitmap.createBitmap(size.first * 2, size.second * 2, Bitmap.Config.ARGB_8888)
      PixelCopy.request(view, copy, { status ->
        onDone(if (status == PixelCopy.SUCCESS) answer(copy, size.first, size.second) else null)
        copy.recycle()
      }, Handler(Looper.getMainLooper()))
    } catch (e: IllegalArgumentException) {
      // The surface went away between the check and the request.
      Log.w(TAG, "No picture to copy", e)
      onDone(null)
    }
  }

  /** The size of the copy, its longer side at most [longestSide]. Null while the view has none. */
  fun sizeFor(width: Int, height: Int, longestSide: Int): Pair<Int, Int>? {
    if (width <= 0 || height <= 0 || longestSide <= 0) return null
    val longest = maxOf(width, height)
    val wanted = minOf(longestSide, longest)
    return Pair(maxOf(1, width * wanted / longest), maxOf(1, height * wanted / longest))
  }

  private fun answer(copy: Bitmap, width: Int, height: Int): Map<String, Any> {
    val small = Bitmap.createScaledBitmap(copy, width, height, true)
    val pixels = ByteBuffer.allocate(small.byteCount)
    small.copyPixelsToBuffer(pixels)
    if (small !== copy) small.recycle()
    return mapOf("width" to width, "height" to height, "rgba" to pixels.array())
  }
}
