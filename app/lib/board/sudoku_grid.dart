// The board widget — resolves the colour set, sizes the canvas, and turns a
// tap into a (row, col).
//
// COPY-ADAPTED from Splendid's `SudokuGrid` (its app/lib/main.dart), per
// docs/TRANSFER_MANIFEST.md's copy-clean mechanism. Structure, layout and
// hit-testing are Splendid's unchanged; the deviations are the settled ones —
// it takes a [KillerPuzzle] plus a [Board] instead of a lone Board, derives the
// geometry from `puzzle.config` instead of a second parameter, and constructs
// the now-public [GridPainter] with the now-public [GridColors].

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import 'cage_perimeter.dart';
import 'grid_colors.dart';
import 'grid_painter.dart';

class SudokuGrid extends StatelessWidget {
  const SudokuGrid({
    super.key,
    required this.puzzle,
    required this.board,
    required this.cageRuns,
    required this.isGiven,
    required this.notes,
    required this.selected,
    required this.highlightedDigit,
    required this.showErrors,
    required this.boardVersion,
    required this.shakeAnimation,
    required this.shakingCell,
    required this.onCellTap,
    this.wallpaperActive = false,
  });

  /// The served puzzle — geometry, peer sets, and (from 2b) the cages.
  final KillerPuzzle puzzle;

  /// The player's in-progress grid.
  final Board board;

  /// The finished BASE cage outline, in lattice coordinates.
  ///
  /// ⛔ CAPTURED AT SERVE AND PASSED IN, like [isGiven] — NOT computed here.
  /// §1.5 derives it ONCE PER PUZZLE from immutable data, and this widget is a
  /// StatelessWidget rebuilt whenever its parent rebuilds, so computing it in
  /// `build` would fake per-build as per-puzzle. Its correct home is the future
  /// GameScreen's state, which computes it on serve and holds it; until that
  /// exists the obligation lives here, at the boundary, where GameScreen will
  /// satisfy it.
  ///
  /// Build it with `cageOutlineRuns(puzzle.config, puzzle.cages)`.
  final List<PerimeterEdge> cageRuns;

  /// Which cells came with the puzzle, captured AT SERVE TIME.
  ///
  /// ⚠️ NOT DERIVABLE LATER: the player writes into the same [board], so once
  /// play starts a non-empty cell no longer tells you whether it was a given.
  final List<List<bool>> isGiven;

  final List<List<Set<int>>> notes;
  final (int, int)? selected;
  final int highlightedDigit;
  final bool showErrors;
  final int boardVersion;
  final Animation<double> shakeAnimation;
  final (int, int)? shakingCell;
  final void Function(int row, int col) onCellTap;
  final bool wallpaperActive;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final gridColors = wallpaperActive
        ? GridColors.wallpaper()
        : (brightness == Brightness.dark
              ? GridColors.dark()
              : GridColors.light());
    return LayoutBuilder(
      builder: (context, constraints) {
        // ⚠️ THIS IS §1.1's SECOND cs DERIVATION — the hit-test one — AND IT IS
        // NOT A NEW ONE. It agrees with the painter's `size.width / n` only
        // because the caller keeps the box square. Nothing else may derive a
        // third; the painter passes its own down to whatever needs pixels.
        final cellSize = constraints.maxWidth / puzzle.config.size;
        return GestureDetector(
          onTapDown: (details) {
            final col = (details.localPosition.dx / cellSize).floor().clamp(
              0,
              puzzle.config.size - 1,
            );
            final row = (details.localPosition.dy / cellSize).floor().clamp(
              0,
              puzzle.config.size - 1,
            );
            onCellTap(row, col);
          },
          child: CustomPaint(
            size: Size(constraints.maxWidth, constraints.maxHeight),
            painter: GridPainter(
              puzzle: puzzle,
              board: board,
              cageRuns: cageRuns,
              isGiven: isGiven,
              notes: notes,
              selected: selected,
              highlightedDigit: highlightedDigit,
              showErrors: showErrors,
              boardVersion: boardVersion,
              shakeAnimation: shakeAnimation,
              shakingCell: shakingCell,
              colors: gridColors,
            ),
          ),
        );
      },
    );
  }
}
