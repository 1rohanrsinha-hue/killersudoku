import 'package:flutter/material.dart';

import '../app_background.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE RULES SCREEN — copy-adapt from Splendid's `rules_screen.dart`.
//
// ⛔ THE SHELL PORTS; THE COPY DOES NOT. Splendid's rules describe CLASSIC
// Sudoku, and every one of its sections needed a Killer edit. Three of its
// claims are outright FALSE here and were deleted rather than adapted:
//
//   "digits printed in bold ... are givens"   9x9 Medium and Hard and ALL THREE
//                                             6x6 tiers ship GIVENS-FREE; only
//                                             9x9 Easy carries any (N=12). Most
//                                             Killer puzzles start empty.
//   "mute sound and vibration"                `GameSettings` has no sound field
//                                             and haptics are CUT (CLAUDE.md).
//                                             Neither control exists.
//   "Givens are never marked red"             near-vacuous with no givens, and
//                                             it crowded out the cage sentence.
//
// ⛔ THE CONFLICT COPY IS SPECIFIED WORD-FOR-WORD IN `CAGE_BOARD_DESIGN.md`
// §5.3 AND IS NOT FREE TEXT. Splendid's own header records that its "why is my
// digit red" copy was checked against source and must not be tidied without
// re-reading it; §5.3 widens that obligation with a second channel. Both halves
// are implemented in [_Sections]:
//
//   1. the existing sentence widens by one word: "row, column, or box" becomes
//      "row, column, box, OR CAGE";
//   2. a NEW sentence for the cage-sum case, describing the BORDER and not a
//      digit.
//
// ⛔ AND THE DELIBERATE ABSENCE IS AS LOAD-BEARING AS THE TEXT: there is NO
// sentence here about a cage that can no longer REACH its target, because the
// app does not flag that. §5.3 names promising it as the failure mode this
// file's copy discipline exists to prevent. **Do not "complete" the section by
// adding one.**
//
// ⚠️ IT READS NOTHING AND WRITES NOTHING. No state, no store, no engine call —
// which is why every number in it (the 3-to-6 budget range, the tier list) is a
// CLAIM ABOUT other code rather than a value read from it. The budgets were
// checked against `GameSettings.minBudget`/`maxBudget` when this was written;
// a future change there does not reach this file, so re-read it then.
// ═══════════════════════════════════════════════════════════════════════════

/// Static reference content: how Killer Sudoku is played.
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: _appBar(context, cs),
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: _Sections(wallpaperActive: wallpaperActive),
            ),
          ),
        ),
      ),
    );
  }

  /// ⛔ `settings_screen.dart`'s FOUR-PART IDIOM, NOT SPLENDID'S — the same
  /// mechanism reached by copying the file next door rather than re-importing
  /// the port source. `extendBodyBehindAppBar: true`, a transparent `AppBar`, an
  /// explicit `systemOverlayStyle`, and the manual `Padding(top:
  /// kToolbarHeight)` are ONE mechanism, not four choices: an `AppBar` with no
  /// explicit style derives one from its background colour, and a TRANSPARENT
  /// background estimates as dark (alpha is ignored), asking for light glyphs on
  /// a white screen.
  ///
  /// ⚠️ UNLIKE THE SETTINGS SCREEN, NOTHING HERE CAN CHANGE THE WALLPAPER WHILE
  /// THE ROUTE IS OPEN — this screen has no picker — so the style cannot go
  /// stale behind it. The explicit style is still required; only the re-derive
  /// argument does not apply.
  PreferredSizeWidget _appBar(BuildContext context, ColorScheme cs) => AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: appOverlayStyle(
          darkBackground: darkBackgroundFor(context, appWallpaperNotifier.value),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'How to play',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        centerTitle: true,
      );
}

class _Sections extends StatelessWidget {
  const _Sections({required this.wallpaperActive});

  final bool wallpaperActive;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── 1. THE GOAL ───────────────────────────────────────────────────
        _Heading('The goal'),
        _Body(
          'Fill every empty cell so that each row, each column, and each box '
          'contains every digit exactly once, with no repeats.',
        ),
        _Body(
          'A 9×9 grid uses the digits 1–9 and nine 3×3 boxes. A 6×6 grid uses '
          '1–6 and six 2×3 boxes.',
        ),
        // ⛔ SPLENDID'S GIVENS SENTENCE IS DELETED, NOT ADAPTED — see the file
        // header. What replaces it is the opposite claim, and it is the one
        // that is true of this pool.
        _Body(
          'Killer Sudoku adds cages, and most puzzles start with an empty '
          'grid — so the cages are what you solve from.',
        ),
        _Body(
          'Every puzzle has exactly one solution, and you never need to guess '
          'to find it.',
        ),
        _Gap(),

        // ── 2. CAGES ──────────────────────────────────────────────────────
        _Heading('Cages'),
        _Body(
          "The dashed outlines are cages. The small number in a cage's "
          'top-left corner is its target: the digits inside must add up to '
          'exactly that.',
        ),
        _Body(
          "A digit can't repeat inside a cage either — so a two-cell cage "
          "summing to 4 can't be 2 and 2.",
        ),
        _Body(
          'Cages can cross box boundaries, and every cell belongs to exactly '
          'one cage.',
        ),
        _Gap(),

        // ── 3. PLAYING A GAME ─────────────────────────────────────────────
        _Heading('Playing a game'),
        _Body(
          'Entering digits — Tap a cell to select it, then tap a number. Tap a '
          'different number to replace it; tapping the number already in the '
          'cell does nothing. A digit greys out on the number pad once you have '
          'placed it as many times as it can appear — nine 7s on a 9×9 board. '
          'It stays tappable; the grey is just a reminder that you are out of '
          'them.',
        ),
        _Body(
          'Notes — Turn on Notes to pencil in candidates. A cell can hold as '
          "many notes as you like. Entering a real digit clears that cell's "
          'notes automatically.',
        ),
        _Body(
          'Erase — Clears the selected cell. In Notes mode it clears that '
          "cell's notes instead.",
        ),
        _Body(
          'Undo / Redo — Unlimited, all the way back to the start of the game.',
        ),
        _Body(
          "Some puzzles start with a few digits already filled in. Those can't "
          'be changed.',
        ),
        _Body(
          'Pause — Hides the board and stops the clock. Your game is saved as '
          'you play and resumes where you left off, even if you close the app. '
          "Finished games aren't offered again. One caveat: if you force-quit "
          'from the app switcher, the board is still saved, but the clock may '
          'lose the seconds since your last move.',
        ),
        _Gap(),

        // ── 4. RED DIGITS AND RED CAGES ───────────────────────────────────
        //
        // ⛔ CAGE_BOARD_DESIGN.md §5.3, BOTH HALVES. The first sentence is
        // Splendid's widened by one word; the second has no Splendid analogue
        // at all. Neither is free text — see the file header.
        _Heading('Red digits and red cages'),
        _Body(
          'A digit turns red when it repeats another digit in the same row, '
          'column, box, or cage.',
        ),
        _Body(
          "A cage's outline turns red in two cases: when the digits already in "
          'it add up to more than its target, and when the cage is full but '
          "its digits don't add up to the target — whether they come to too "
          'much or too little.',
        ),
        // ⚠️ THE "BLAMES NO DIGIT" LINE IS §5.2's BEHAVIOUR MADE VISIBLE: a
        // cage-level conflict reddens the border and fires no shake, because
        // there is no single cell to blame.
        _Body(
          "A cage outline going red doesn't blame any one digit, so no digit "
          'turns red with it.',
        ),
        _Body(
          'Red means two things contradict each other — it does not mean the '
          'app is checking your answer against the solution. A digit can be '
          'wrong without turning red, and a correct digit can turn red because '
          'it clashes with a wrong one you entered earlier.',
        ),
        _Body(
          'You can switch this off with Error highlighting in Settings.',
        ),
        _Gap(),

        // ── 5. MISTAKES ───────────────────────────────────────────────────
        _Heading('Mistakes'),
        _Body(
          "Every digit you place that doesn't match the solution counts as a "
          'mistake. Run out of mistakes and the game ends.',
        ),
        _Body(
          'You start with 3, adjustable from 3 to 6 in Settings before a game '
          'begins.',
        ),
        // ⭐ THE TWO CHANNELS, KEPT APART IN THE COPY BECAUSE THEY ARE KEPT
        // APART IN THE CODE (CLAUDE.md's mistake-vs-conflict rule). A cage
        // conflict is a rule violation the player can see and fix; it never
        // reaches the counter.
        _Body(
          "A cage outline turning red is not a mistake and doesn't count "
          'against you.',
        ),
        _Gap(),

        // ── 6. HINTS ──────────────────────────────────────────────────────
        _Heading('Hints'),
        _Body(
          'A hint fills in the correct digit for one cell — the cell you have '
          "selected, or the first empty one if you haven't picked any.",
        ),
        _Body(
          'You get 3 per game by default, adjustable from 3 to 6 in Settings. '
          'Hints count against your budget, not against your time: a solve '
          'still sets a best time even if you used them.',
        ),
        _Gap(),

        // ── 7. YOUR STATS ─────────────────────────────────────────────────
        _Heading('Your stats'),
        _Body(
          'Best times and success rates are tracked separately for each '
          'difficulty and each grid size, so a 6×6 Hard time is never compared '
          'against a 9×9 Hard one.',
        ),
        _Body(
          'A game counts as started the moment you enter your first digit — '
          "opening a puzzle and backing out doesn't count against you. A game "
          'counts as a success when you complete it correctly.',
        ),
        // ⭐ `eligibleForBestTime: !isReplay`, MADE VISIBLE. Nothing in the app
        // told the player this before.
        _Body(
          "Replaying a puzzle you've already seen records the game but never "
          'sets a best time.',
        ),
        _Gap(),

        // ── 8. MAKING IT YOURS ────────────────────────────────────────────
        _Heading('Making it yours'),
        _Body(
          'Wallpaper — Settings offers photo backgrounds, or a plain light or '
          'dark theme.',
        ),
        _Body(
          'Also in Settings: hide the timer, and turn off same-number '
          'highlighting or error highlighting.',
        ),
        // ⛔ SPLENDID'S "mute sound and vibration" IS DELETED — see the file
        // header. This says what Killer actually does: one sound, no toggle,
        // no haptics.
        _Body(
          'A short round of applause plays when you finish a puzzle. There is '
          "no in-app switch for it — your phone's mute switch and volume "
          'control it.',
        ),
      ],
    );
    // ⛔ LONG-FORM PROSE OVER A PHOTO IS THE WORST CASE FOR LEGIBILITY IN THIS
    // APP — worse than the statistics table, which is short strings on a grid.
    // The body copy gets an opaque panel in wallpaper mode for the same reason
    // the dialogs force an opaque card; light and dark already sit on a legible
    // surface. Ported reasoning and ported widget.
    if (!wallpaperActive) return content;
    return FrostedPanel(
      tint: cs.surface,
      borderRadius: 16,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: content,
    );
  }
}

/// A section title.
///
/// ⛔ NOT `settings_screen.dart`'s `_SectionHeader`, WHICH IS A DIFFERENT THING:
/// that one is a 14pt letter-spaced ALL-CAPS label for a settings group. This is
/// an 18pt sentence-case heading over prose. Sharing one widget between them
/// would make every future tweak to either a decision about both.
class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: cs.onSurface,
        ),
      ),
    );
  }
}

/// One paragraph of body copy.
class _Body extends StatelessWidget {
  const _Body(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 15,
          height: 1.45,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The gap between sections.
class _Gap extends StatelessWidget {
  const _Gap();

  @override
  Widget build(BuildContext context) => const SizedBox(height: 16);
}
