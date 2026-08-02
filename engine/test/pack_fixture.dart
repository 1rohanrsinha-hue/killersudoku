import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SHARED TEST FIXTURES — and this file ESTABLISHES a convention that did not
// exist before it.
//
// Every other file in engine/test/ is a `*_test.dart` suite; this is the first
// non-suite helper. It is named WITHOUT the `_test` suffix deliberately, so the
// runner does not treat it as a suite of its own, and it is imported by
// relative path (`import 'pack_fixture.dart';`) the way the tool imports
// already are.
//
// ⛔ WHY A SHARED FILE AT ALL, RATHER THAN ANOTHER LOCAL COPY. Seven private
// `_puzzle` helpers exist across the suite, and TWO OF THEM ALREADY DRIFTED:
// one was written as a plain cyclic Latin square, which left
// pg4_validate_test's "clean control" asserting that an INVALID solution
// PASSED. The validator was right and the fixture was wrong. That is a defect
// that has already fired once, so the copy count is not a style question.
//
// ⚠️ THIS FILE IS DELIBERATELY NARROW — it holds the ONE builder whose copies
// were byte-identical. It is NOT a dumping ground for every fixture in the
// suite, and in particular THREE FAMILIES OF `_puzzle` EXIST AND ONLY ONE
// BELONGS HERE:
//
//   A. this one — box-shifted Latin square, one cage per row, a complete
//      partition, a VALID solved grid.
//   B. pg3_pack_test / pg3_manifest_test — a cyclic solution with a PARTIAL
//      two-cage list, parameterised by `shift` / `variant` so that every
//      fixture puzzle is DISTINCT. Distinctness is the property those tests
//      need (ids, hashes, duplicate-content reporting); validity is not.
//   C. kpz1_test / killer_techniques_test / multi_region_test — the caller
//      supplies the cages; the builder is a constructor wrapper.
//
// ⛔ DO NOT MIGRATE B OR C ONTO THIS BUILDER. kpz1_test states outright that
// its board is NOT a valid solved grid "and deliberately so", because its tests
// are about the codec IGNORING the solution's content. Moving them here would
// change what those tests assert, which is not a refactor.
// ═══════════════════════════════════════════════════════════════════════════

/// A real puzzle: one cage per row, sums taken from a VALID solved grid.
///
/// ⛔ THE GRID MUST SATISFY BOXES, NOT JUST ROWS AND COLUMNS. A plain cyclic
/// Latin square — `((r + c) % size) + 1` — has valid rows and columns but
/// REPEATING BOXES (box 0 would hold 1,2,3 / 2,3,4 / 3,4,5). PG4's check 2
/// calls `Board.isSolved`, which walks the classic row/column/BOX peer set, so
/// the cyclic form made the "clean control" assert that an INVALID solution
/// passes. **Do not "simplify" the box-shifted form below back to it.** The
/// name of this function states the guarantee rather than the construction, so
/// that a call site reads as a claim about validity.
///
/// The box-shifted form is derived from `boxRows`/`boxCols` rather than
/// hardcoded, so it is correct at 6x6 as well as 9x9 (invariant #4). Every row
/// remains a permutation of `1..size`, so each per-row cage still sums to
/// `regionSum` and no cage-sum fixture shifts.
///
/// [givens] reveals the first N cells in row-major order.
KillerPuzzle boxValidPuzzle(GridConfig config, {int givens = 0}) {
  final size = config.size;
  final values = <int>[
    for (int r = 0; r < size; r++)
      for (int c = 0; c < size; c++)
        ((config.boxCols * (r % config.boxRows) + (r ~/ config.boxRows) + c) %
                size) +
            1,
  ];
  final solution = Board.fromList(config, values);

  final cages = <Cage>[
    for (int r = 0; r < size; r++)
      Cage(
        config,
        [for (int c = 0; c < size; c++) (r, c)],
        [for (int c = 0; c < size; c++) values[r * size + c]]
            .fold(0, (a, b) => a + b),
      ),
  ];

  final board = Board.empty(config);
  for (int i = 0; i < givens; i++) {
    board.setValue(i ~/ size, i % size, values[i]);
  }

  return KillerPuzzle(
    config: config,
    cages: cages,
    board: board,
    solution: solution,
  );
}
