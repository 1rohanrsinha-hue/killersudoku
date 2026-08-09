// The digit pad — one row, `config.size` buttons wide at both geometries.
//
// COPY-ADAPTED from Splendid's `NumberPad` / `_PadButton` (its app/lib/main.dart),
// per docs/TRANSFER_MANIFEST.md's copy-clean mechanism. ⭐ NOTHING WAS FILTERED
// OUT: the pad's entire contribution to the digit path is `onDigit(d)` — no
// analytics, no ad call, no haptic, no settings read. Splendid's interleaved
// service calls all live in `_GameScreenState._onDigit`, downstream of this
// callback, and arrive with G3d.
//
// ⛔ COLOURS COME FROM `Theme.of(context).colorScheme` AND `brightness`, NEVER
// from `GridColors` — that is the BOARD's colour set. See game_controls.dart.

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import 'game_controls.dart' show kControlDisabledGray;

/// The row of digit buttons.
///
/// ⚠️ IT EMITS A DIGIT AND NOTHING ELSE. Every guard — is a cell selected, is it
/// a given, is the game over — belongs to the screen's `_onDigit`, so this
/// widget never has to know what a legal move is.
class NumberPad extends StatelessWidget {
  const NumberPad({
    super.key,
    required this.config,
    required this.onDigit,
    required this.exhausted,
  });

  /// Geometry, and therefore the button count: 9 at 9×9, 6 at 6×6.
  final GridConfig config;

  final void Function(int digit) onDigit;

  /// Digits already placed `config.size` times.
  ///
  /// ⛔ GREYED BUT STILL TAPPABLE, AND THE AMBIGUITY IS DELIBERATE. Grey here
  /// means "you have placed all of these", NOT "you may not press this" —
  /// `onTap` is untouched for an exhausted digit. Splendid's `_exhaustedDigits`
  /// counts PLACED cells rather than correct ones precisely so the pad cannot
  /// leak the solution, and disabling the button would turn that grey into a
  /// statement about the board being right. A test asserts an exhausted digit
  /// still fires; do not "fix" this into a disable.
  final Set<int> exhausted;

  @override
  Widget build(BuildContext context) {
    // One row at BOTH sizes: nine digits at 9×9, six at 6×6.
    //
    // ⛔ ERASE IS NOT IN THIS PAD, AT EITHER SIZE, AND THE REASON IS A
    // MEASUREMENT. Nine digits plus erase is ten buttons, which lands around
    // 24pt each on a small phone — under Apple's 44pt minimum target. Erase sits
    // beside Notes in the control row instead (a `ControlButton`, wired in G3d).
    // Keeping 6×6 consistent with 9×9 matters more than leaving it untouched:
    // one erase, one place, at both sizes. This is also why `_PadButton` has no
    // icon variant — erase was its only caller.
    //
    // Nine across is tight, so the gap tightens to 4 at 9×9 (from 6) to buy back
    // width. Splendid measured the worst case on a 375pt screen in wallpaper
    // mode, which costs the most padding: ~33pt per button against a ~16pt digit
    // glyph.
    final gap = config.size >= 9 ? 4.0 : 6.0;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          for (int d = 1; d <= config.size; d++) ...[
            if (d != 1) SizedBox(width: gap),
            Expanded(
              child: _PadButton(
                label: '$d',
                exhausted: exhausted.contains(d),
                onTap: () => onDigit(d),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One digit button. Digits only — see the erase note in [NumberPad.build].
class _PadButton extends StatelessWidget {
  const _PadButton({
    required this.label,
    required this.onTap,
    this.exhausted = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool exhausted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final isLight = brightness == Brightness.light;
    // ⭐ THE EXHAUSTED COLOUR IS `ControlButton`'s DISABLED PALETTE, IMPORTED
    // RATHER THAN REPEATED. That pair already ships on disabled Undo/Redo/Hint
    // and is therefore proven legible in wallpaper mode, where a fresh grey
    // would be a gamble against a photo behind a frosted panel. Splendid states
    // that reuse in a comment because both widgets sit in one file; Killer
    // splits them, so the constant is what keeps the two from drifting apart.
    //
    // ⚠️ It is the DISABLED colour on a button that stays fully tappable —
    // see [NumberPad.exhausted]. `onTap` is passed through untouched.
    final fgColor = exhausted
        ? (isLight ? kControlDisabledGray : cs.outline)
        : (isLight ? Colors.black : cs.onSurface);
    // No decoration, by design: these buttons have no fill in any mode. Carried
    // over as-is — Splendid records a light-grey / action-fill request as
    // deferred, so adding one here would be importing a change it declined.
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w600,
            color: fgColor,
          ),
        ),
      ),
    );
  }
}
