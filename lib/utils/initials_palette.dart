import 'package:flutter/material.dart';

/// First grapheme of [name] uppercased, or `?` when [name] is empty.
String initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '?';
  return trimmed.characters.first.toUpperCase();
}

/// Deterministic colour for [name] from a curated palette. The palette is
/// dark enough that white-on-colour text always meets contrast — callers
/// can use plain `Colors.white` for the text without per-colour checks.
Color colorForName(String name, ThemeData theme) {
  if (name.isEmpty) return theme.colorScheme.primary;
  var hash = 0;
  for (final code in name.codeUnits) {
    hash = (hash * 31 + code) & 0x7fffffff;
  }
  return _palette[hash % _palette.length];
}

// Dark, with only a breath of blue, so that a letter never outshines a page.
const _palette = <Color>[
  Color(0xFF1C2A45), // navy
  Color(0xFF262B36), // graphite
  Color(0xFF16323E), // deep sea
  Color(0xFF2B3A52), // slate blue
  Color(0xFF1B2230), // ink
  Color(0xFF1F3A5C), // steel blue
  Color(0xFF343A46), // slate
  Color(0xFF232C5A), // indigo night
];
