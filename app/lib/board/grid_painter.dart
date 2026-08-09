// The board painter — one CustomPainter, one paint(), phases 1, 2, 2.5 and 3.
//
// COPY-ADAPTED from Splendid's `_GridPainter` (its app/lib/main.dart), per
// docs/TRANSFER_MANIFEST.md's copy-clean mechanism. Phases 1, 2 and 3 are
// Splendid's render behaviour; phase 2.5 and the cage-sum label are Killer's
// own and have no Splendid analogue — its board is a plain grid with no cage
// concept.
//
// FOUR DELIBERATE DEVIATIONS FROM THE PORT, all settled before it was written:
//
//  1. PUBLIC, not library-private — the three-file split means sudoku_grid.dart
//     constructs this across a file boundary.
//  2. It takes a [KillerPuzzle] AND a [Board]. The puzzle carries geometry, the
//     cages and the Killer-aware peer sets; the Board is the mutable
//     in-progress grid.
//  3. No separate `config` param — [config] is derived from `puzzle.config`.
//  4. ⛔ THE CONFLICT CHECK IS THE ENGINE'S, NOT THIS FILE'S. Channel A —
//     a repeat within row, column, box or CAGE — lives on
//     `KillerPuzzle.digitRepeatsAt`, a `unitPeersOf` sweep and never
//     `Board.isValidPlacement`. See [digitConflictAt], which adds the ink gate
//     and nothing else. The rule was LIFTED out of this file into the engine so
//     the game screen could reach it too; it is not duplicated here.

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import 'cage_perimeter.dart';
import 'grid_colors.dart';

/// The fraction of a cell reserved — top and left — for the cage-sum label
/// (CAGE_BOARD_DESIGN.md §2.4).
///
/// ⏸ DELIBERATELY NOT TUNED. §7.1 resolution 4 defers this and the value-font
/// ratio TOGETHER to invariant #7's on-device prototype — smallest target
/// screen, a 5-cell cage spanning boxes — because they trade against each other
/// and neither can be judged alone. 0.26 is §2.4's derived starting point: a
/// two-glyph label needs about 1.1 × fontSize of width, and a label font of
/// about 0.9 × inset keeps two digits inside the corner.
const double kLabelInsetRatio = 0.26;

// ── Cage ink, and where these numbers come from ──────────────────────────────
//
// ⚠️ THE DESIGN DOC SPECIFIES NO STROKE WIDTH AND NO DASH PATTERN. These are
// derived from the spike (spike/cage_perimeter/cage_perimeter_spike.dart),
// which drew at cs = 48 with a 2.5 px stroke and a 6/4 dash — expressed here as
// RATIOS OF cs so they scale with the board instead of pinning one screen.
// They inherit §7.1 resolution 4's deferral: the on-device prototype settles
// them alongside the label inset.
const double _cageStrokeRatio = 2.5 / 48;
const double _cageDashRatio = 6 / 48;
const double _cageGapRatio = 4 / 48;

/// How much thicker an overlay stroke is than the resting one.
///
/// ⛔ BOTH OVERLAYS USE IT, AND THAT IS A CORRECTNESS REQUIREMENT RATHER THAN A
/// STYLE CHOICE. §5.1 says selection thickens the outline, and §7.1 says
/// conflict paints ABOVE selection so a cage that is both reads red. If the
/// conflict pass were thinner than the selected pass, the blue underneath would
/// peek out around the red and the cage would read as neither. Equal width is
/// what makes "conflict wins" actually win.
const double _cageOverlayStrokeMultiplier = 1.6;

/// One pass of phase 2.5: WHAT to paint and in WHICH ink, before any of it
/// becomes pixels.
///
/// ⭐ THE SEAM EXISTS SO THE ORDERING DECISION IS TESTABLE (§6.9). What can be
/// wrong here is a Dart decision — whether a cage is in conflict, and whether
/// conflict paints after selection — not a rasterised pixel. Asserting against
/// this list tests our logic; sampling the canvas would test Flutter's
/// rasteriser.
class CageLayer {
  const CageLayer(this.cage, this.color, {required this.overlay});

  /// The cage this pass outlines, or NULL for the base layer.
  ///
  /// ⭐ NULL IS NOT A MISSING VALUE — it is resolution #1's point made in the
  /// type. The base layer is the deduped runs of EVERY cage, in which a shared
  /// side is one stroke owned by NEITHER neighbour, so there is no single cage
  /// to name. Overlays are per-cage and therefore always carry one.
  final Cage? cage;

  final Color color;

  /// Overlay passes stroke thicker and are not deduped (§1.5).
  final bool overlay;
}

class GridPainter extends CustomPainter {
  GridPainter({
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
    required this.colors,
  }) : super(repaint: shakeAnimation);

  /// The served puzzle: geometry, the cages, and the Killer-aware peer sets.
  /// Immutable for the life of a game.
  final KillerPuzzle puzzle;

  /// The player's in-progress grid, mutated in place. [boardVersion] is what
  /// tells the painter it changed — see [shouldRepaint].
  final Board board;

  /// The finished BASE outline: emitted, validated, boundary-dropped, deduped
  /// and merged, in LATTICE coordinates.
  ///
  /// ⛔ PASSED IN, NEVER COMPUTED HERE. §1.5 says the base outline is derived
  /// ONCE PER PUZZLE, and a painter is rebuilt on every `SudokuGrid.build` —
  /// so computing it here (or in the widget) would fake per-build as
  /// per-puzzle. The obligation sits at the widget boundary, where the future
  /// GameScreen holds it across rebuilds. The two OVERLAYS are per-paint and
  /// one cage each, which is cheap and correct — see [_overlayRuns].
  final List<PerimeterEdge> cageRuns;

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
    // hit-testing — and warns against a third. Everything below takes it as a
    // parameter, including the perimeter-to-pixels conversion.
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

    // ⭐ THE CAGE-SUM TALLY — BUILT ONCE PER PAINT, HERE, BEFORE PHASE 2.5
    // (§5.4). Never per cell inside the content loop, which would be
    // O(cells × cage size) every frame.
    //
    // ⚠️ It is a PURE FUNCTION of (board, cages) and nothing stores it. Moving
    // sum conflicts into the border channel looks like it introduces cage state
    // — a "this cage is in conflict" bit — but a stored flag would need
    // invalidating on EVERY path that mutates the board, which is exactly the
    // staleness boardVersion exists to make impossible.
    //
    // ⛔ THAT SET IS OPEN, AND THIS COMMENT DELIBERATELY DOES NOT LIST IT. Every
    // mutating setState bumps boardVersion by construction, so a derived value
    // is covered by the idiom and not by a checklist — and new paths arrive with
    // the surfaces that own them (hint with G4, restore with persistence, reset
    // with Settings). This comment DID name "six mutation paths (digit, erase,
    // undo, redo, hint, restore)" and omitted reset, a real board mutation; no
    // integer was right for both codebases at once. Cache anything here and it
    // is boardVersion you rely on, never a count. See CAGE_BOARD_DESIGN.md §5.4.
    // (The tally is built inside cageLayers, which is called EXACTLY ONCE here.)
    final layers = cageLayers();

    // 2.5 Cage borders. Above phase 2 so a cage side out-ranks the thin grid
    // line it runs along; below phase 3 so no border can occlude a digit (§3).
    _paintCageBorders(canvas, cellSize, layers);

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

    // 3, continued — the sum labels, LAST. Values/notes and labels cannot
    // overlap (§2.2 reserves the corner in every cell), so their relative order
    // is free; §3 specifies labels last so the rule is stated rather than
    // incidental.
    _drawCageSums(canvas, cellSize);
  }

  // ── Phase 2.5 ──────────────────────────────────────────────────────────────

  /// Which cages are provably wrong, keyed by cage (§5.2 channel B).
  ///
  /// ⭐ (b) AND (c) ARE ONE RULE, NOT TWO: "the cage's total is now provably
  /// wrong" — true when a partial cage has already overshot its target, AND
  /// when a complete cage lands anywhere but on it, OVER OR UNDER. An
  /// implementation testing only `total > sum` passes the overshoot case and
  /// silently fails every undershooting full cage.
  ///
  /// ⛔ SUM-UNREACHABLE STAYS OUT. "These empty cells can no longer reach the
  /// target" is a DEDUCTION about digits not yet placed; both rules here are
  /// FACTS about what is visibly on the board. Marking unreachable red would
  /// hand the player a free solver, and it is explicitly not v1.
  ///
  /// Gated on [showErrors] for the same reason the digit channel is: it is the
  /// player's "show me my mistakes" setting, and one channel going quiet while
  /// the other shouts would be incoherent.
  Map<Cage, bool> _cageConflicts() {
    final out = <Cage, bool>{};
    for (final cage in puzzle.cages) {
      var total = 0;
      var filled = 0;
      for (final (r, c) in cage.cells) {
        final v = board.valueAt(r, c);
        if (v != 0) {
          total += v;
          filled++;
        }
      }
      final complete = filled == cage.cells.length;
      out[cage] =
          showErrors && (total > cage.sum || (complete && total != cage.sum));
    }
    return out;
  }

  /// The three sub-layers of phase 2.5, in the order §3 and §7.1 specify.
  ///
  /// ⛔ base → selected → conflict, AND THE ORDER IS THE SPEC. A cage that is
  /// both selected and sum-conflicting reads RED: selection is orientation —
  /// where the player is, already carried by phase 1's fill — while conflict is
  /// information they need in order to act, so losing it under a selection
  /// highlight would hide the more important of the two.
  ///
  /// ⚠️ THE OVERLAYS ARE NOT DEDUPED, DELIBERATELY (§1.5). The base layer
  /// collapsed each shared side to ONE stroke owned by neither cage, so an
  /// overlay's whole job is to overdraw it. The visible consequence — the
  /// neighbour's shared side changes colour too — is correct: only one cage is
  /// ever selected, and leaving that side in base ink would put a dull gap in
  /// the outline of the cage the player is working in.
  List<CageLayer> cageLayers() {
    final cageConflict = _cageConflicts();
    final layers = <CageLayer>[CageLayer(null, colors.cageBorder, overlay: false)];

    final sel = selected;
    if (sel != null) {
      final cage = puzzle.cageOf(sel.$1, sel.$2);
      if (cage != null) {
        layers.add(CageLayer(cage, colors.cageBorderSelected, overlay: true));
      }
    }

    // Conflict LAST, so it wins.
    for (final cage in puzzle.cages) {
      if (cageConflict[cage] ?? false) {
        layers.add(CageLayer(cage, colors.cageBorderConflict, overlay: true));
      }
    }

    return layers;
  }

  /// Renders [layers] in order. The decisions were all made in [cageLayers];
  /// this only turns them into strokes.
  void _paintCageBorders(
    Canvas canvas,
    double cellSize,
    List<CageLayer> layers,
  ) {
    for (final layer in layers) {
      final cage = layer.cage;
      final runs = cage == null ? cageRuns : _overlayRuns(cage);
      _paintRuns(canvas, runs, layer.color, cellSize, overlay: layer.overlay);
    }
  }

  /// One cage's outline: the §1.4 pipeline MINUS the dedupe (§1.5).
  ///
  /// Validation is not repeated here — the base pass ran it on every cage of
  /// this puzzle before these runs were built, and a second run would throw on
  /// exactly the same data.
  List<PerimeterEdge> _overlayRuns(Cage cage) => mergeRuns(
    dropGridBoundary(perimeterOf(cage.cells.toSet()), config.size),
  );

  void _paintRuns(
    Canvas canvas,
    List<PerimeterEdge> runs,
    Color color,
    double cellSize, {
    required bool overlay,
  }) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = cellSize *
          _cageStrokeRatio *
          (overlay ? _cageOverlayStrokeMultiplier : 1.0)
      ..strokeCap = StrokeCap.butt
      ..style = PaintingStyle.stroke;

    final dash = cellSize * _cageDashRatio;
    final gap = cellSize * _cageGapRatio;
    for (final run in runs) {
      _drawDashedRun(canvas, run, paint, cellSize, dash, gap);
    }
  }

  /// Draws one axis-aligned run as a dash sequence.
  ///
  /// ⚠️ FLUTTER'S CANVAS HAS NO DASH SUPPORT, so the run is chopped by hand.
  /// This is also why §1.4 merges collinear edges FIRST: a dash sequence
  /// restarts at the beginning of every stroke, so N unit edges along one side
  /// would give N independent sequences and the dashes would visibly re-phase
  /// at every cell boundary.
  ///
  /// Runs are axis-aligned and canonical (`a` before `b`) by construction —
  /// [perimeterOf] emits only cell sides and [mergeRuns] joins them along one
  /// axis, so there is no diagonal case to handle.
  void _drawDashedRun(
    Canvas canvas,
    PerimeterEdge run,
    Paint paint,
    double cellSize,
    double dash,
    double gap,
  ) {
    final horizontal = run.isHorizontal;
    final fixed = horizontal ? run.a.$1 * cellSize : run.a.$2 * cellSize;
    final from = horizontal ? run.a.$2 * cellSize : run.a.$1 * cellSize;
    final to = horizontal ? run.b.$2 * cellSize : run.b.$1 * cellSize;

    var at = from;
    while (at < to) {
      final end = (at + dash < to) ? at + dash : to;
      canvas.drawLine(
        horizontal ? Offset(at, fixed) : Offset(fixed, at),
        horizontal ? Offset(end, fixed) : Offset(fixed, end),
        paint,
      );
      at = end + gap;
    }
  }

  /// The cage sums, one per cage, in the reserved top-left corner of
  /// [labelCell]'s cell (§2).
  ///
  /// ⭐ THE ANCHOR IS ALWAYS A PERIMETER CORNER (§1.6), so the label and the
  /// border stroke contend for the same corner BY CONSTRUCTION — which is what
  /// §2's uniform reservation exists to resolve.
  ///
  /// Sums are at most TWO GLYPHS at both geometries (9×9 max 35, 6×6 max 18,
  /// from `Cage.maxSumFor`), so the corner is sized for exactly two digits and
  /// never for an open-ended string.
  void _drawCageSums(Canvas canvas, double cellSize) {
    final inset = cellSize * kLabelInsetRatio;
    final fontSize = inset * 0.9;

    for (final cage in puzzle.cages) {
      final (r, c) = labelCell(cage);
      final tp = TextPainter(
        text: TextSpan(
          text: '${cage.sum}',
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            color: colors.cageSumText,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      // Centred in the inset × inset square. Two glyphs measure about
      // 1.1 × fontSize == 1.1 × 0.9 × inset == 0.99 × inset, so the label fits
      // the reserved corner by construction rather than by clipping.
      tp.paint(
        canvas,
        Offset(
          c * cellSize + (inset - tp.width) / 2,
          r * cellSize + (inset - tp.height) / 2,
        ),
      );
    }
  }

  // ── Phase 3 ────────────────────────────────────────────────────────────────

  /// CHANNEL A (§5.2): does the digit in ([row], [col]) redden?
  ///
  /// ⛔ THE RULE IS NOT IN THIS FILE, AND ITS ABSENCE IS THE CONTAINMENT
  /// GUARANTEE. `KillerPuzzle.digitRepeatsAt` holds the ONE definition of
  /// channel A — row ∪ column ∪ box ∪ cage through `unitPeersOf`, never the
  /// classic `Board.isValidPlacement` — so this painter and the game screen,
  /// whose shake fires off the same rule, cannot drift apart about what a
  /// conflict is (GAME_SCREEN_DESIGN.md §4.4, §10 item 1). The rule was LIFTED
  /// out of this file rather than reimplemented in the engine: the screen could
  /// not reach a private method on a painter it never holds.
  ///
  /// ⚠️ WHAT STAYED IS THE INK GATE, AND ONLY THAT. `showErrors` is the
  /// player's "show me my mistakes" setting and a given is never reddened —
  /// both are decisions about what is DRAWN, not about whether a digit repeats,
  /// which is why §4.4 keeps them at the call site. The engine method answers
  /// pure repetition and knows neither.
  ///
  /// ⭐ STILL THE SEAM THAT MAKES §6.6 TESTABLE WITHOUT PIXELS — the same
  /// reason [cageLayers] exists. [_drawValue] calls this rather than repeating
  /// the gate, so the test and the paint path cannot drift apart.
  ///
  /// ⚠️ CAGE-LEVEL CONFLICTS DO NOT APPEAR HERE, AND THAT IS THE POINT (§5.3).
  /// A cage whose total is provably wrong reddens its BORDER and no digit —
  /// there is no single guilty cell to blame, which is exactly why the fact is
  /// carried by the ink that belongs to the cage.
  bool digitConflictAt(int row, int col) =>
      showErrors &&
      !isGiven[row][col] &&
      puzzle.digitRepeatsAt(board, row, col);

  void _drawValue(Canvas canvas, int r, int c, int v, double cellSize) {
    final given = isGiven[r][c];
    final conflict = digitConflictAt(r, c);
    final isShaking =
        shakingCell != null && r == shakingCell!.$1 && c == shakingCell!.$2;
    final xShake = isShaking ? shakeAnimation.value : 0.0;

    // Re-based to the content rect (§2.3). The ratio is Splendid's; what
    // changed is what it is a ratio OF.
    final content = _contentRect(r, c, cellSize);
    final side = content.width;

    final tp = TextPainter(
      text: TextSpan(
        text: '$v',
        style: TextStyle(
          fontSize: side * 0.62,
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

    // xShake still rides on the x origin — the re-base moved the origin, it did
    // not remove the shake.
    tp.paint(
      canvas,
      Offset(
        content.left + (side - tp.width) / 2 + xShake,
        content.top + (side - tp.height) / 2,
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
    // box geometry so the layout adapts to both 6×6 and 9×9. Re-based to the
    // content rect (§2.3); the note INDEX arithmetic is unchanged, which is
    // what keeps 6×6's 3×2 note grid working without a special case.
    final content = _contentRect(r, c, cellSize);
    final side = content.width;
    final noteW = side / config.boxCols;
    final noteH = side / config.boxRows;
    final noteFontSize = side * 0.22;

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
          content.left + noteCol * noteW + (noteW - tp.width) / 2,
          content.top + noteRow * noteH + (noteH - tp.height) / 2,
        ),
      );
    }
  }

  // ── Geometry ───────────────────────────────────────────────────────────────

  /// The FULL cell rect — phase 1's three background fills read it.
  ///
  /// ⛔ IT IS NOT INSET, AND MUST NOT BECOME SO. §2's reservation shrinks
  /// CONTENT, not fills: re-basing this instead of adding [_contentRect]
  /// alongside it would shrink every selection and same-number highlight.
  Rect _cellRect(int row, int col, double cellSize) =>
      Rect.fromLTWH(col * cellSize, row * cellSize, cellSize, cellSize);

  /// The cell minus its reserved label corner — where digits and notes live.
  ///
  /// ⚠️ THE BAND IS TOP AND LEFT ONLY, so the side is `cs - inset` and NOT
  /// `cs - 2 × inset` (§2.2). The reserved region is the L-shaped band above
  /// and left of this rect, and the label sits in the inset × inset square at
  /// the cell's top-left.
  ///
  /// ⭐ THE INVARIANT IT BUYS: this rect NEVER intersects the label corner, in
  /// ANY cell — so digits and notes cannot collide with a sum without any code
  /// asking whether this particular cell carries a label. That uniformity is
  /// the whole point; about 74% of cells reserve space that stays empty, and
  /// that cost was accepted deliberately (§2.1).
  Rect _contentRect(int row, int col, double cellSize) {
    final inset = cellSize * kLabelInsetRatio;
    return Rect.fromLTWH(
      col * cellSize + inset,
      row * cellSize + inset,
      cellSize - inset,
      cellSize - inset,
    );
  }

  Paint _lineWeight(int idx, int n, int boxDim, Paint thin, Paint thick) {
    if (idx == 0 || idx == n || idx % boxDim == 0) return thick;
    return thin;
  }

  /// ⚠️ `board` IS ABSENT HERE ON PURPOSE, AS IN SPLENDID: it is mutated in
  /// place, so comparing it would compare one object with itself. [boardVersion]
  /// is the proxy the caller bumps on every edit — and it covers the cage layer
  /// too, since the border conflicts are recomputed from the board each paint
  /// rather than stored (§5.4).
  ///
  /// ⚠️ `puzzle` and [cageRuns] are absent for the same structural reason — both
  /// are immutable for the life of a game, and a new puzzle arrives with a
  /// rebuilt widget. Any FUTURE cage-derived state that is stored and mutated in
  /// place must bump [boardVersion]; a mutable structure that does not produces
  /// a silently stale board, not a crash.
  @override
  bool shouldRepaint(GridPainter old) =>
      old.selected != selected ||
      old.highlightedDigit != highlightedDigit ||
      old.showErrors != showErrors ||
      old.boardVersion != boardVersion ||
      old.shakingCell != shakingCell ||
      old.colors != colors;
}
