// The win celebration — a confetti burst over the whole page on a solved grid.
//
// COPY-ADAPTED from Splendid's confetti mount (its app/lib/main.dart), per
// docs/TRANSFER_MANIFEST.md's copy-clean mechanism. ⭐ ONLY THE MOUNT SHAPE
// TRANSFERRED — `Align(topCenter)`, last child of a page-level `Stack`, outside
// the board's `ClipRRect`. Every tuning value below was decided for this board
// and none was inherited: Killer's grid carries cage outlines, sum labels and
// pencil marks, so a burst tuned for Splendid's flat grid buries a denser board.
//
// ⛔ THE MOUNT IS GATED BY THE CALLER, NOT BY THIS FILE. `GameScreen` adds this
// widget to its page `Stack` only when `MediaQuery.disableAnimationsOf` is
// false, so under reduce-motion it is ABSENT FROM THE TREE. ⚠️ A
// `SizedBox.shrink()` branch in here would be the wrong shape: an inert widget
// that is still present is indistinguishable from a live one to anything that
// can inspect the tree, which is exactly what the reduce-motion test asserts on.
//
// ⚠️ THE CONTROLLER IS THE SCREEN'S. `_GameScreenState` constructs it, disposes
// it, and calls `play()` from `_checkWin`. This widget renders a controller it
// does not own and must never start or stop it.

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';

/// How long one burst emits.
///
/// ⚠️ 2s, AND SPLENDID'S 3s WAS NOT INHERITED. Splendid cut its duration to
/// match an applause clip; Killer has no audio — GAME_SCREEN_DESIGN.md §8.1
/// excludes applause and the audio session — so that reason does not transfer
/// and the number had to be chosen rather than copied.
const Duration kWinConfettiDuration = Duration(seconds: 2);

/// The celebration palette — FIXED, and deliberately independent of the theme.
///
/// ⛔ NOT DERIVED FROM `colorScheme`, AND NOT `GridColors`. Three modes ship
/// (light / dark / wallpaper) and a theme-derived burst would be dullest exactly
/// where it needs to read hardest — over a photo. ⚠️ AND `GridColors` IS THE
/// BOARD'S SET, never a page-level one (see number_pad.dart's header, which
/// records the same boundary from the other side).
///
/// ⭐ SIX MAXIMALLY-SEPARATED HUES, WHICH IS THE ACTUAL RULE. Confetti reads as
/// celebration when the hues are far apart, not when they are harmonious — a
/// tuned palette reads as a design element and a spectrum reads as confetti.
///
/// ⚠️ WRITTEN AS EXPLICIT HEX, NOT AS `Colors.red` ETC. These are tuning values
/// that get looked at on a device; a literal is editable without asking which
/// Material shade the constant resolves to.
const List<Color> kWinConfettiColors = [
  Color(0xFFE53935), // red
  Color(0xFFFB8C00), // orange
  Color(0xFFFDD835), // yellow
  Color(0xFF43A047), // green
  Color(0xFF1E88E5), // blue
  Color(0xFF8E24AA), // purple
];

/// The full-page celebration layer.
///
/// ⚠️ EVERY TUNING VALUE HERE IS A STARTING POINT, NOT A SETTLED CONSTANT — the
/// same status `kLabelInsetRatio` carries in CAGE_BOARD_DESIGN.md §2.4. They
/// are dialled DOWN from Splendid (20 particles against 40, smaller sizes)
/// because this board is denser, and the completion dialog's "Close" action
/// exists so a player can sit and look at the solved grid — a burst that
/// obscures it defeats that. Settled on device, not here.
class WinConfetti extends StatelessWidget {
  const WinConfetti({super.key, required this.controller});

  /// Owned and disposed by `_GameScreenState`; played by its `_checkWin`.
  final ConfettiController controller;

  @override
  Widget build(BuildContext context) => Align(
    // Top-centre, so particles fall through the whole page rather than
    // erupting from behind the number pad.
    alignment: Alignment.topCenter,
    child: ConfettiWidget(
      confettiController: controller,
      blastDirectionality: BlastDirectionality.explosive,
      shouldLoop: false,
      numberOfParticles: 20,
      minimumSize: const Size(10, 10),
      maximumSize: const Size(18, 24),
      gravity: 0.25,
      emissionFrequency: 0.05,
      colors: kWinConfettiColors,
    ),
  );
}
