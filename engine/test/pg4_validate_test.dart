import 'dart:convert';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

import '../tool/pg3_pack.dart' show contentHash;
import '../tool/pg4_validate.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG4 TIER 1 — the whole-pool validator.
//
// ⭐ EVERY FIXTURE IS A PLANTED DEFECT IN A *RECORD*, NOT IN THE CODEC. Each
// one is a record a broken WRITER could plausibly have produced, so a passing
// test says "the validator catches what phase D could get wrong", not "the
// validator agrees with itself".
//
// ⛔ AND THE LOAD-BEARING TEST IS THE COLLECT ONE. Catch-case tests 1-3 would
// ALL pass under a first-abort implementation, because each plants a single
// defect. Only `two planted defects BOTH appear` distinguishes collecting from
// stopping — which is the semantic the whole tool is built around.
// ═══════════════════════════════════════════════════════════════════════════

final GridConfig nine = GridConfig(3, 3);
const Kpz1 kpz1 = Kpz1();
const TierTable tierTable = TierTable();

/// A real puzzle: one cage per row, sums taken from a VALID solved grid.
///
/// ⛔ THE GRID MUST SATISFY BOXES, NOT JUST ROWS AND COLUMNS. A plain cyclic
/// Latin square — `((r + c) % size) + 1` — has valid rows and columns but
/// REPEATING BOXES (box 0 would hold 1,2,3 / 2,3,4 / 3,4,5), and check 2 calls
/// `Board.isSolved`, which walks the classic row/column/BOX peer set. Using one
/// here made the "clean control" assert that an INVALID solution passes — the
/// validator was right and the fixture was wrong.
///
/// The box-shifted form below is derived from `boxRows`/`boxCols` rather than
/// hardcoded, so it is correct at 6x6 as well as 9x9 (invariant #4). Every row
/// remains a permutation of `1..size`, so each per-row cage still sums to
/// `regionSum` and no cage-sum fixture shifts.
KillerPuzzle _puzzle(GridConfig config, {int givens = 0}) {
  final size = config.size;
  final values = <int>[
    for (int r = 0; r < size; r++)
      for (int c = 0; c < size; c++)
        ((config.boxCols * (r % config.boxRows) +
                    (r ~/ config.boxRows) +
                    c) %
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
      config: config, cages: cages, board: board, solution: solution);
}

/// A well-formed record for [puzzle] at [index], with every field consistent.
Map<String, dynamic> _record(
  String packId,
  KillerPuzzle puzzle,
  int index, {
  required int rung,
}) {
  final canonical = kpz1.encode(puzzle);
  return <String, dynamic>{
    'id': formatPuzzleId(packId, index),
    'i': index,
    'p': base64.encode(canonical),
    's': base64.encode(
      kpz1.packCells(puzzle.solution!, puzzle.config, allowEmpty: false),
    ),
    'h': contentHash(canonical),
    'r': rung,
  };
}

/// A pack around [records], with metadata consistent with them by default.
Map<String, dynamic> _pack(
  String packId,
  List<Map<String, dynamic>> records, {
  String tier = 'hard',
  int givens = 0,
  GridConfig? config,
}) {
  final geometry = config ?? nine;
  return <String, dynamic>{
    'formatVersion': 1,
    'packId': packId,
    'boxRows': geometry.boxRows,
    'boxCols': geometry.boxCols,
    'tier': tier,
    'genSeed': 1000000000000,
    'givens': givens,
    'drawProfile': 'easy',
    'canonicalLayoutVersion': 1,
    'hashAlgorithm': 'sha256-128',
    'generatorVersion': 1,
    'count': records.length,
    'puzzles': records,
  };
}

/// Runs the validator over one pack and returns (coverage, failures).
(Coverage, List<Failure>) _validate(Map<String, dynamic> pack) {
  final coverage = Coverage();
  final failures = <Failure>[];
  validatePack(packJson: pack, coverage: coverage, failures: failures);
  return (coverage, failures);
}

List<Failure> _failuresFor(List<Failure> failures, String check) =>
    failures.where((f) => f.check == check).toList();

/// The rung the tier table maps to `hard` at 9x9, so fixtures agree by default.
int get _hardRung => tierTable.rungsFor(Difficulty.hard, nine).first;

void main() {
  group('the CONTROL — a clean pack passes all four checks', () {
    test('V0: zero failures, and every check reports non-zero coverage', () {
      final puzzle = _puzzle(nine);
      final pack = _pack('9x9-hard-s1000000000000', [
        _record('9x9-hard-s1000000000000', puzzle, 0, rung: _hardRung),
        _record('9x9-hard-s1000000000000', puzzle, 1, rung: _hardRung),
      ]);

      final (coverage, failures) = _validate(pack);

      expect(failures, isEmpty, reason: failures.join('\n'));
      expect(coverage.recordsRead, 2);
      // ⛔ A check that ran on zero records is a FAILURE TO TEST, so the
      // control asserts coverage as well as emptiness.
      for (final check in kAllChecks) {
        expect(coverage.ran[check], 2, reason: '$check ran on the wrong count');
      }
    });

    test('V0b: a 9x9-easy pack with 12 givens passes, and the givens clause '
        'actually RUNS', () {
      final puzzle = _puzzle(nine, givens: 12);
      final easyRung = tierTable.rungsFor(Difficulty.easy, nine).first;
      final pack = _pack(
        '9x9-easy-s2000000000000',
        [_record('9x9-easy-s2000000000000', puzzle, 0, rung: easyRung)],
        tier: 'easy',
        givens: 12,
      );

      final (coverage, failures) = _validate(pack);

      expect(failures, isEmpty, reason: failures.join('\n'));
      // Without this the given-mask comparison could be silently vacuous.
      expect(coverage.givensClauseRan, 1);
    });
  });

  group('planted defect 1 — BAD SOLUTION (check 2)', () {
    test('V1: a solution whose cage TOTAL is wrong is caught', () {
      final puzzle = _puzzle(nine);
      final record =
          _record('9x9-hard-s1000000000000', puzzle, 0, rung: _hardRung);

      // Swap two digits ACROSS cages (rows), so row 0's total changes. The
      // blob stays a legal packed solution; only its arithmetic is wrong.
      final cells = puzzle.solution!.toCellList();
      final tmp = cells[0];
      cells[0] = cells[9];
      cells[9] = tmp;
      record['s'] = base64.encode(
        kpz1.packCells(Board.fromList(nine, cells), nine, allowEmpty: false),
      );

      final (_, failures) = _validate(_pack('9x9-hard-s1000000000000', [record]));

      final caught = _failuresFor(failures, kCheck2);
      expect(caught, isNotEmpty);
      expect(caught.map((f) => f.detail).join(' '), contains('sums to'));
    });

    test('V1b: a REPEATED DIGIT inside a cage is caught even when the total is '
        'RIGHT', () {
      // ⭐ THE CASE A SUM-ONLY CHECK WOULD PASS. Cage sums are preserved
      // exactly; only the no-repeat constraint is violated.
      final puzzle = _puzzle(nine);
      final record =
          _record('9x9-hard-s1000000000000', puzzle, 0, rung: _hardRung);

      final cells = puzzle.solution!.toCellList();
      // Row 0 holds 1..9. Make it 1,1,3,...,9 with a compensating 2 elsewhere
      // in the same row so the TOTAL is unchanged: set cell1 := 1, cell2 := 4
      // (was 3) -- total delta 0, and now two 1s and no 2 in the cage.
      cells[1] = 1; // was 2
      cells[2] = 4; // was 3  → total unchanged (2+3 == 1+4)
      record['s'] = base64.encode(
        kpz1.packCells(Board.fromList(nine, cells), nine, allowEmpty: false),
      );

      final (_, failures) = _validate(_pack('9x9-hard-s1000000000000', [record]));

      final details = _failuresFor(failures, kCheck2).map((f) => f.detail);
      expect(details.join(' '), contains('repeats a digit'));
    });
  });

  group('planted defect 2 — MISMATCHED TIER (check 5)', () {
    test('V2: an `r` that re-derives a different tier than the pack is caught',
        () {
      final puzzle = _puzzle(nine);
      final easyRung = tierTable.rungsFor(Difficulty.easy, nine).first;
      // A hard pack carrying an EASY rung: tierFor(r) disagrees with the pack.
      final record =
          _record('9x9-hard-s1000000000000', puzzle, 0, rung: easyRung);

      final (_, failures) = _validate(_pack('9x9-hard-s1000000000000', [record]));

      final caught = _failuresFor(failures, kCheck5);
      expect(caught, isNotEmpty);
      expect(caught.map((f) => f.detail).join(' '), contains('re-derives tier'));
    });

    test('V2b: an id that disagrees with (packId, i) is caught', () {
      final puzzle = _puzzle(nine);
      final record =
          _record('9x9-hard-s1000000000000', puzzle, 0, rung: _hardRung);
      // ⛔ The position-in-pack corruption, arriving through the parser.
      record['i'] = 7;

      final (_, failures) = _validate(_pack('9x9-hard-s1000000000000', [record]));

      expect(_failuresFor(failures, kCheck5).map((f) => f.detail).join(' '),
          contains('formats to'));
    });

    test('V2c: a given-nibble count disagreeing with pack.givens is caught', () {
      // The record has no givens; the pack claims 12.
      final puzzle = _puzzle(nine);
      final record =
          _record('9x9-hard-s1000000000000', puzzle, 0, rung: _hardRung);

      final (_, failures) = _validate(
          _pack('9x9-hard-s1000000000000', [record], givens: 12));

      expect(_failuresFor(failures, kCheck5).map((f) => f.detail).join(' '),
          contains('encodes 0 givens'));
    });
  });

  group('planted defect 3 — BROKEN PARTITION (check 1)', () {
    test('V3: cages that do not tile the grid are caught', () {
      final full = _puzzle(nine);
      // Drop the last cage: the remaining cages leave row 8 uncovered, so the
      // partition is incomplete and its sums no longer total size * regionSum.
      final broken = KillerPuzzle(
        config: nine,
        cages: full.cages.sublist(0, full.cages.length - 1),
        board: Board.empty(nine),
        solution: full.solution,
      );
      final record =
          _record('9x9-hard-s1000000000000', broken, 0, rung: _hardRung);

      final (_, failures) = _validate(_pack('9x9-hard-s1000000000000', [record]));

      final caught = _failuresFor(failures, kCheck1);
      expect(caught, isNotEmpty);
      expect(caught.map((f) => f.detail).join(' '), contains('do not tile'));
    });

    test('V3b: an undecodable `p` is caught, and 2/5 are marked NOT RUN', () {
      final record =
          _record('9x9-hard-s1000000000000', _puzzle(nine), 0, rung: _hardRung);
      record['p'] = base64.encode(<int>[1, 2, 3]); // not a KPZ1 blob

      final (coverage, failures) = _validate(
          _pack('9x9-hard-s1000000000000', [record]));

      expect(_failuresFor(failures, kCheck1), isNotEmpty);
      // ⛔ NOT RUN, never "passed". The coverage counters are what make the
      // report able to say so.
      expect(coverage.ran[kCheck2], 0);
      expect(coverage.ran[kCheck5], 0);
    });
  });

  group('planted defect 4 — h SELF-CONSISTENCY (reported as h, never check 4)',
      () {
    test('V4: a stored hash that does not match the bytes is caught', () {
      final record =
          _record('9x9-hard-s1000000000000', _puzzle(nine), 0, rung: _hardRung);
      record['h'] = 'AAAAAAAAAAAAAAAAAAAAAA';

      final (_, failures) = _validate(_pack('9x9-hard-s1000000000000', [record]));

      expect(_failuresFor(failures, kCheckH), isNotEmpty);
      // ⛔ Attributed to h, NOT to check 4. Collapsing them would let check 4
      // read as discharged when nothing was ever regenerated.
      expect(kCheckH, contains('NOT check 4'));
    });
  });

  group('⛔ COLLECT, NEVER FIRST-ABORT', () {
    test('V5 — THE LOAD-BEARING TEST: two planted defects BOTH appear', () {
      // A first-abort validator passes every single-defect test above and
      // fails only this one.
      final puzzle = _puzzle(nine);
      final packId = '9x9-hard-s1000000000000';

      final badTier = _record(packId, puzzle, 0,
          rung: tierTable.rungsFor(Difficulty.easy, nine).first);

      final badHash = _record(packId, puzzle, 1, rung: _hardRung);
      badHash['h'] = 'AAAAAAAAAAAAAAAAAAAAAA';

      final (coverage, failures) = _validate(_pack(packId, [badTier, badHash]));

      expect(_failuresFor(failures, kCheck5), isNotEmpty,
          reason: 'the FIRST record\'s tier defect');
      expect(_failuresFor(failures, kCheckH), isNotEmpty,
          reason: 'the SECOND record\'s hash defect — invisible to a '
              'first-abort validator');
      // Both records were still fully walked.
      expect(coverage.recordsRead, 2);
    });

    test('V5b: three defects across three records all appear, and the good '
        'record is not blamed', () {
      final puzzle = _puzzle(nine);
      final packId = '9x9-hard-s1000000000000';

      final badTier = _record(packId, puzzle, 0,
          rung: tierTable.rungsFor(Difficulty.easy, nine).first);
      final clean = _record(packId, puzzle, 1, rung: _hardRung);
      final badId = _record(packId, puzzle, 2, rung: _hardRung)..['i'] = 99;
      final badHash = _record(packId, puzzle, 3, rung: _hardRung)
        ..['h'] = 'AAAAAAAAAAAAAAAAAAAAAA';

      final (_, failures) =
          _validate(_pack(packId, [badTier, clean, badId, badHash]));

      final blamed = failures.map((f) => f.recordId).toSet();
      expect(blamed, contains(badTier['id']));
      expect(blamed, contains(badId['id']));
      expect(blamed, contains(badHash['id']));
      expect(blamed, isNot(contains(clean['id'])),
          reason: 'the clean record must not be blamed for its neighbours');
    });

    test('V5c: a pack whose declared count disagrees is caught, and its '
        'records are STILL validated', () {
      final puzzle = _puzzle(nine);
      final packId = '9x9-hard-s1000000000000';
      final pack = _pack(packId, [
        _record(packId, puzzle, 0,
            rung: tierTable.rungsFor(Difficulty.easy, nine).first),
      ])
        ..['count'] = 99;

      final (coverage, failures) = _validate(pack);

      final details = failures.map((f) => f.detail).join(' ');
      expect(details, contains('count=99'));
      // A bad pack header must not suppress record-level findings.
      expect(details, contains('re-derives tier'));
      expect(coverage.recordsRead, 1);
    });
  });

  group('the manifest version summary (check 5, manifest clause only)', () {
    test('V6: min/max that disagree with the listed packs are caught', () {
      final failures = validateManifestVersions(
        manifest: <String, dynamic>{
          'minPackFormatVersion': 1,
          'maxPackFormatVersion': 1,
        },
        listedPackFormatVersions: <int>[1, 2],
      );
      expect(failures, isNotEmpty);
      expect(failures.map((f) => f.detail).join(' '),
          contains('maxPackFormatVersion'));
    });

    test('V6b: a consistent summary passes', () {
      expect(
        validateManifestVersions(
          manifest: <String, dynamic>{
            'minPackFormatVersion': 1,
            'maxPackFormatVersion': 1,
          },
          listedPackFormatVersions: <int>[1, 1, 1],
        ),
        isEmpty,
      );
    });
  });
}
