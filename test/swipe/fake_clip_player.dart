import 'package:flutter/widgets.dart';
import 'package:plezy/swipe/clip_player.dart';

/// Remembers what it was told, and says what a test has it say.
class FakeClipPlayer extends ClipPlayer {
  String? url;
  int opened = 0;
  int restarted = 0;
  bool playing = false;
  bool sound = false;
  bool disposed = false;
  Duration ahead = Duration.zero;

  void tell(ClipNews news) => onNews?.call(news);

  @override
  Widget build(BuildContext context) => const SizedBox.expand(key: ValueKey('film'));

  @override
  Future<void> open(
    String url, {
    required Duration start,
    required Duration length,
    required Duration ahead,
    required bool play,
    required bool sound,
  }) async {
    opened++;
    this.url = url;
    this.ahead = ahead;
    playing = play;
    this.sound = sound;
  }

  @override
  Future<void> play() async => playing = true;

  @override
  Future<void> pause() async => playing = false;

  @override
  Future<void> again() async {
    restarted++;
    playing = true;
  }

  @override
  Future<void> keepAhead(Duration ahead) async => this.ahead = ahead;

  @override
  Future<void> setSound({required bool on}) async => sound = on;

  @override
  Future<void> close() async {
    url = null;
    playing = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await close();
  }
}
