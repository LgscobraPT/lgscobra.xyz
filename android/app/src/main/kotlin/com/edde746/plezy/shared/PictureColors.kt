package com.edde746.plezy.shared

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.PixelCopy
import android.view.Surface
import android.view.SurfaceView
import kotlin.math.roundToInt

/**
 * The colours of a playing picture, a few fields across and down, for the
 * light the app paints around it. The film itself is only looked at: it keeps
 * its own surface, its decoder and its HDR.
 */
internal object PictureColors {
  private const val TAG = "PictureColors"

  /** Pixels looked at for each field, across and down. */
  private const val GRAIN = 4

  private val main = Handler(Looper.getMainLooper())

  /** Red, green and blue of each field, row by row, or null where there is no picture to read. */
  fun read(surface: Surface?, part: Rect?, columns: Int, rows: Int, onRead: (ByteArray?) -> Unit) {
    if (surface == null || !surface.isValid || columns <= 0 || rows <= 0) return onRead(null)
    val copy = Bitmap.createBitmap(columns * GRAIN, rows * GRAIN, Bitmap.Config.ARGB_8888)
    try {
      PixelCopy.request(surface, part, copy, { status ->
        onRead(if (status == PixelCopy.SUCCESS) fieldsOf(copy, columns, rows) else null)
        copy.recycle()
      }, main)
    } catch (e: IllegalArgumentException) {
      // The surface went away between the check and the request.
      Log.w(TAG, "No picture to read", e)
      copy.recycle()
      onRead(null)
    }
  }

  /**
   * Reads what [view] shows. Where the bars are part of its surface, [aspect]
   * is the picture's own shape inside it; null where the view is the picture.
   * Answers with the fields and the shape of the picture they are from.
   */
  fun read(view: SurfaceView?, aspect: Double?, columns: Int, rows: Int, onRead: (Map<String, Any>?) -> Unit) {
    if (view == null || view.width <= 0 || view.height <= 0) return onRead(null)
    val frame = view.holder.surfaceFrame
    val part = aspect?.let { pictureIn(frame.width(), frame.height(), it) ?: return onRead(null) }
    val shape = aspect ?: (view.width.toDouble() / view.height)
    read(view.holder.surface, part?.let { Rect(it[0], it[1], it[2], it[3]) }, columns, rows) { rgb ->
      onRead(rgb?.let { mapOf("rgb" to it, "aspect" to shape) })
    }
  }

  /** Left, top, right and bottom of a picture of [aspect] shown whole in the middle of a window. */
  fun pictureIn(width: Int, height: Int, aspect: Double): IntArray? {
    if (width <= 0 || height <= 0 || !aspect.isFinite() || aspect <= 0) return null
    val across = minOf(width, (height * aspect).roundToInt()).coerceAtLeast(1)
    val down = minOf(height, (width / aspect).roundToInt()).coerceAtLeast(1)
    val left = (width - across) / 2
    val top = (height - down) / 2
    return intArrayOf(left, top, left + across, top + down)
  }

  private fun fieldsOf(copy: Bitmap, columns: Int, rows: Int): ByteArray {
    val pixels = IntArray(copy.width * copy.height)
    copy.getPixels(pixels, 0, copy.width, 0, 0, copy.width, copy.height)
    return average(pixels, columns, rows)
  }

  fun average(pixels: IntArray, columns: Int, rows: Int): ByteArray {
    val across = columns * GRAIN
    val sums = IntArray(columns * rows * 3)
    for ((i, pixel) in pixels.withIndex()) {
      val field = (i / across / GRAIN * columns + i % across / GRAIN) * 3
      sums[field] += Color.red(pixel)
      sums[field + 1] += Color.green(pixel)
      sums[field + 2] += Color.blue(pixel)
    }
    return ByteArray(sums.size) { (sums[it] / (GRAIN * GRAIN)).toByte() }
  }
}
