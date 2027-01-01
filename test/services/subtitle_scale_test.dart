import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/subtitle_style.dart';
import 'package:plezy/mpv/font_loader.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/subtitle_look.dart';
import 'package:plezy/services/subtitle_scale.dart';

import '../test_helpers/prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SettingsService settings;

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
  });

  Map<String, String> properties() => {for (final (name, value) in SubtitleScale.propertiesOf(settings)) name: value};

  test('the usual size leaves the policy for styled subtitles alone', () async {
    for (final policy in SubAssOverride.values) {
      await settings.write(SettingsService.subAssOverride, policy);
      expect(properties(), {'sub-ass-override': policy.name, 'sub-scale': '1.0'});
    }
  });

  test('another size reaches styled subtitles too, without undoing a stronger policy', () async {
    await settings.write(SettingsService.subtitleScale, 130);
    const expected = {
      SubAssOverride.no: SubAssOverride.scale,
      SubAssOverride.yes: SubAssOverride.scale,
      SubAssOverride.scale: SubAssOverride.scale,
      SubAssOverride.force: SubAssOverride.force,
      SubAssOverride.strip: SubAssOverride.strip,
    };
    for (final policy in SubAssOverride.values) {
      await settings.write(SettingsService.subAssOverride, policy);
      expect(properties(), {'sub-ass-override': expected[policy]!.name, 'sub-scale': '1.3'});
    }
  });

  test('a new player is told about the size only when it is not the usual one', () async {
    Iterable<String> names() => SubtitleScale.startPropertiesOf(settings).map((property) => property.$1);
    expect(names(), ['sub-ass-override']);

    await settings.write(SettingsService.subtitleScale, 130);
    expect(names(), ['sub-ass-override', 'sub-scale']);
  });

  test('mpv is told the new size, and it is kept', () async {
    final player = _FakePlayer('mpv');
    await SubtitleScale.change(player, settings, 150);

    expect(player.properties['sub-scale'], '1.5');
    expect(settings.read(SettingsService.subtitleScale), 150);
  });

  test('ExoPlayer is told a font size', () async {
    final player = _FakePlayer('exoplayer');
    await settings.write(SettingsService.subtitleFontSize, 40);
    await SubtitleScale.change(player, settings, 150);

    expect(player.properties, isEmpty);
    expect(player.fontSize, 60);
  });

  test('a look is shown without being kept', () async {
    final player = _FakePlayer('mpv');
    await showSubtitleLook(player, settings, SubtitleLook.of(SubtitleStyle.neon));

    expect(player.properties['sub-font'], 'lgscobra neon');
    expect(player.properties['sub-ass-override'], 'force');
    expect(settings.read(SettingsService.subtitleStyle), SubtitleStyle.classic);

    await showSubtitleLook(player, settings);
    expect(player.properties['sub-font'], SubtitleFontLoader.fontName);
    expect(player.properties['sub-ass-override'], settings.read(SettingsService.subAssOverride).name);
  });

  test('an mpv that does not know a property still takes the others', () async {
    final player = _FakePlayer('mpv', unknown: 'sub-border-style');
    await showSubtitleLook(player, settings, SubtitleLook.of(SubtitleStyle.comic));

    expect(player.properties['sub-font'], 'lgscobra comic');
    expect(player.properties['sub-scale'], '1.0');
  });

  test('ExoPlayer is told the typeface file and the light around the letters', () async {
    final player = _FakePlayer('exoplayer');
    await showSubtitleLook(player, settings, SubtitleLook.of(SubtitleStyle.neon));
    expect(player.style[#textColor], SubtitleStyle.neon.textColor);
    expect(player.style[#blur], SubtitleStyle.neon.blur);
  });

  test('the typeface of a style stays away from subtitles that keep their own look', () async {
    await SubtitleLook.of(SubtitleStyle.neon).choose(settings);
    await settings.write(SettingsService.subtitleStyleOnStyled, false);
    final tracks = StreamController<TrackSelection>();
    addTearDown(tracks.close);
    final player = _FakePlayer('mpv', tracks: tracks.stream);
    final fitting = fitSubtitleTypeface(player, settings);
    addTearDown(fitting.cancel);
    Future<String?> typefaceWith(String codec) async {
      tracks.add(
        TrackSelection(
          subtitle: SubtitleTrack(id: '1', codec: codec),
        ),
      );
      await pumpEventQueue();
      return player.properties['sub-font'];
    }

    expect(await typefaceWith('subrip'), isNull, reason: 'it already has the one for plain subtitles');
    expect(await typefaceWith('ass'), SubtitleFontLoader.fontName);
    expect(await typefaceWith('subrip'), 'lgscobra neon');
  });
}

class _FakePlayer implements Player {
  _FakePlayer(this.playerType, {this.unknown, Stream<TrackSelection>? tracks})
    : streams = PlayerStreams(
        playing: const Stream<bool>.empty(),
        completed: const Stream<bool>.empty(),
        buffering: const Stream<bool>.empty(),
        position: const Stream<Duration>.empty(),
        duration: const Stream<Duration>.empty(),
        seekable: const Stream<bool>.empty(),
        buffer: const Stream<Duration>.empty(),
        volume: const Stream<double>.empty(),
        rate: const Stream<double>.empty(),
        tracks: const Stream<Tracks>.empty(),
        track: tracks ?? const Stream<TrackSelection>.empty(),
        log: const Stream<PlayerLog>.empty(),
        error: const Stream<PlayerError>.empty(),
        audioDevice: const Stream<AudioDevice>.empty(),
        audioDevices: const Stream<List<AudioDevice>>.empty(),
        bufferRanges: const Stream<List<BufferRange>>.empty(),
        playbackRestart: const Stream<void>.empty(),
        backendSwitched: const Stream<void>.empty(),
      );

  @override
  final String playerType;

  /// The name of a property this one does not know.
  final String? unknown;

  @override
  final PlayerStreams streams;

  @override
  final PlayerState state = PlayerState();

  final properties = <String, String>{};
  Map<Symbol, dynamic> style = const {};
  double? get fontSize => style[#fontSize] as double?;

  @override
  Future<void> setProperty(String name, String value) async {
    if (name == unknown) throw StateError('MPV_ERROR_PROPERTY_NOT_FOUND');
    properties[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #setSubtitleStyle) {
      style = invocation.namedArguments;
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}
