package com.edde746.plezy.shared

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class PictureColorsTest {
  @Test
  fun findsAWideFilmBetweenItsBars() {
    assertArrayEquals(intArrayOf(0, 140, 1920, 940), PictureColors.pictureIn(1920, 1080, 2.4))
  }

  @Test
  fun findsAnOldFilmBetweenItsSides() {
    assertArrayEquals(intArrayOf(240, 0, 1680, 1080), PictureColors.pictureIn(1920, 1080, 4.0 / 3))
  }

  @Test
  fun aFilmOfTheWindowsShapeIsAllOfIt() {
    assertArrayEquals(intArrayOf(0, 0, 1920, 1080), PictureColors.pictureIn(1920, 1080, 16.0 / 9))
  }

  @Test
  fun hasNoPictureWithoutASizeOrAShape() {
    assertNull(PictureColors.pictureIn(0, 1080, 2.4))
    assertNull(PictureColors.pictureIn(1920, 1080, 0.0))
    assertNull(PictureColors.pictureIn(1920, 1080, Double.NaN))
  }

  @Test
  fun averagesEachFieldOnItsOwn() {
    // Two fields across, one down, of four by four pixels: half red, half dark, then all blue.
    val pixels = IntArray(8 * 4) { i ->
      when {
        i % 8 >= 4 -> 0xFF0000FF.toInt()
        i / 8 < 2 -> 0xFFC80000.toInt()
        else -> 0xFF000000.toInt()
      }
    }
    val fields = PictureColors.average(pixels, 2, 1)
    assertEquals(listOf(100, 0, 0, 0, 0, 255), fields.map { it.toInt() and 0xFF })
  }
}
