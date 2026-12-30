package com.edde746.plezy.clips

import android.os.SystemClock
import androidx.annotation.OptIn
import androidx.media3.common.StreamKey
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DataSpec
import androidx.media3.datasource.TransferListener
import androidx.media3.exoplayer.LoadControl
import androidx.media3.exoplayer.LoadingInfo
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.analytics.PlayerId
import androidx.media3.exoplayer.source.MediaPeriod
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.SampleStream
import androidx.media3.exoplayer.source.TrackGroupArray
import androidx.media3.exoplayer.source.WrappingMediaSource
import androidx.media3.exoplayer.trackselection.ExoTrackSelection
import androidx.media3.exoplayer.upstream.Allocator
import androidx.media3.exoplayer.upstream.DefaultAllocator
import java.util.concurrent.atomic.AtomicLong

/**
 * Loads no more of a title than was asked for: most pieces are swiped away
 * after a few seconds, and what they had loaded by then was for nothing.
 */
@OptIn(UnstableApi::class)
internal class ClipLoadControl : LoadControl {
  companion object {
    private const val START_US = 500_000L
    private const val START_AFTER_WAITING_US = 2_000_000L

    /** Kept behind, for playing the piece again. */
    private const val BEHIND_US = 15_000_000L
    private const val MOST_BYTES = 48 * 1024 * 1024
  }

  private val allocator = DefaultAllocator(true, 64 * 1024)

  @Volatile private var aheadUs = 0L

  @Volatile private var endUs = Long.MAX_VALUE

  fun aim(aheadUs: Long, endUs: Long) {
    this.aheadUs = aheadUs
    this.endUs = endUs
  }

  fun keepAhead(aheadUs: Long) {
    this.aheadUs = aheadUs
  }

  override fun shouldContinueLoading(parameters: LoadControl.Parameters): Boolean = parameters.bufferedDurationUs < aheadUs &&
    parameters.playbackPositionUs + parameters.bufferedDurationUs < endUs &&
    allocator.totalBytesAllocated < MOST_BYTES

  override fun shouldStartPlayback(parameters: LoadControl.Parameters): Boolean {
    val enough = if (parameters.rebuffering) START_AFTER_WAITING_US else START_US
    return parameters.bufferedDurationUs >= minOf(enough, maxOf(0, endUs - parameters.playbackPositionUs))
  }

  override fun getAllocator(playerId: PlayerId): Allocator = allocator

  override fun getBackBufferDurationUs(playerId: PlayerId): Long = BEHIND_US

  override fun retainBackBufferFromKeyframe(playerId: PlayerId): Boolean = true

  override fun onPrepared(playerId: PlayerId) = Unit

  override fun onTracksSelected(
    parameters: LoadControl.Parameters,
    trackGroups: TrackGroupArray,
    trackSelections: Array<out ExoTrackSelection>
  ) = Unit

  override fun onStopped(playerId: PlayerId) = allocator.reset()

  override fun onReleased(playerId: PlayerId) = allocator.reset()
}

/** What the line to the server gives while it is kept busy. */
@OptIn(UnstableApi::class)
internal class LineSpeed(private val now: () -> Long = SystemClock::elapsedRealtime) : TransferListener {
  private val bytes = AtomicLong()
  private var since = now()
  private var wasBusy = false

  /** 0 while not known. */
  var kbps = 0
    private set

  /** Call it regularly. [loading] is whether anyone is still waiting for more. */
  fun measure(loading: Boolean) {
    val arrived = bytes.getAndSet(0)
    val passed = now() - since
    since += passed
    val busy = loading && arrived > 0
    // The first bytes and the last come in a stretch that was not all loading.
    if (busy && wasBusy && passed > 0) {
      val latest = (arrived * 8 / passed).toInt()
      kbps = if (kbps == 0) latest else (kbps * 3 + latest) / 4
    }
    wasBusy = busy
  }

  override fun onBytesTransferred(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean, bytesTransferred: Int) {
    if (isNetwork) bytes.addAndGet(bytesTransferred.toLong())
  }

  override fun onTransferInitializing(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) = Unit

  override fun onTransferStart(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) = Unit

  override fun onTransferEnd(source: DataSource, dataSpec: DataSpec, isNetwork: Boolean) = Unit
}

/**
 * Starts at the key frame before the time that was asked for. The exact spot
 * would mean loading and decoding up to ten seconds before the first picture.
 */
@OptIn(UnstableApi::class)
internal class KeyframeStartSource(source: MediaSource) : WrappingMediaSource(source) {
  override fun createPeriod(id: MediaSource.MediaPeriodId, allocator: Allocator, startPositionUs: Long): MediaPeriod =
    KeyframeStartPeriod(mediaSource.createPeriod(id, allocator, startPositionUs))

  override fun releasePeriod(mediaPeriod: MediaPeriod) = mediaSource.releasePeriod((mediaPeriod as KeyframeStartPeriod).period)
}

@OptIn(UnstableApi::class)
private class KeyframeStartPeriod(val period: MediaPeriod) :
  MediaPeriod,
  MediaPeriod.Callback {
  private var callback: MediaPeriod.Callback? = null
  private var started = false

  override fun prepare(callback: MediaPeriod.Callback, positionUs: Long) {
    this.callback = callback
    period.prepare(this, positionUs)
  }

  override fun onPrepared(mediaPeriod: MediaPeriod) {
    callback?.onPrepared(this)
  }

  override fun onContinueLoadingRequested(source: MediaPeriod) {
    callback?.onContinueLoadingRequested(this)
  }

  /** The player goes on from the position this returns. */
  override fun selectTracks(
    selections: Array<out ExoTrackSelection?>,
    mayRetainStreamFlags: BooleanArray,
    streams: Array<SampleStream?>,
    streamResetFlags: BooleanArray,
    positionUs: Long
  ): Long {
    val from = if (started) positionUs else period.getAdjustedSeekPositionUs(positionUs, SeekParameters.PREVIOUS_SYNC)
    started = true
    return period.selectTracks(selections, mayRetainStreamFlags, streams, streamResetFlags, from)
  }

  override fun maybeThrowPrepareError() = period.maybeThrowPrepareError()

  override fun getTrackGroups(): TrackGroupArray = period.trackGroups

  override fun getStreamKeys(trackSelections: List<ExoTrackSelection>): List<StreamKey> = period.getStreamKeys(trackSelections)

  override fun discardBuffer(positionUs: Long, toKeyframe: Boolean) = period.discardBuffer(positionUs, toKeyframe)

  override fun readDiscontinuity(): Long = period.readDiscontinuity()

  override fun seekToUs(positionUs: Long): Long = period.seekToUs(positionUs)

  override fun getAdjustedSeekPositionUs(positionUs: Long, seekParameters: SeekParameters): Long =
    period.getAdjustedSeekPositionUs(positionUs, seekParameters)

  override fun getBufferedPositionUs(): Long = period.bufferedPositionUs

  override fun getNextLoadPositionUs(): Long = period.nextLoadPositionUs

  override fun continueLoading(loadingInfo: LoadingInfo): Boolean = period.continueLoading(loadingInfo)

  override fun isLoading(): Boolean = period.isLoading

  override fun reevaluateBuffer(positionUs: Long) = period.reevaluateBuffer(positionUs)
}
