// The selection screen's leaf widgets — the grid-size option and the difficulty
// chip. S1a.
//
// COPY-ADAPTED from Splendid's `_SizeOption` and `_DifficultyChip` (its
// app/lib/main.dart, lines 3189-3225 and 3227-3264 at e73e5c3), per
// docs/TRANSFER_MANIFEST.md's copy-clean mechanism. ⭐ THE FILTER LIST IS EMPTY,
// AND THAT WAS CHECKED RATHER THAN ASSUMED: the two class bodies were extracted
// whole (76 lines, `class _SizeOption` through the closing brace) and grepped
// for analytics, ad, haptic, settings, repository, audio and logging calls —
// zero hits, and no `async`/`await` either. So this is copy-clean in the strict
// sense rather than a filtered copy, and whatever the screen does on a tap
// happens DOWNSTREAM of these callbacks — the same finding game_controls.dart
// records for the control row.
//
// ⚠️ PUBLIC HERE, LIBRARY-PRIVATE THERE — the same deviation already taken for
// `ControlButton`, `NotesToggle`, `GridPainter` and `GridColors`, for the same
// two reasons: Killer splits its screens into files so the selection screen
// constructs these across a boundary, and a test lives in a different library
// again and could not build a private class.
// ⚠️ docs/SELECTION_SCREEN_DESIGN.md §5.1 names them `_SizeOption` /
// `_DifficultyChip` — those are the PORT SOURCE's names, written before the
// own-file rule was settled. The rename is what that rule requires, not a
// departure from the design.
//
// ⛔ COLOURS COME FROM `Theme.of(context).colorScheme`, NEVER from `GridColors`
// — that type declares itself the BOARD's colour set, resolved per build for
// painting. These are chrome, and Splendid reads the theme directly here too.

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import '../difficulty_label.dart';

/// One grid-size option — a tall rounded box that fills when selected.
///
/// ⛔ IT TAKES A `GridConfig`, NOT SPLENDID'S `int size`, AND THAT IS THE WHOLE
/// OF `AVAILABLE_BUCKETS_DESIGN.md` §1.2 LANDING AT THE LEAF. The availability
/// Map is keyed by `GridConfig`, so the screen holds configs already; taking an
/// int here would force the screen to unwrap one and the tap handler to rebuild
/// it, which is the geometry arithmetic in widget code invariant #4 exists to
/// prevent. Splendid performs exactly that reconstruction — `_gridSize == 9 ?
/// GridConfig.classic9() : GridConfig.six()` at two sites — and it disappears.
///
/// ⚠️ IT REPORTS A TAP AND RENDERS A STATE; IT OWNS NEITHER. `selected` is the
/// screen's `_config` comparison and `onTap` changes it there, so this widget
/// stays stateless and the selection has one home.
class SizeOption extends StatelessWidget {
  const SizeOption({
    super.key,
    required this.config,
    required this.selected,
    required this.onTap,
  });

  /// The geometry this option offers — and the source of its own label.
  final GridConfig config;

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 64,
        decoration: BoxDecoration(
          color: selected ? cs.primary : cs.surface,
          borderRadius: BorderRadius.circular(12),
          border: selected ? null : Border.all(color: cs.outline, width: 1.5),
        ),
        alignment: Alignment.center,
        child: Text(
          // Derived from the config, never passed in: one geometry, one label,
          // and no caller can name a 6×6 option "9×9".
          '${config.size}×${config.size}',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// One difficulty chip — a pill that fills when selected.
///
/// ⚠️ IT RENDERS THE TIER IT IS GIVEN AND ASKS NOTHING ABOUT AVAILABILITY. Which
/// chips exist at all is the screen's derived list — `_buckets[_config]`, sorted
/// on `Difficulty.index` (§5.1) — so this widget never has to know that the pool
/// carries no `beginner` or `expert`. A chip that filtered itself would be a
/// second definition of what the pool holds, which is exactly what
/// `availableBuckets()` exists to prevent.
class DifficultyChip extends StatelessWidget {
  const DifficultyChip({
    super.key,
    required this.difficulty,
    required this.selected,
    required this.onTap,
  });

  final Difficulty difficulty;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // ⭐ THROUGH THE SHARED HELPER AS OF P2. This read `difficulty.name[0]
    // .toUpperCase() + difficulty.name.substring(1)` inline; the Resume button
    // made it a third site, which is the trigger `statistics_screen.dart`'s own
    // comment set for extracting it. The rule now has one home
    // (`difficulty_label.dart`) and the reasoning it carried lives there.
    final label = difficulty.label;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? cs.primary : cs.surface,
          borderRadius: BorderRadius.circular(20),
          border: selected ? null : Border.all(color: cs.outline, width: 1.5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.white : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
