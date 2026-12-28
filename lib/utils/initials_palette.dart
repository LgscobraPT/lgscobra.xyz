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

const _palette = <Color>[
  Color(0xFF1E4FA3), // cobalt
  Color(0xFF0F3A6E), // navy
  Color(0xFF2B6CB0), // steel blue
  Color(0xFF14567A), // deep sea
  Color(0xFF33557F), // slate blue
  Color(0xFF0B4F8A), // ocean
  Color(0xFF3D4F66), // slate
  Color(0xFF1B3B8B), // royal blue
];
