import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/player_setting_scope.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/subtitle_sync/subtitle_fit.dart';
import 'package:plezy/subtitle_sync/subtitle_fit_store.dart';

import '../test_helpers/prefs.dart';

void main() {
  const jumping = SubtitleFit([SubtitleFitPiece(from: 0, shift: 2), SubtitleFitPiece(from: 600, shift: -5)]);

  test('one delay counts everywhere', () {
    final fit = SubtitleFit.shift(-1.5);
    expect(fit.isSteady, isTrue);
    expect([fit.delayAt(0), fit.delayAt(5000)], everyElement(closeTo(-1.5, 1e-9)));
    expect(fit.shownAt(100), closeTo(98.5, 1e-9));
  });

  test('a delay can jump', () {
    expect(jumping.isSteady, isFalse);
    expect(jumping.delayAt(599), closeTo(2, 1e-9));
    expect(jumping.delayAt(600), closeTo(-5, 1e-9));
    expect(jumping.shownAt(500), closeTo(502, 1e-9));
    expect(jumping.shownAt(700), closeTo(695, 1e-9));
  });

  test('another speed drifts', () {
    const fit = SubtitleFit([SubtitleFitPiece(from: 0, shift: 1, rate: 1.04)]);
    expect(fit.isSteady, isFalse);
    // The line meant for 1000 belongs at 1041, which is 41 seconds later.
    expect(fit.shownAt(1000), closeTo(1041, 1e-9));
    expect(fit.delayAt(1041), closeTo(41, 1e-9));
  });

  test('moves as a whole', () {
    final later = jumping.later(0.5);
    expect(later.delayAt(0), closeTo(2.5, 1e-9));
    expect(later.delayAt(700), closeTo(-4.5, 1e-9));
  });

  test('comes back from JSON, and bad JSON gives nothing', () {
    expect(SubtitleFit.fromJson(jumping.toJson()), jumping);
    for (final bad in [
      null,
      3,
      [],
      ['x'],
      [
        [0, 1],
      ],
      [
        [0, 1, 0],
      ],
    ]) {
      expect(SubtitleFit.fromJson(bad), isNull, reason: '$bad');
    }
  });

  group('SubtitleFitStore', () {
    late SettingsService settings;

    setUp(() async {
      resetSharedPreferencesForTest();
      SettingsService.resetForTesting();
      settings = await SettingsService.getInstance();
    });

    test('remembers and forgets', () async {
      await SubtitleFitStore.write('a', jumping);
      expect(SubtitleFitStore.read('a'), jumping);
      expect(SubtitleFitStore.read('b'), isNull);
      await SubtitleFitStore.forget('a');
      expect(SubtitleFitStore.read('a'), isNull);
    });

    test('saves nothing when delays are not to be saved', () async {
      await settings.write(SettingsService.syncOffsetScope, PlayerSettingScope.off);
      await SubtitleFitStore.write('a', jumping);
      expect(SubtitleFitStore.read('a'), isNull);
    });

    test('lets go of the oldest', () async {
      await settings.write(SettingsService.subtitleFits, {for (var n = 0; n < 400; n++) '$n': jumping.toJson()});
      await SubtitleFitStore.write('0', jumping);
      await SubtitleFitStore.write('new', jumping);
      expect(settings.read(SettingsService.subtitleFits), hasLength(400));
      expect(SubtitleFitStore.read('0'), jumping, reason: 'used again just now');
      expect(SubtitleFitStore.read('1'), isNull);
      expect(SubtitleFitStore.read('new'), jumping);
    });
  });
}
