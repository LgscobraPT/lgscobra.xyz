import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../navigation/profile_navigation_scope.dart';
import '../screens/video_player_screen.dart';
import '../services/playback_coordinator.dart';
import '../utils/platform_detector.dart';
import '../utils/video_player_navigation.dart';
import 'handoff_desk.dart';
import 'spot.dart';

/// The app's video player.
class VideoPlayingHere implements PlayingHere {
  const VideoPlayingHere();

  @override
  bool get isOpen => VideoPlayerScreenState.activeGlobalKey != null;

  @override
  Duration? get position => PlaybackCoordinator.instance.videoPlayerState?.position;

  @override
  Future<bool> leave() {
    // A menu or a question over the player would keep it from closing.
    if (isOpen) {
      profileNavigationRegistry.navigator?.popUntil(
        (route) => route.settings.name == kVideoPlayerRouteName || route.isFirst,
      );
    }
    return PlaybackCoordinator.instance.stopVideoAndExit();
  }
}

/// What this device is, for the others to name it.
SpotDeviceKind deviceKindHere() {
  if (PlatformDetector.isTV()) return SpotDeviceKind.tv;
  if (Platform.isMacOS) return SpotDeviceKind.mac;
  if (PlatformDetector.isDesktopOS()) return SpotDeviceKind.pc;
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null) return SpotDeviceKind.phone;
  final size = view.physicalSize / view.devicePixelRatio;
  // As PlatformDetector.isTablet, which needs a page to measure.
  return math.sqrt(size.width * size.width + size.height * size.height) / 160 >= 7
      ? SpotDeviceKind.tablet
      : SpotDeviceKind.phone;
}
