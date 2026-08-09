// The game screen's control-row widgets — Undo / Redo / Erase / Hint pills and
// the Notes toggle.
//
// COPY-ADAPTED from Splendid's `_ControlButton` and `_NotesToggle` (its
// app/lib/main.dart), per docs/TRANSFER_MANIFEST.md's copy-clean mechanism.
// ⭐ THE FILTER LIST IS EMPTY, AND THAT IS WHY THESE CAME FIRST: neither widget
// contains an analytics call, an ad call, a haptic or a settings read. Every
// interleaved service call on Splendid's control path lives in its
// `_GameScreenState`, not in these widgets, so this is copy-clean in the strict
// sense rather than a filtered copy.
//
// ⚠️ PUBLIC HERE, LIBRARY-PRIVATE THERE — the same deviation already taken for
// `GridPainter` and `GridColors`, for the same two reasons: Killer splits its
// screens into files so the game screen constructs these across a boundary, and
// a test lives in a different library again and could not build a private class.
//
// ⛔ COLOURS COME FROM `Theme.of(context).colorScheme` AND `brightness`, NEVER
// from `GridColors`. That type declares itself the BOARD's colour set, resolved
// per build for painting; these are chrome, and Splendid reads the theme
// directly here too.

import 'package:flutter/material.dart';

/// The resting background of a control pill in LIGHT mode.
///
/// Splendid's module-level `_lightControlGray`, carried over by value.
const Color kLightControlGray = Color(0xFFD0D0D0);

/// The DISABLED foreground in light mode — and it is shared on purpose.
///
/// ⛔ EXPORTED SO THE SHARING IS COMPILER-ENFORCED, WHICH IS A DELIBERATE
/// IMPROVEMENT ON THE PORT SOURCE RATHER THAN A LIBERTY. Splendid's `_PadButton`
/// carries a comment saying its exhausted colour "reuses `_ControlButton`'s
/// DISABLED palette rather than a fresh grey", because that pair is already
/// shipping on disabled Undo/Redo/Hint and is therefore proven legible in
/// wallpaper mode, where a new colour would be a gamble against a photo behind a
/// frosted panel. In one 3,264-line file that relationship can live in a
/// comment; across the two files Killer splits these into, a repeated literal
/// would be two sources for one value and would drift. [NumberPad]'s button
/// imports this constant so the claim cannot quietly stop being true.
///
/// The dark-mode half of the pair is `cs.outline`, which needs no constant — it
/// is already one name resolved from the theme.
const Color kControlDisabledGray = Color(0xFF757575);

/// One control-row pill: an icon, a label, and an optional tap.
///
/// ⛔ ENABLED IS DERIVED PURELY FROM `onTap != null`, AND IT MUST STAY THAT WAY —
/// this is load-bearing, not a shortcut. Splendid records the failure it
/// prevents: a button that swaps identity when its counter hits zero renders
/// ENABLED while still labelled with the old action, and then does the new one —
/// a tap-trap. A separate `enabled` flag makes that state expressible. With the
/// callback as the single source, a control the caller has nothing to do with is
/// visibly and behaviourally dead in one step.
class ControlButton extends StatelessWidget {
  const ControlButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;

  /// Null disables the control — see the class comment. There is deliberately
  /// no `enabled` parameter.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final enabled = onTap != null;
    final fgColor = enabled
        ? (brightness == Brightness.light ? Colors.black : cs.onSurfaceVariant)
        : (brightness == Brightness.light ? kControlDisabledGray : cs.outline);
    final bgColor = brightness == Brightness.light
        ? kLightControlGray
        : cs.surface;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(8),
          border: brightness == Brightness.light
              ? null
              : Border.all(color: cs.outline, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: fgColor),
            const SizedBox(width: 5),
            // ⛔ FLEXIBLE + ONE LINE + ELLIPSIS — A LAYOUT CONSTRAINT, NOT
            // TYPOGRAPHY, AND THE SAME FIX `_StatusColumn` CARRIES. Three
            // controls share a row, so each button's inner width is about a
            // third of the screen minus padding; an unconstrained label
            // OVERFLOWS it rather than shrinking. That is a real defect this
            // file shipped with at cc189d1 — it went unseen because G3b mounted
            // the control row under `Visibility(maintainSize:)`, and `RenderFlex`
            // reports overflow when it PAINTS, not when it lays out. Un-hiding
            // the surface in G3d is what surfaced it.
            //
            // ⭐ THIS SHAPE CANNOT MOVE THE BOARD, which is why it is the right
            // fix: `Flexible` constrains WIDTH only, and the height is pinned by
            // the `Container(height: 40)` above. The board's side is
            // min(availableWidth, availableHeight) with this block's HEIGHT
            // subtracted — untouched here. Shortening labels, shrinking the font
            // or recomposing the row would all put that at risk.
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: fgColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The notes-mode toggle — a pill that fills when active.
///
/// ⚠️ IT REPORTS A TAP AND RENDERS A STATE; IT OWNS NEITHER. `active` is the
/// screen's `_notesMode` and `onToggle` flips it there, so this widget stays
/// stateless and the mode has one home.
class NotesToggle extends StatelessWidget {
  const NotesToggle({super.key, required this.active, required this.onToggle});

  final bool active;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final iconLabelColor = active ? Colors.white : cs.onSurfaceVariant;
    return GestureDetector(
      onTap: onToggle,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: active ? cs.primary : cs.surface,
          borderRadius: BorderRadius.circular(8),
          border: active ? null : Border.all(color: cs.outline, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_outlined, size: 20, color: iconLabelColor),
            const SizedBox(width: 5),
            // Same constraint, same reason as [ControlButton]'s — and "Notes" is
            // one of the two labels that overflowed furthest, since it is five
            // characters against a four-character budget.
            Flexible(
              child: Text(
                'Notes',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: iconLabelColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
