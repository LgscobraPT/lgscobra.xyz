import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/profiles/builtin_avatar.dart';

void main() {
  test('every drawn picture has its file, and every file its picture', () {
    final files = {for (final file in Directory('assets/avatars').listSync()) file.path.replaceAll(r'\', '/')};
    expect({for (final avatar in BuiltinAvatar.values) avatar.picture.assetName}, files);
  });

  test('names that profiles already keep still mean something', () {
    const before = [
      'movie', 'popcorn', 'rocket', 'crown', 'bolt', 'heart', //
      'star', 'music', 'game', 'pet', 'child', 'moon',
    ];
    for (final name in before) {
      expect(BuiltinAvatar.parse('builtin:$name')?.name, name);
    }
    expect(BuiltinAvatar.parse('builtin:not-yet-known'), BuiltinAvatar.movie);
    expect(BuiltinAvatar.parse('https://media.example/me.png'), isNull);
  });

  test('a profile nobody chose a picture for gets an animal', () {
    expect(BuiltinAvatar.forName('Ana'), BuiltinAvatar.forName('Ana'));
    expect(BuiltinAvatar.forName('Ana').group, BuiltinAvatarGroup.animals);
  });
}
