// The board's colour set — one per theme mode.
//
// COPY-ADAPTED from Splendid's `_GridColors` (its app/lib/main.dart), per
// docs/TRANSFER_MANIFEST.md's copy-clean mechanism: into THIS repo, never a
// shared package. The nine fields, the three factories and their values are
// Splendid's unchanged.
//
// ⛔ PUBLIC HERE, PRIVATE THERE — a deliberate deviation, not a slip. Splendid's
// is library-private in a 3,264-line main.dart, so nothing outside that file
// could construct one. CAGE_BOARD_DESIGN.md §6.8 requires a test that builds two
// instances differing in exactly one field and asserts they compare unequal, and
// a test file is a different library. Private would make that test unwritable.

import 'package:flutter/material.dart';

/// Every colour the board paints with, resolved once per build from the theme.
///
/// ⛔ EQUALITY IS HAND-WRITTEN FIELD BY FIELD, AND THAT IS LOAD-BEARING RATHER
/// THAN STYLISTIC: `GridPainter.shouldRepaint` compares two of these, so a field
/// present in the class but missing from [operator ==] means a colour change
/// STOPS TRIGGERING A REPAINT. Switch theme or wallpaper and the board keeps its
/// old ink until something else happens to dirty the painter — invisible in
/// every test that does not check for it.
///
/// ⛔ SO A NEW FIELD MOVES IN FOUR PLACES TOGETHER: the constructor, the field
/// list, [operator ==] and [hashCode] — plus all three factories.
class GridColors {
  const GridColors({
    required this.zoneHighlight,
    required this.selectedCell,
    required this.sameNumberHighlight,
    required this.noteText,
    required this.thinLine,
    required this.thickLine,
    required this.givenText,
    required this.enteredText,
    required this.conflictText,
  });

  final Color zoneHighlight;
  final Color selectedCell;
  final Color sameNumberHighlight;
  final Color noteText;
  final Color thinLine;
  final Color thickLine;
  final Color givenText;
  final Color enteredText;
  final Color conflictText;

  factory GridColors.light() => GridColors(
    zoneHighlight: const Color(0xFFD4E4FF),
    selectedCell: const Color(0xFF9BBFFF),
    sameNumberHighlight: const Color(0xFFFFF3E0),
    noteText: const Color(0xFF7A90B0),
    thinLine: Colors.grey.shade400,
    thickLine: Colors.black,
    givenText: Colors.black,
    enteredText: const Color(0xFF1A6FC4),
    conflictText: const Color(0xFFD32F2F),
  );

  factory GridColors.dark() => GridColors(
    zoneHighlight: const Color(0xFF1A2840),
    selectedCell: const Color(0xFF1E3C6E),
    sameNumberHighlight: const Color(0xFF2A2010),
    noteText: const Color(0xFF5A7294),
    thinLine: const Color(0xFF2E3450),
    thickLine: const Color(0xFFCDD3E8),
    givenText: const Color(0xFFE4E8F5),
    enteredText: const Color(0xFF4A9FE4),
    conflictText: const Color(0xFFEF5350),
  );

  // Same as .dark() except the grid lines: dark-toned lines disappear against
  // a busy wallpaper photo, so thin cell lines get a soft white and thick
  // box/outer lines get full white, keeping the thin/thick hierarchy visible.
  //
  // ⚠️ CLAUDE.md records that cage outlines and sum labels are two ink classes
  // Splendid never measured — its wallpaper set was contrast-checked against
  // entered digits only. That gap is 2b's to face, not this file's.
  factory GridColors.wallpaper() => GridColors(
    zoneHighlight: const Color(0xFF1A2840),
    selectedCell: const Color(0xFF1E3C6E),
    sameNumberHighlight: const Color(0xFF2A2010),
    noteText: const Color(0xFF5A7294),
    thinLine: const Color(0xB3FFFFFF),
    thickLine: Colors.white,
    givenText: const Color(0xFFE4E8F5),
    enteredText: const Color(0xFF4A9FE4),
    conflictText: const Color(0xFFEF5350),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GridColors &&
          zoneHighlight == other.zoneHighlight &&
          selectedCell == other.selectedCell &&
          sameNumberHighlight == other.sameNumberHighlight &&
          noteText == other.noteText &&
          thinLine == other.thinLine &&
          thickLine == other.thickLine &&
          givenText == other.givenText &&
          enteredText == other.enteredText &&
          conflictText == other.conflictText;

  @override
  int get hashCode => Object.hash(
    zoneHighlight,
    selectedCell,
    sameNumberHighlight,
    noteText,
    thinLine,
    thickLine,
    givenText,
    enteredText,
    conflictText,
  );
}
