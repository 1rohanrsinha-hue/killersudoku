import 'package:killer_app/persistence/saved_game.dart';
import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE SAVED-GAME FIXTURE — built to the shape docs/cage_roundtrip_prediction.md
// REQUIRES, not to whatever was convenient.
//
// ⛔ THE EXISTING APP-SIDE FIXTURE DOES NOT MEET R2 AND WAS NOT REUSED.
// `game_screen_test.dart`'s `puzzleFor` carries two 2-cell cages inside one box
// — neither box-spanning nor size >= 3 — so it would score R2 green while
// exercising neither property the bar names. `engine/test/pack_fixture.dart`'s
// `boxValidPuzzle` is in the ENGINE package and is unreachable from `app/test`.
//
// ⚠️ PARTIAL COVER, AND THIS IS A STATED DEVIATION FROM THE APPROVED DESIGN,
// WHICH SAID "complete-cover partition". `KillerPuzzle`'s own doc makes partial
// cover legal, and nothing in a ROUND-TRIP turns on coverage: R1/R2/R3 measure
// serialization fidelity, not solvability. A complete 81-cell partition would
// add bulk whose sums no reader could check by hand, and would still exercise
// the same code path. **`isSolvedBy` asserts `coversAllCells`, so a later
// win-condition test must NOT inherit this fixture.**
// ═══════════════════════════════════════════════════════════════════════════

/// The solved grid every cage sum below is derived FROM, so no sum is invented.
///
/// Box-shifted rather than a plain cyclic Latin square: `((r + c) % size) + 1`
/// has valid rows and columns but REPEATING BOXES. Derived from `boxRows` /
/// `boxCols` so it is correct at either geometry (invariant #4).
int solutionValueAt(GridConfig config, int r, int c) =>
    ((config.boxCols * (r % config.boxRows) +
                (r ~/ config.boxRows) +
                c) %
            config.size) +
        1;

Board solvedBoard(GridConfig config) => Board.fromList(config, [
      for (int r = 0; r < config.size; r++)
        for (int c = 0; c < config.size; c++) solutionValueAt(config, r, c),
    ]);

int _sumOf(GridConfig config, List<(int, int)> cells) =>
    cells.fold(0, (a, cell) => a + solutionValueAt(config, cell.$1, cell.$2));

/// The four cages, each present for a reason the prediction names.
///
/// ⭐ `kVerticalBoxSpanner` crosses the box-ROW boundary (rows 0-2 | 3-5) and
/// `kHorizontalBoxSpanner` crosses the box-COLUMN boundary (cols 0-2 | 3-5) —
/// R2 asks for a box-spanning cage and this fixture carries one on each axis.
/// `kElbow` is size 4 and genuinely L-shaped, so it is not a rectangle whose
/// perimeter would be trivial. `kPair` is the 2-cell control.
const List<(int, int)> kVerticalBoxSpanner = [(2, 0), (3, 0), (4, 0)];
const List<(int, int)> kElbow = [(0, 0), (0, 1), (1, 1), (1, 2)];
const List<(int, int)> kHorizontalBoxSpanner = [(5, 2), (5, 3), (5, 4)];
const List<(int, int)> kPair = [(8, 7), (8, 8)];

List<Cage> fixtureCages(GridConfig config) => [
      for (final cells in [
        kVerticalBoxSpanner,
        kElbow,
        kHorizontalBoxSpanner,
        kPair,
      ])
        Cage(config, cells, _sumOf(config, cells)),
    ];

/// The pristine served puzzle: cages, two givens, and a real solution.
KillerPuzzle fixturePuzzle(GridConfig config) {
  final givens = Board.empty(config)
    ..setValue(0, 0, solutionValueAt(config, 0, 0))
    ..setValue(8, 8, solutionValueAt(config, 8, 8));
  return KillerPuzzle(
    config: config,
    cages: fixtureCages(config),
    board: givens,
    solution: solvedBoard(config),
  );
}

/// An empty note grid.
List<List<Set<int>>> emptyNotes(GridConfig config) => [
      for (int r = 0; r < config.size; r++)
        [for (int c = 0; c < config.size; c++) <int>{}],
    ];

/// The play board: the givens, plus digits the player entered.
///
/// ⚠️ ONE OF THEM IS DELIBERATELY WRONG. (1,1) is set to a value that disagrees
/// with the solution, so the fixture represents a real mid-game position with a
/// mistake on the board rather than a tidy correct one.
///
/// ⭐ IT CAN NEVER ACCIDENTALLY BE CORRECT, and any mistake-dependent assertion
/// rests on this one line: `1 + (s % size)` differs from `s` for every `s` in
/// `1..size` — when `s < size` it is `s + 1`, and when `s == size` it is `1`,
/// which is not `size` because `size >= 6`. So the fixture's wrongness is a
/// property of the arithmetic, not of the particular geometry it is built at.
Board fixturePlayBoard(GridConfig config) => Board.empty(config)
  ..setValue(0, 0, solutionValueAt(config, 0, 0))
  ..setValue(8, 8, solutionValueAt(config, 8, 8))
  ..setValue(0, 1, solutionValueAt(config, 0, 1))
  ..setValue(1, 1, 1 + (solutionValueAt(config, 1, 1) % config.size))
  ..setValue(5, 2, solutionValueAt(config, 5, 2));

/// The notes: a MULTI-DIGIT cell on an EMPTY cell, plus a single-digit cell.
///
/// ⛔ THE MULTI-DIGIT CELL IS REQUIRED BY R1. A uniformly empty note grid would
/// round-trip cleanly through a serializer that dropped notes entirely, and a
/// single-digit-everywhere grid would not catch a set collapsing to its first
/// element. (4,4) and (7,7) both hold no VALUE, which is the third property R1
/// names: a note on a cell that is itself empty.
List<List<Set<int>>> fixtureNotes(GridConfig config) {
  final notes = emptyNotes(config);
  notes[4][4] = <int>{3, 5, 7};
  notes[7][7] = <int>{9};
  return notes;
}

/// Two undo entries with DIFFERENT contents, and two redo entries likewise.
///
/// ⛔ DEPTH >= 2 WITH DIFFERING LEVELS IS THE BAR, NOT A NICETY. A single-entry
/// stack cannot distinguish "the stack round-tripped" from "the stack was
/// rebuilt with one arbitrary entry", and identical entries cannot distinguish
/// per-level fidelity from a level being duplicated across the stack.
List<SavedSnapshot> fixtureUndo(GridConfig config) => [
      SavedSnapshot(board: Board.empty(config), notes: emptyNotes(config)),
      SavedSnapshot(
        board: Board.empty(config)
          ..setValue(0, 0, solutionValueAt(config, 0, 0)),
        notes: (emptyNotes(config)..[2][2] = <int>{1, 4}),
      ),
    ];

List<SavedSnapshot> fixtureRedo(GridConfig config) => [
      SavedSnapshot(
        board: Board.empty(config)..setValue(3, 3, 6),
        notes: (emptyNotes(config)..[6][1] = <int>{2, 8, 9}),
      ),
      SavedSnapshot(
        board: Board.empty(config)
          ..setValue(3, 3, 6)
          ..setValue(4, 0, 5),
        notes: emptyNotes(config),
      ),
    ];

/// The whole envelope, with every scalar set to a NON-DEFAULT value.
///
/// ⛔ `paused` IS TRUE, WHICH R1 REQUIRES EXPLICITLY. `false` is the field's
/// default on the game screen, so a `false` fixture would round-trip
/// indistinguishably through a field that was never written at all. The three
/// counters are non-zero for the same reason.
SavedGame fixtureSavedGame(GridConfig config) => SavedGame(
      puzzle: fixturePuzzle(config),
      difficulty: Difficulty.medium,
      board: fixturePlayBoard(config),
      notes: fixtureNotes(config),
      undo: fixtureUndo(config),
      redo: fixtureRedo(config),
      paused: true,
      mistakeCount: 2,
      hintsRemaining: 1,
      // ⛔ EACH DIFFERS FROM THE v1 DECODE FALLBACK, WHICH IS A STRICTER RULE
      // THAN THE "non-default" ONE ABOVE AND SUPERSEDES IT FOR THESE TWO. The
      // fallback is (isReplay: false, gameStarted: true), so a fixture matching
      // it would round-trip identically whether the v2 decode read the stored
      // key or wrongly took the older path. Inverting both makes that mistake
      // visible.
      isReplay: true,
      gameStarted: false,
      // ⛔ NON-ZERO, AND DISTINCT FROM EVERY OTHER COUNTER HERE. Zero is both the
      // field's own default AND the v1/v2 decode fallback, so a zero fixture
      // would round-trip identically whether the v3 decode read the stored key
      // or silently took the older path — the same trap the `isReplay` /
      // `gameStarted` note above records. 3 also differs from `mistakeCount` (2)
      // and `hintsRemaining` (1), so a decode that crossed two int fields is
      // visible rather than coincidentally green.
      hintsGranted: 3,
      elapsedMs: 754321,
    );
