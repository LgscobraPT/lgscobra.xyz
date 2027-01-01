package com.edde746.plezy.exoplayer

import android.text.SpannableString
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.UpdateAppearance
import androidx.annotation.OptIn
import androidx.media3.common.text.Cue
import androidx.media3.common.util.UnstableApi

/**
 * A light around the letters of subtitles, for the styles with a soft edge.
 *
 * [reach] is measured like mpv's outline and blur, in parts of a picture 720 high.
 */
@OptIn(UnstableApi::class)
internal class SubtitleGlow(private val reach: Float, private val color: Int) {

  fun on(cues: List<Cue>, viewHeight: Int): List<Cue> {
    val radius = reach * viewHeight / 720f
    if (radius <= 0f) return cues
    return cues.map { cue ->
      val text = cue.text ?: return@map cue
      val lit = SpannableString(text)
      lit.setSpan(Light(radius, color), 0, lit.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
      cue.buildUpon().setText(lit).build()
    }
  }

  private class Light(private val radius: Float, private val color: Int) :
    CharacterStyle(),
    UpdateAppearance {
    override fun updateDrawState(paint: TextPaint) {
      paint.setShadowLayer(radius, 0f, 0f, color)
    }
  }
}
