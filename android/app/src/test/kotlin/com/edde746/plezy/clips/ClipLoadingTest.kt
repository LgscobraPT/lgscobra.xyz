package com.edde746.plezy.clips

import android.app.Activity
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.ExoPlayer
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@RunWith(RobolectricTestRunner::class)
class ClipLoadingTest {
  /** The interface throws for whatever a load control leaves out, so a real player has to run on it. */
  @Test
  fun aPlayerRunsOnTheLoadControl() {
    val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
    val player = ExoPlayer.Builder(activity).setLoadControl(ClipLoadControl(LineSpeed())).build()
    try {
      player.setMediaItem(MediaItem.fromUri("asset:///nothing"))
      player.prepare()
      assertEquals(Player.STATE_BUFFERING, player.playbackState)
      player.stop()
    } finally {
      player.release()
    }
  }

  private var time = 1L
  private val line = LineSpeed { time }
  private val network = DefaultDataSource.Factory(RuntimeEnvironment.getApplication()).createDataSource()
  private val film = DataSpec(Uri.EMPTY)

  /** [bytes] arrive evenly over [ms]. */
  private fun arrive(bytes: Int, ms: Int, fromNetwork: Boolean = true) {
    repeat(ms / 10) {
      time += 10_000_000
      line.onBytesTransferred(network, film, fromNetwork, bytes / (ms / 10))
    }
  }

  @Test
  fun aSlowLineIsMeasured() {
    line.wants(this, true)
    arrive(100_000, ms = 500)
    assertEquals("too little to go by", 0, line.kbps)
    arrive(100_000, ms = 500)
    assertEquals(1600.0, line.kbps.toDouble(), 30.0)
  }

  @Test
  fun aFastLineIsMeasuredFromOneBurst() {
    line.wants(this, true)
    arrive(750_000, ms = 100)
    assertEquals(60_000.0, line.kbps.toDouble(), 2000.0)
  }

  @Test
  fun waitingForAnAnswerDoesNotCount() {
    line.wants(this, true)
    repeat(4) {
      line.onTransferInitializing(network, film, true)
      time += 700_000_000
      arrive(8_000, ms = 10)
    }
    assertEquals(0, line.kbps)
    line.onTransferInitializing(network, film, true)
    time += 700_000_000
    arrive(300_000, ms = 100)
    assertEquals(24_000.0, line.kbps.toDouble(), 1000.0)
  }

  @Test
  fun aPauseInTheMiddleDoesNotCount() {
    line.wants(this, true)
    arrive(20_000, ms = 50)
    time += 9_000_000_000
    arrive(200_000, ms = 1000)
    assertEquals(1600.0, line.kbps.toDouble(), 100.0)
  }

  @Test
  fun restingDoesNotCountUnlessAnotherLoads() {
    val other = Any()
    line.wants(this, true)
    repeat(30) {
      arrive(64_000, ms = 20)
      line.wants(this, false)
      time += 270_000_000
      line.wants(this, true)
    }
    assertEquals(25_600.0, line.kbps.toDouble(), 2000.0)
    line.wants(other, true)
    repeat(30) {
      line.wants(this, false)
      arrive(50_000, ms = 250)
      line.wants(this, true)
    }
    assertEquals(1600.0, line.kbps.toDouble(), 200.0)
  }

  @Test
  fun whatComesFromTheDeviceSaysNothingAboutTheLine() {
    line.wants(this, true)
    arrive(1_000_000, ms = 1000, fromNetwork = false)
    assertEquals(0, line.kbps)
  }
}
