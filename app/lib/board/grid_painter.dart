// The board painter — three phases, one CustomPainter, one paint().
//
// COPY-ADAPTED from Splendid's `_GridPainter` (its app/lib/main.dart), per
// docs/TRANSFER_MANIFEST.md's copy-clean mechanism. The render behaviour is
// Splendid's: the same phase order, the same geometry, the same paints.
//
// FOUR DELIBERATE DEVIATIONS, all settled before this was written:
//
//  1. PUBLIC, not library-private — the three-file split means sudoku_grid.dart
//     constructs this across a file boundary.
//  2. It takes a [KillerPuzzle] AND a [Board]. The puzzle carries geometry and
//     the Killer-aware peer sets; the Board is the mutable in-progress grid.
//     Splendid's single `Board puzzle` cannot answer a peers query.
//  3. No separate `config` param — [config] is derived from `puzzle.config`.
//     Two sources for one value is the drift-defect class.
//  4. ⛔ THE CONFLICT CHECK USES `unitPeersOf`, NOT `Board.isValidPlacement`.
//     See [_repeatsInUnit].
//
// ⛔ WHAT IS NOT HERE, DELIBERATELY: phase 2.5 (cage borders), the sum label,
// and §2's contentRect inset. Those are step 2b. This file paints phases 1, 2
// and 3 exactly as Splendid does, and `_cellRect` is the FULL cell — re-basing
// it now would shrink every selection and same-number fill, since phase 1's
// backgrounds and phase 3's value origin share it.

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import 'grid_colors.dart';

class GridPainter extends CustomPainter {
  GridPainter({
    required this.puzzle,
    required this.board,
    required this.isGiven,
    required this.notes,
    required this.selected,
    required this.highlightedDigit,
    required this.showErrors,
    required this.boardVersion,
    required this.shakeAnimation,
    required this.shakingCell,
    required this.colors,
  }) : super(repaint: shakeAnimation);

  /// The served puzzle: geometry, the Killer-aware peer sets, and (from 2b) the
  /// cages. Immutable for the life of a game.
  final KillerPuzzle puzzle;

  /// The player's in-progress grid, mutated in place. [boardVersion] is what
  /// tells the painter it changed — see [shouldRepaint].
  final Board board;

  final List<List<bool>> isGiven;
  final List<List<Set<int>>> notes;
  final (int, int)? selected;
  final int highlightedDigit;
  final bool showErrors;
  final int boardVersion;
  final Animation<double> shakeAnimation;
  final (int, int)? shakingCell;
  final GridColors colors;

  /// Derived, never passed — one source for the geometry.
  GridConfig get config => puzzle.config;

  static const _thin = 1.0;
  static const _thick = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final n = config.size;
    // ⛔ THE ONE CELL-SIZE DERIVATION AT PAINT TIME. CAGE_BOARD_DESIGN.md §1.1
    // records that cs is already derived twice — here, and in the widget for
    // hit-testing — and warns against a third. Anything needing it (2b's
    // perimeter-to-pixels conversion included) takes it as a parameter from
    // here, as _drawValue and _drawNotes already do.
    final cellSize = size.width / n;

    // 1. Cell backgrounds.
    if (selected != null) {
      final (selRow, selCol) = selected!;
      final selBox = config.boxIndex(selRow, selCol);
      final zonePaint = Paint()..color = colors.zoneHighlight;
      final selPaint = Paint()..color = colors.selectedCell;
      final sameNumPaint = Paint()..color = colors.sameNumberHighlight;

      for (var r = 0; r < n; r++) {
        for (var c = 0; c < n; c++) {
          if (r == selRow && c == selCol) {
            canvas.drawRect(_cellRect(r, c, cellSize), selPaint);
          } else if (highlightedDigit != 0 &&
              board.valueAt(r, c) == highlightedDigit) {
            canvas.drawRect(_cellRect(r, c, cellSize), sameNumPaint);
          } else if (r == selRow ||
              c == selCol ||
              config.boxIndex(r, c) == selBox) {
            canvas.drawRect(_cellRect(r, c, cellSize), zonePaint);
          }
        }
      }
    }

    // 2. Grid lines.
    final thinPaint = Paint()
      ..color = colors.thinLine
      ..strokeWidth = _thin
      ..style = PaintingStyle.stroke;
    final thickPaint = Paint()
      ..color = colors.thickLine.withAlpha(179)
      ..strokeWidth = _thick
      ..style = PaintingStyle.stroke;

    for (var col = 0; col <= n; col++) {
      final x = col * cellSize;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        _lineWeight(col, n, config.boxCols, thinPaint, thickPaint),
      );
    }
    for (var row = 0; row <= n; row++) {
      final y = row * cellSize;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        _lineWeight(row, n, config.boxRows, thinPaint, thickPaint),
      );
    }
    final borderInset = _thick / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          borderInset,
          borderInset,
          size.width - _thick,
          size.height - _thick,
        ),
        const Radius.circular(8),
      ),
      thickPaint,
    );

    // ⛔ PHASE 2.5 — the cage borders — BELONGS BETWEEN HERE AND PHASE 3, above
    // the grid lines it must out-rank and below the digits it must never
    // occlude (§3). It is step 2b; nothing paints it yet.

    // 3. Cell content — value or notes.
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final v = board.valueAt(r, c);
        if (v != 0) {
          _drawValue(canvas, r, c, v, cellSize);
        } else if (notes[r][c].isNotEmpty) {
          _drawNotes(canvas, r, c, notes[r][c], cellSize);
        }
      }
    }
  }

  /// True when [v] already appears in a cell sharing a unit with ([r], [c]).
  ///
  /// ⛔ THIS IS THE CONTAINMENT SEAM, AND IT IS WHY `Board.isValidPlacement`
  /// DOES NOT APPEAR IN THIS FILE. Splendid asks the classic question — row,
  /// column and box only — which CLAUDE.md confines to `board.dart` and
  /// `solved_grid_builder.dart`, and which §6.7 greps `app/lib` to keep out.
  ///
  /// ⭐ `unitPeersOf` returns row ∪ column ∪ box ∪ cage in ONE set, with the
  /// cell itself already removed, so this is one membership sweep and THE
  /// CLASSIC THREE ARE PRESERVED rather than replaced: red fires on a row,
  /// column or box repeat exactly as Splendid does today, and now also on a
  /// cage repeat (§5.2 channel A, resolution #6). The narrow reading — only
  /// cage repeats redden — would silently drop the classic three.
  ///
  /// ⚠️ THE CHECK IS CAGE-AWARE FROM PORT TIME; CAGE RENDERING IS 2b. Different
  /// steps, and this is not the cage layer arriving early.
  bool _repeatsInUnit(int r, int c, int v) {
    for (final (peerRow, peerCol) in puzzle.unitPeersOf(r, c)) {
      if (board.valueAt(peerRow, peerCol) == v) return true;
    }
    return false;
  }

  void _drawValue(Canvas canvas, int r, int c, int v, double cellSize) {
    final given = isGiven[r][c];
    final conflict = showErrors && !given && _repeatsInUnit(r, c, v);
    final isShaking =
        shakingCell != null && r == shakingCell!.$1 && c == shakingCell!.$2;
    final xShake = isShaking ? shakeAnimation.value : 0.0;

    final tp = TextPainter(
      text: TextSpan(
        text: '$v',
        style: TextStyle(
          fontSize: cellSize * 0.62,
          fontWeight: given ? FontWeight.w700 : FontWeight.w500,
          color: given
              ? colors.givenText
              : conflict
              ? colors.conflictText
              : colors.enteredText,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    tp.paint(
      canvas,
      Offset(
        c * cellSize + (cellSize - tp.width) / 2 + xShake,
        r * cellSize + (cellSize - tp.height) / 2,
      ),
    );
  }

  void _drawNotes(
    Canvas canvas,
    int r,
    int c,
    Set<int> cellNotes,
    double cellSize,
  ) {
    // Mini-grid: digit d occupies position (row, col) derived from GridConfig
    // box geometry so the layout adapts to both 6×6 and 9×9.
    final noteW = cellSize / config.boxCols;
    final noteH = cellSize / config.boxRows;
    final noteFontSize = cellSize * 0.22;

    for (final d in cellNotes) {
      final noteRow = (d - 1) ~/ config.boxCols;
      final noteCol = (d - 1) % config.boxCols;

      final tp = TextPainter(
        text: TextSpan(
          text: '$d',
          style: TextStyle(
            fontSize: noteFontSize,
            fontWeight: FontWeight.w500,
            color: colors.noteText,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      tp.paint(
        canvas,
        Offset(
          c * cellSize + noteCol * noteW + (noteW - tp.width) / 2,
          r * cellSize + noteRow * noteH + (noteH - tp.height) / 2,
        ),
      );
    }
  }

  /// The FULL cell rect — phase 1's fill and phase 3's value origin both read
  /// it. §2's contentRect inset is 2b, and re-basing this instead of adding a
  /// separate content rect would shrink every background fill.
  Rect _cellRect(int row, int col, double cellSize) =>
      Rect.fromLTWH(col * cellSize, row * cellSize, cellSize, cellSize);

  Paint _lineWeight(int idx, int n, int boxDim, Paint thin, Paint thick) {
    if (idx == 0 || idx == n || idx % boxDim == 0) return thick;
    return thin;
  }

  /// ⚠️ `board` IS ABSENT HERE ON PURPOSE, AS IN SPLENDID: it is mutated in
  /// place, so comparing it would compare one object with itself. [boardVersion]
  /// is the proxy the caller bumps on every edit.
  ///
  /// ⚠️ `puzzle` is absent for the same structural reason — it is immutable for
  /// the life of a game, and a new puzzle arrives with a rebuilt widget. If a
  /// puzzle is ever swapped in place without [boardVersion] moving, nothing
  /// repaints.
  @override
  bool shouldRepaint(GridPainter old) =>
      old.selected != selected ||
      old.highlightedDigit != highlightedDigit ||
      old.showErrors != showErrors ||
      old.boardVersion != boardVersion ||
      old.shakingCell != shakingCell ||
      old.colors != colors;
}
