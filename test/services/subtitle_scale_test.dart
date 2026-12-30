import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/services/settings_service.dart';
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
}

class _FakePlayer implements Player {
  _FakePlayer(this.playerType);

  @override
  final String playerType;

  final properties = <String, String>{};
  double? fontSize;

  @override
  Future<void> setProperty(String name, String value) async => properties[name] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #setSubtitleStyle) {
      fontSize = invocation.namedArguments[#fontSize] as double;
      return Future<void>.value();
    }
    return super.noSuchMethod(invocation);
  }
}
