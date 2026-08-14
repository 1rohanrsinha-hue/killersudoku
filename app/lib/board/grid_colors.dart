// The board's colour set — one per theme mode.
//
// COPY-ADAPTED from Splendid's `_GridColors` (its app/lib/main.dart), per
// docs/TRANSFER_MANIFEST.md's copy-clean mechanism: into THIS repo, never a
// shared package. The nine PORTED fields, the three factories and their values
// are Splendid's unchanged.
//
// ⚠️ THE FOUR CAGE FIELDS ADDED IN 2b HAVE NO SPLENDID ANALOGUE — Splendid's
// board is a plain grid with no cage concept — so nothing about them inherits
// its tuning or its contrast checks. See the block above their declarations.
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
/// ⛔ SO A NEW FIELD MOVES IN FIVE PLACES TOGETHER: the constructor, the field
/// list, [operator ==], [hashCode], and all three factories. The class went
/// from 9 fields to 13 when the cage layer landed, and `Object.hash` takes up
/// to 20 positional arguments, so 13 is still well inside a plain call.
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
    required this.cageBorder,
    required this.cageBorderSelected,
    required this.cageBorderConflict,
    required this.cageSumText,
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

  // ── The cage layer (step 2b) ───────────────────────────────────────────────
  //
  // ⚠️ THESE FOUR VALUES ARE CAGE_BOARD_DESIGN.md §4's, WHICH IT LABELS
  // "proposed, to be verified not adopted". They were adopted because the layer
  // has to paint something. ⭐ THE WALLPAPER ROW HAS SINCE BEEN LOOKED AT ON A
  // DEVICE AND THE OTHER TWO HAVE NOT: A5 (`821f66b`) judged
  // GridColors.wallpaper()'s four cage fields legible over all 11 shipped
  // wallpapers on an API 36 Android emulator, at the 0.51 stack, and nothing
  // was retuned. ⛔ .light() AND .dark() REMAIN UNVERIFIED, and iOS is
  // unverified for all three.
  //
  // ⚠️ SO THE "WEAKEST ROW" READING IS INVERTED, NOT DELETED. This comment
  // called the wallpaper row the weakest, because Splendid's contrast numbers
  // were checked per cell against entered DIGITS and a stroke over a photo is
  // not a glyph on a fill — still exactly true of those NUMBERS. It is now also
  // the only row anyone has looked at on hardware. Both hold: the inherited
  // numbers cover it worst, the device evidence covers it best.
  //
  // ⛔ cageBorderConflict CANNOT REUSE conflictText. That is a glyph colour
  // tuned for a digit sitting on a cell fill; this is a stroke drawn over grid
  // lines and possibly a photo.

  /// The resting dashed outline.
  final Color cageBorder;

  /// The selected cage's brightened outline (§5.1 — the cage speaks through its
  /// border, and adds no competing zone fill).
  final Color cageBorderSelected;

  /// The sum-conflicting cage's outline (§5.2 channel B).
  final Color cageBorderConflict;

  /// The sum label glyph.
  final Color cageSumText;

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
    cageBorder: const Color(0xFF5A6478),
    cageBorderSelected: const Color(0xFF1A6FC4),
    cageBorderConflict: const Color(0xFFD32F2F),
    cageSumText: const Color(0xFF1A1A2E),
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
    cageBorder: const Color(0xFF7A88A8),
    cageBorderSelected: const Color(0xFF4A9FE4),
    cageBorderConflict: const Color(0xFFEF5350),
    cageSumText: const Color(0xFFE4E8F5),
  );

  // Same as .dark() except the grid lines: dark-toned lines disappear against
  // a busy wallpaper photo, so thin cell lines get a soft white and thick
  // box/outer lines get full white, keeping the thin/thick hierarchy visible.
  //
  // ⚠️ CLAUDE.md records that cage outlines and sum labels are two ink classes
  // Splendid never measured — its wallpaper set was contrast-checked against
  // entered digits only. ⭐ THAT GAP WAS FACED BY A5 (`821f66b`), NOT BY 2b:
  // this comment said "that gap is 2b's to face, not this file's", and 2b did
  // ship the values — but the on-device judgement came later, once the
  // wallpaper was actually wired to the board. What closed it is a by-eye
  // Android pass, not a measurement; see the block above the cage-field
  // declarations.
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
    cageBorder: const Color(0xFFE6E9F2),
    cageBorderSelected: const Color(0xFF6FB1FF),
    cageBorderConflict: const Color(0xFFFF6B6B),
    cageSumText: const Color(0xFFFFFFFF),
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
          conflictText == other.conflictText &&
          cageBorder == other.cageBorder &&
          cageBorderSelected == other.cageBorderSelected &&
          cageBorderConflict == other.cageBorderConflict &&
          cageSumText == other.cageSumText;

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
    cageBorder,
    cageBorderSelected,
    cageBorderConflict,
    cageSumText,
  );
}
