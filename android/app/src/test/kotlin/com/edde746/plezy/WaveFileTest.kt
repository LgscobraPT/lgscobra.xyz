package com.edde746.plezy

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WaveFileTest {
  private fun wave(format: Int = 1, bits: Int = 16, extra: ByteArray? = null, samples: ShortArray = shortArrayOf(1, -2, 300, -400)): ByteArray {
    val extraSize = extra?.let { 8 + it.size + (it.size and 1) } ?: 0
    val data = ByteBuffer.allocate(44 + extraSize + samples.size * 2).order(ByteOrder.LITTLE_ENDIAN)
    data.put("RIFF".toByteArray()).putInt(data.capacity() - 8).put("WAVE".toByteArray())
    data.put("fmt ".toByteArray()).putInt(16).putShort(format.toShort()).putShort(2).putInt(48000)
    data.putInt(48000 * 4).putShort(4).putShort(bits.toShort())
    extra?.let {
      data.put("LIST".toByteArray()).putInt(it.size).put(it)
      if (it.size and 1 == 1) data.put(0)
    }
    data.put("data".toByteArray()).putInt(samples.size * 2)
    samples.forEach { data.putShort(it) }
    return data.array()
  }

  @Test
  fun readsFormatAndSamples() {
    val file = WaveFile.read(wave())!!
    assertEquals(48000, file.rate)
    assertEquals(2, file.channels)
    assertArrayEquals(shortArrayOf(1, -2, 300, -400), file.samples)
  }

  @Test
  fun skipsOtherParts() {
    assertArrayEquals(shortArrayOf(1, -2, 300, -400), WaveFile.read(wave(extra = byteArrayOf(1, 2, 3)))!!.samples)
  }

  @Test
  fun refusesWhatItCannotPlay() {
    assertNull(WaveFile.read(wave(format = 3)))
    assertNull(WaveFile.read(wave(bits = 24)))
    assertNull(WaveFile.read(ByteArray(5)))
    assertNull(WaveFile.read(wave().copyOf(46)))
  }

  @Test
  fun readsTheSoundOfTheOpening() {
    val sound = generateSequence(File("").absoluteFile) { it.parentFile }
      .map { File(it, "assets/opening/opening.wav") }
      .first { it.exists() }
    val file = WaveFile.read(sound.readBytes())
    assertNotNull(file)
    assertTrue(file!!.samples.size > 48000 * 2 * 4)
  }
}
