import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE TIER LABEL — one definition of how a `Difficulty` is shown to a player.
//
// ⭐ EXTRACTED AT THE THIRD SITE, WHICH IS EXACTLY WHERE THE SECOND SITE SAID TO
// EXTRACT IT. `statistics_screen.dart`'s `_difficultyLabel` carried the rule:
// *"A THIRD CAPITALISATION SITE, NAMED RATHER THAN EXTRACTED …Two sites do not
// earn a shared helper; naming it beats letting a third accumulate silently."*
// P2's Resume button is that third site, so the helper lands now rather than a
// third inline copy accumulating silently — which is the outcome that comment
// existed to prevent.
//
// ⛔ THE THREE CALL SITES ARE THE WHOLE POINT: the difficulty chip
// (`selection_controls.dart`), the statistics table (`statistics_screen.dart`)
// and the Resume button (`selection_screen.dart`). A fourth inline
// `name[0].toUpperCase()` anywhere in `app/lib` is the defect this file exists
// to make unnecessary.
//
// ⚠️ IT READS ONLY THE `name`. `Difficulty`'s ORDINAL is meaningful — the engine's
// `tier_table.dart` documents it — and nothing here depends on it, so a future
// tier inserted mid-enum cannot change what any of these three render.
// ═══════════════════════════════════════════════════════════════════════════

extension DifficultyLabel on Difficulty {
  /// The player-facing tier name: `Difficulty.easy` -> `'Easy'`.
  ///
  /// ⚠️ ASCII-ONLY BY THE DATA IT IS GIVEN, not by a guarantee. `Difficulty`'s
  /// members are English identifiers, so `[0]` is a whole grapheme; this is not
  /// a general-purpose capitaliser and must not be reused as one. Localisation
  /// would replace this method rather than extend it.
  String get label => name[0].toUpperCase() + name.substring(1);
}
