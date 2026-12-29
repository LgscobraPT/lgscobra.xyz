package com.edde746.plezy

import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Process
import com.edde746.plezy.shared.DeviceQuirks

/**
 * What the Flutter engine is started with. Only the first engine of a process
 * decides, and that can be the one [EpisodeAlertsWorker] runs without a screen,
 * so the app and the worker both take it from here.
 */
internal object FlutterEngineArguments {
  // Mirrors DevicePerformance._lowMemThresholdBytes (2252 MiB): nominal
  // "2GB" devices report totalMem slightly above 2 GiB after carve-outs.
  private const val LOW_MEM_THRESHOLD_BYTES = 2252L shl 20
  private const val VULKAN_1_1 = 0x401000 // FEATURE_VULKAN_HARDWARE_VERSION encodes 1.1.0 as 0x401000

  fun renderer(context: Context): FlutterRenderer = FlutterRendererPolicy.select(
    isEWaste = DeviceQuirks.isEWaste,
    manufacturer = Build.MANUFACTURER,
    isAndroidTv = TvDetection.isTv(context),
    sdkInt = Build.VERSION.SDK_INT,
    supportsVulkan11 = context.packageManager.hasSystemFeature(
      PackageManager.FEATURE_VULKAN_HARDWARE_VERSION,
      VULKAN_1_1
    ),
    is64Bit = Process.is64Bit()
  )

  fun of(context: Context, renderer: FlutterRenderer = renderer(context)): List<String> =
    listOfNotNull(renderer.shellArgument, "--old-gen-heap-size=${oldGenHeapSizeMegabytes(context)}")

  fun isLowRamClass(context: Context): Boolean = !Process.is64Bit() ||
    activityManager(context).isLowRamDevice ||
    totalMemory(context) <= LOW_MEM_THRESHOLD_BYTES

  private fun oldGenHeapSizeMegabytes(context: Context): Int = if (isLowRamClass(context)) {
    // The Dart old gen defaults to half of physical RAM, which drives LMK
    // kills on 2GB boxes (#1349).
    256
  } else {
    // FlutterLoader's own default, which the manifest meta-data turns off.
    (totalMemory(context) / 1e6 / 2).toInt()
  }

  private fun activityManager(context: Context) =
    context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager

  private fun totalMemory(context: Context): Long =
    ActivityManager.MemoryInfo().also(activityManager(context)::getMemoryInfo).totalMem
}
