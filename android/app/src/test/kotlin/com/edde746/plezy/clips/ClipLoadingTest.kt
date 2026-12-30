package com.edde746.plezy.clips

import android.app.Activity
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.ExoPlayer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ClipLoadingTest {
  /** The interface throws for whatever a load control leaves out, so a real player has to run on it. */
  @Test
  fun aPlayerRunsOnTheLoadControl() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val player = ExoPlayer.Builder(activity).setLoadControl(ClipLoadControl()).build()
    try {
      player.setMediaItem(MediaItem.fromUri("asset:///nothing"))
      player.prepare()
      assertEquals(Player.STATE_BUFFERING, player.playbackState)
      player.stop()
    } finally {
      player.release()
    }
  }

  private var time = 0L
  private val line = LineSpeed { time }

  private fun arrive(bytes: Int, network: Boolean = true) {
    val activity = Robolectric.buildActivity(Activity::class.java).get()
    line.onBytesTransferred(DefaultDataSource.Factory(activity).createDataSource(), DataSpec(Uri.EMPTY), network, bytes)
  }

  private fun stretch(bytes: Int, loading: Boolean = true) {
    if (bytes > 0) arrive(bytes)
    time += 250
    line.measure(loading)
  }

  @Test
  fun theLineIsMeasuredOnlyWhileItIsKeptBusy() {
    stretch(bytes = 20_000)
    assertEquals("the first stretch was not all loading", 0, line.kbps)
    stretch(bytes = 62_500)
    assertEquals(2000, line.kbps)
    // Nothing is asked for, or the server takes its time.
    stretch(bytes = 0)
    stretch(bytes = 1_000, loading = false)
    assertEquals(2000, line.kbps)
  }

  @Test
  fun oneOddStretchDoesNotDecide() {
    stretch(bytes = 62_500)
    stretch(bytes = 62_500)
    stretch(bytes = 6_250)
    assertTrue("${line.kbps}", line.kbps in 1400..1700)
    repeat(12) { stretch(bytes = 6_250) }
    assertTrue("${line.kbps}", line.kbps in 180..300)
  }

  @Test
  fun whatComesFromTheDeviceSaysNothingAboutTheLine() {
    repeat(3) {
      arrive(62_500, network = false)
      time += 250
      line.measure(loading = true)
    }
    assertEquals(0, line.kbps)
  }
}
