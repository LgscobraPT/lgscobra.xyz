import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:webview_windows/webview_windows.dart' as win;

import '../utils/app_logger.dart';
import 'trailer_source.dart';

/// Whether [pixels] (RGBA) are more than a black picture with a mark in it.
@visibleForTesting
bool showsSomething(ByteData pixels) {
  var lit = 0;
  for (var pixel = 0; pixel < pixels.lengthInBytes; pixel += 4) {
    final light = math.max(pixels.getUint8(pixel), math.max(pixels.getUint8(pixel + 1), pixels.getUint8(pixel + 2)));
    if (light > 32) lit++;
  }
  return lit * 4 * 50 > pixels.lengthInBytes;
}

enum TrailerEvent { ready, playing, ended, failed }

/// The web page that plays trailers. YouTube only embeds in a page with an
/// address of its own, so both platforms serve it as [_host].
abstract class TrailerView {
  TrailerView();

  static const _host = 'trailers.lgscobra.xyz';
  static const _page = 'assets/trailer/player.html';

  /// Null where the app has no web view to show one in.
  static TrailerView? create() {
    if (debugCreate case final create?) return create();
    if (Platform.isWindows) return _WindowsTrailerView();
    if (Platform.isAndroid) return _AndroidTrailerView();
    return null;
  }

  @visibleForTesting
  static TrailerView? Function()? debugCreate;

  @visibleForTesting
  static TrailerView debugWindows() => _WindowsTrailerView();

  static bool get isSupported => debugCreate != null || Platform.isWindows || Platform.isAndroid;

  final StreamController<TrailerEvent> _events = StreamController.broadcast();
  Stream<TrailerEvent> get events => _events.stream;

  /// Opens the page, which answers with [TrailerEvent.ready]. Throws when this
  /// device has no working web view.
  Future<void> open();

  Widget build(BuildContext context);

  Future<void> run(String script);

  @mustCallSuper
  Future<void> dispose() => _events.close();

  Future<void> load(List<TrailerSource> sources, {required bool muted}) =>
      run('trailer.load(${jsonEncode([for (final source in sources) source.toJson()])}, $muted)');

  /// Whether there is anything to see in the picture as it is on the screen, or
  /// null where that can't be told.
  Future<bool?> hasPicture() async => null;

  /// Answers to [TrailerEvent.playing]: the trailer is in sight and may be
  /// heard, or has to make way for the next one.
  Future<void> show() => run('trailer.show()');
  Future<void> skip(String why) => run('trailer.skip(${jsonEncode(why)})');

  Future<void> setSound(bool on) => run('trailer.sound($on)');
  Future<void> pause() => run('trailer.pause()');
  Future<void> play() => run('trailer.play()');

  @protected
  void receive(Object? message) {
    final name = message is Map ? message['event'] : null;
    final event = TrailerEvent.values.where((event) => event.name == name).firstOrNull;
    if (event == TrailerEvent.failed) appLogger.i('No trailer played: ${(message as Map)['reason']}');
    if (event != null && !_events.isClosed) _events.add(event);
  }
}

class _WindowsTrailerView extends TrailerView {
  /// One browser for the whole session; it can only be set up once.
  static Future<void>? _environment;

  final win.WebviewController _controller = win.WebviewController();
  final GlobalKey _picture = GlobalKey();
  Future<void>? _starting;
  StreamSubscription<dynamic>? _messages;

  static Future<void> _startEnvironment() async {
    if (await win.WebviewController.getWebViewVersion() == null) {
      throw StateError('WebView2 is not installed');
    }
    final support = await getApplicationSupportDirectory();
    await win.WebviewController.initializeEnvironment(
      userDataPath: p.join(support.path, 'webview'),
      additionalArguments: '--autoplay-policy=no-user-gesture-required',
    );
  }

  @override
  Future<void> open() async {
    await (_environment ??= _startEnvironment());
    await (_starting = _controller.initialize());
    _messages = _controller.webMessage.listen(receive);
    final folder = Directory(p.join((await getApplicationSupportDirectory()).path, 'trailer'));
    await folder.create(recursive: true);
    await File(
      p.join(folder.path, 'player.html'),
    ).writeAsString(await rootBundle.loadString(TrailerView._page), flush: true);
    await _controller.setBackgroundColor(const Color(0xFF000000));
    await _controller.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.deny);
    await _controller.addVirtualHostNameMapping(
      TrailerView._host,
      folder.path,
      win.WebviewHostResourceAccessKind.denyCors,
    );
    await _controller.loadUrl('https://${TrailerView._host}/player.html');
  }

  /// Only once the browser is there: asked for its picture earlier, the plugin
  /// never tells it how large the page is, and it plays on without drawing.
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _controller,
    builder: (context, browser, _) => browser.isInitialized
        ? RepaintBoundary(
            key: _picture,
            child: win.Webview(_controller, permissionRequested: (_, _, _) => win.WebviewPermissionDecision.deny),
          )
        : const SizedBox.expand(),
  );

  /// The browser hands its page over as a texture, and a video may be missing
  /// from it although it plays.
  @override
  Future<bool?> hasPicture() async {
    final box = _picture.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) return null;
    try {
      final image = await box.toImage(pixelRatio: 64 / box.size.width);
      final pixels = await image.toByteData();
      image.dispose();
      return pixels == null ? null : showsSomething(pixels);
    } catch (error) {
      appLogger.d('Could not look at the trailer', error: error);
      return null;
    }
  }

  @override
  Future<void> run(String script) => _controller.executeScript(script);

  @override
  Future<void> dispose() async {
    await super.dispose();
    await _messages?.cancel();
    final starting = _starting;
    if (starting == null) return;
    try {
      await starting;
      await _controller.dispose();
    } catch (error) {
      appLogger.d('Trailer view did not close cleanly', error: error);
    }
  }
}

class _AndroidTrailerView extends TrailerView {
  late final AndroidWebViewController _controller = AndroidWebViewController(AndroidWebViewControllerCreationParams());
  late final PlatformWebViewWidget _widget = AndroidWebViewWidget(
    AndroidWebViewWidgetCreationParams(controller: _controller),
  );
  bool _closed = false;

  @override
  Future<void> open() async {
    await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _controller.setMediaPlaybackRequiresUserGesture(false);
    await _controller.setBackgroundColor(const Color(0xFF000000));
    await _controller.addJavaScriptChannel(
      JavaScriptChannelParams(
        name: 'TrailerHost',
        onMessageReceived: (message) => receive(jsonDecode(message.message)),
      ),
    );
    await _controller.loadHtmlString(
      await rootBundle.loadString(TrailerView._page),
      baseUrl: 'https://${TrailerView._host}/',
    );
  }

  @override
  Widget build(BuildContext context) => _widget.build(context);

  @override
  Future<void> run(String script) async {
    if (!_closed) await _controller.runJavaScript(script);
  }

  @override
  Future<void> dispose() async {
    await super.dispose();
    _closed = true;
    // The native view lives until it is garbage collected, and would play on.
    await _controller.loadHtmlString('');
  }
}
