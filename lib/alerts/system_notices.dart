import 'dart:async';
import 'dart:io' show File, Platform;

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications_windows/flutter_local_notifications_windows.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import '../i18n/strings.g.dart';
import '../services/deep_links/deep_link_service.dart';
import '../utils/app_logger.dart';
import '../smoke.dart';
import '../utils/platform_detector.dart';

/// Notifications of the system, for when nobody is looking at the app.
///
/// Pressing one opens its link, also after the app was closed.
class SystemNotices {
  SystemNotices._();

  static const _android = MethodChannel('com.plezy/episode_alerts');
  static Future<FlutterLocalNotificationsWindows?>? _windows;

  /// Listens for a pressed notification, which may be what started the app.
  static Future<void> start() async {
    if (Platform.isWindows) await (_windows ??= _startWindows());
  }

  static Future<FlutterLocalNotificationsWindows?> _startWindows() async {
    try {
      final icon = File(
        p.join(p.dirname(Platform.resolvedExecutable), 'data', 'flutter_assets', 'assets', 'lgscobra.png'),
      );
      final windows = FlutterLocalNotificationsWindows();
      final ready = await windows.initialize(
        settings: WindowsInitializationSettings(
          appName: 'lgscobra.xyz',
          appUserModelId: 'xyz.lgscobra.app',
          guid: '8a4f1c0e-52b7-4e0b-9b51-6f3de7a90c24',
          iconPath: icon.path,
          groupName: 'episodes',
        ),
        onDidReceiveNotificationResponse: (response) => _open(response.payload),
      );
      if (!ready) return null;
      final launch = await windows.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) _open(launch?.notificationResponse?.payload);
      return windows;
    } catch (error, stackTrace) {
      appLogger.w('Windows notifications are not available', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  static void _open(String? link) {
    smokeLog('opened $link');
    if (link == null || link.isEmpty) return;
    unawaited(() async {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    }());
    DeepLinkService.instance.receive(link);
  }

  static Future<void> show({required String title, required String body, required Uri link}) async {
    try {
      if (Platform.isAndroid) {
        await _android.invokeMethod<void>('show', {
          'title': title,
          'body': body,
          'link': '$link',
          'channel': t.alerts.setting,
        });
      } else if (Platform.isWindows) {
        final windows = await (_windows ??= _startWindows());
        // One per link, as on Android: later episodes of a series replace its earlier notice.
        await windows?.show(id: '$link'.hashCode & 0x7fffffff, title: title, body: body, payload: '$link');
      }
    } catch (error, stackTrace) {
      appLogger.w('Notification not shown', error: error, stackTrace: stackTrace);
    }
  }

  /// Whether this device looks for episodes while the app is closed.
  static bool get worksInBackground => Platform.isAndroid && !PlatformDetector.isTVDevice();

  static Future<void> setBackgroundChecks(bool enabled) => _tell('setBackgroundChecks', enabled);

  /// Android asks the person, and stops asking after two refusals.
  static Future<void> askPermission() => _tell('askPermission');

  static Future<void> _tell(String method, [Object? argument]) async {
    if (!worksInBackground) return;
    try {
      await _android.invokeMethod<void>(method, argument);
    } catch (error, stackTrace) {
      appLogger.w('Episode alerts: $method failed', error: error, stackTrace: stackTrace);
    }
  }

  static Future<void> finishBackgroundCheck() => _android.invokeMethod<void>('finished');
}
