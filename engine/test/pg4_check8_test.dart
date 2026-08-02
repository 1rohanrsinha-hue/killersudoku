import 'dart:convert';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

import '../tool/pg4_check8.dart';
import 'pack_fixture.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG4 CHECK 8 — the comparator's pure layer.
//
// ⭐ MOST OF THESE TESTS EXERCISE THE COMPARATOR, NOT THE GRADER, AND THAT IS
// CORRECT. Check 8's whole job is the JOIN and the VERDICT: phase C
// (`hard_yield_grade.dart`) does the grading and is unchanged and separately
// covered. Hand-written grade rows let the join, the refusals, the aborts and
// the population accounting be driven directly, including states a real run
// would take hours to produce. One end-to-end case uses a real graded puzzle.
//
// ⛔ WHAT A GREEN SUITE HERE DOES NOT PROVE. It does not run phase C, does not
// read the real pool off disk, and does not establish order-invariance — the
// zero bar rests on the order probe's 188/188, which THIS TOOL STRUCTURALLY
// CANNOT RE-MEASURE (canonical order is the only order shipped bytes carry).
// ═══════════════════════════════════════════════════════════════════════════

final GridConfig nine = GridConfig(3, 3);
const Kpz1 kpz1 = Kpz1();

/// A pack JSON object carrying `(id, r)` for each entry.
Map<String, dynamic> pack({
  required String packId,
  required String tier,
  required List<(String, int)> records,
  GridConfig? config,
}) {
  final geometry = config ?? nine;
  final puzzle = boxValidPuzzle(geometry);
  return <String, dynamic>{
    'formatVersion': 1,
    'packId': packId,
    'boxRows': geometry.boxRows,
    'boxCols': geometry.boxCols,
    'tier': tier,
    'genSeed': 1000000000000,
    'givens': 0,
    'drawProfile': 'easy',
    'canonicalLayoutVersion': 1,
    'hashAlgorithm': 'sha256-128',
    'generatorVersion': 1,
    'count': records.length,
    'puzzles': [
      for (final (id, r) in records)
        <String, dynamic>{
          'id': id,
          'i': 0,
          'p': base64.encode(kpz1.encode(puzzle)),
          's': base64.encode(
            kpz1.packCells(puzzle.solution!, geometry, allowEmpty: false),
          ),
          'h': 'AAAAAAAAAAAAAAAAAAAAAA',
          'r': r,
        },
    ],
  };
}

/// A phase-C stream: envelope, grade rows, trailer.
List<String> gradeStream(
  List<Map<String, dynamic>> rows, {
  bool complete = true,
  bool trailer = true,
  bool envelope = true,
}) =>
    <String>[
      if (envelope) jsonEncode({'kind': 'envelope', 'run': 'phase C'}),
      for (final row in rows) jsonEncode(row),
      if (trailer) jsonEncode({'kind': 'trailer', 'complete': complete}),
    ];

Map<String, dynamic> graded(String id, int rung, {String outcome = 'solved'}) =>
    <String, dynamic>{
      'kind': 'grade',
      'id': id,
      'graded': true,
      'outcome': outcome,
      'hardestRung': rung,
    };

Map<String, dynamic> notGradedRow(String id) => <String, dynamic>{
      'kind': 'grade',
      'id': id,
      'graded': false,
      'outcome': null,
      'hardestRung': null,
    };

void main() {
  group('agreement — the green path', () {
    test('every re-derived rung equals its stored r → 0 disagreements', () {
      final stored = collectStoredRungs([
        pack(packId: '9x9-easy-s1', tier: 'easy', records: [('a', 2), ('b', 2)]),
        pack(packId: '9x9-hard-s1', tier: 'hard', records: [('c', 5)]),
      ]);
      final grades = parseGradeStream(gradeStream([
        graded('a', 2),
        graded('b', 2),
        graded('c', 5),
      ]));

      final result = compareRungs(grades, stored);

      expect(result.disagreements, isEmpty);
      expect(result.passed, isTrue);
      expect(result.compared, 3);
      expect(result.notGraded, 0);
    });

    test('per-bucket agreement counts are reported — DIAGNOSTIC, not a bar', () {
      final stored = collectStoredRungs([
        pack(packId: '9x9-easy-s1', tier: 'easy', records: [('a', 2), ('b', 2)]),
        pack(packId: '9x9-hard-s1', tier: 'hard', records: [('c', 5)]),
      ]);
      final grades = parseGradeStream(gradeStream([
        graded('a', 2),
        graded('b', 2),
        graded('c', 5),
      ]));

      final result = compareRungs(grades, stored);

      expect(result.agreementsByBucket, {'9x9-easy': 2, '9x9-hard': 1});
      // ⛔ The label is the safeguard against a ninth bar, so it is asserted.
      final report = formatReport(result).join('\n');
      expect(report, contains('DIAGNOSTICS'));
      expect(report, contains('NOT BARS'));
    });
  });

  group('disagreement — the red path', () {
    test('a differing rung is a disagreement and the id is NAMED', () {
      final stored = collectStoredRungs([
        pack(packId: '9x9-easy-s1', tier: 'easy', records: [('a', 2), ('b', 2)]),
      ]);
      final grades = parseGradeStream(gradeStream([
        graded('a', 2),
        graded('b', 4), // stored 2
      ]));

      final result = compareRungs(grades, stored);

      expect(result.passed, isFalse);
      expect(result.disagreements, hasLength(1));
      expect(result.disagreements.single.id, 'b');
      expect(result.disagreements.single.stored, 2);
      expect(result.disagreements.single.reDerived, 4);
      expect(formatReport(result).join('\n'), contains('b'));
    });

    test('⛔ a GRADED row that produced NO RUNG is a disagreement, not a skip',
        () {
      // Phase C sets hardestRung ONLY when outcome == 'solved'. A shipped
      // record carries a stored r, so it graded to a rung at build time; a
      // re-grade that stalls is the alarm this check exists for.
      final stored = collectStoredRungs([
        pack(packId: '9x9-hard-s1', tier: 'hard', records: [('c', 5)]),
      ]);
      final grades = parseGradeStream(gradeStream([
        <String, dynamic>{
          'kind': 'grade',
          'id': 'c',
          'graded': true,
          'outcome': 'stalled',
          'hardestRung': null,
        },
      ]));

      final result = compareRungs(grades, stored);

      expect(result.passed, isFalse);
      expect(result.disagreements.single.reDerived, isNull);
      expect(result.compared, 1, reason: 'it IS in the population');
      expect(result.disagreements.single.toString(), contains('NO RUNG'));
    });

    test('the report REFUSES rather than diagnoses', () {
      final stored = collectStoredRungs([
        pack(packId: '9x9-easy-s1', tier: 'easy', records: [('a', 2)]),
      ]);
      final grades = parseGradeStream(gradeStream([graded('a', 4)]));

      final report = formatReport(compareRungs(grades, stored)).join('\n');

      expect(report, contains('RED RUN, NOT A RABBIT HOLE'));
      expect(report, contains('PG4 REFUSES'));
      expect(report, contains('IT DOES NOT DIAGNOSE'));
    });
  });

  group('population accounting', () {
    test('graded:false rows are EXCLUDED from the comparison and counted', () {
      final stored = collectStoredRungs([
        pack(
          packId: '9x9-easy-s1',
          tier: 'easy',
          records: [('a', 2), ('b', 2), ('c', 2)],
        ),
      ]);
      final grades = parseGradeStream(gradeStream([
        graded('a', 2),
        notGradedRow('b'),
        notGradedRow('c'),
      ]));

      final result = compareRungs(grades, stored);

      expect(result.compared, 1);
      expect(result.notGraded, 2);
      expect(result.notGradedByBucket, {'9x9-easy': 2});
      expect(result.passed, isTrue, reason: 'exclusions are not failures');
    });

    test('a reduced population is REPORTED with its N and its reason', () {
      final stored = collectStoredRungs([
        pack(packId: '9x9-easy-s1', tier: 'easy', records: [('a', 2), ('b', 2)]),
      ]);
      final grades = parseGradeStream(gradeStream([
        graded('a', 2),
        notGradedRow('b'),
      ]));

      final result = compareRungs(grades, stored);
      final report = formatReport(result).join('\n');

      expect(result.reducedPopulation, isTrue);
      expect(report, contains('REDUCED POPULATION'));
      expect(report, contains('scored on 1, not 600'));
      // ⛔ It must say WHY, and it must name check 3.
      expect(report, contains('CHECK 3 HAS ALREADY FAILED'));
      expect(report, contains('never'));
    });
  });

  group('⛔ ABORT is not disagreement — chain corruption', () {
    test('an id in the grades that NO pack contains aborts', () {
      final stored = collectStoredRungs([
        pack(packId: '9x9-easy-s1', tier: 'easy', records: [('a', 2)]),
      ]);
      final grades = parseGradeStream(gradeStream([
        graded('a', 2),
        graded('ghost', 2),
      ]));

      expect(
        () => compareRungs(grades, stored),
        throwsA(isA<Check8Abort>().having(
          (e) => e.message,
          'message',
          allOf(contains('ghost'), contains('chain corruption')),
        )),
      );
    });

    test('a truncated stream (no trailer) is refused', () {
      expect(
        () => parseGradeStream(gradeStream([graded('a', 2)], trailer: false)),
        throwsA(isA<Check8Abort>()
            .having((e) => e.message, 'message', contains('TRUNCATED'))),
      );
    });

    test('a stream with no envelope is refused', () {
      expect(
        () => parseGradeStream(gradeStream([graded('a', 2)], envelope: false)),
        throwsA(isA<Check8Abort>()
            .having((e) => e.message, 'message', contains('kind=envelope'))),
      );
    });

    test('complete=false is refused', () {
      expect(
        () => parseGradeStream(gradeStream([graded('a', 2)], complete: false)),
        throwsA(isA<Check8Abort>()
            .having((e) => e.message, 'message', contains('did not finish'))),
      );
    });

    test('a record with a missing `r` aborts — it is the field under test', () {
      final packJson = pack(
        packId: '9x9-easy-s1',
        tier: 'easy',
        records: [('a', 2)],
      );
      (packJson['puzzles'] as List).first.remove('r');

      expect(
        () => collectStoredRungs([packJson]),
        throwsA(isA<Check8Abort>().having((e) => e.message, 'message',
            contains('the field this check exists to verify'))),
      );
    });

    test('a duplicate id across packs aborts — the join key must be unique', () {
      expect(
        () => collectStoredRungs([
          pack(packId: '9x9-easy-s1', tier: 'easy', records: [('a', 2)]),
          pack(packId: '9x9-easy-s2', tier: 'easy', records: [('a', 2)]),
        ]),
        throwsA(isA<Check8Abort>()
            .having((e) => e.message, 'message', contains('duplicate'))),
      );
    });
  });

  group('end to end — a REAL graded puzzle', () {
    test('a real Grader rung compared against a stored r that matches it', () {
      // ⭐ The one case that touches the grader. `boxValidPuzzle` builds a
      // complete, box-valid partition; whatever rung the ladder reports for it
      // is what a correct pack record would have stored, so the comparator is
      // driven with a genuinely derived number rather than a chosen one.
      final puzzle = boxValidPuzzle(nine);
      final grade = Grader().grade(puzzle);
      final rung = grade is Solved ? grade.hardestRung : null;

      // A stall is a legitimate outcome for this fixture; the comparator's
      // contract is what is under test, so the assertion adapts to the real
      // result rather than assuming one.
      final stored = collectStoredRungs([
        pack(
          packId: '9x9-easy-s1',
          tier: 'easy',
          records: [('real', rung ?? 0)],
        ),
      ]);
      final grades = parseGradeStream(gradeStream([
        rung == null
            ? <String, dynamic>{
                'kind': 'grade',
                'id': 'real',
                'graded': true,
                'outcome': 'stalled',
                'hardestRung': null,
              }
            : graded('real', rung),
      ]));

      final result = compareRungs(grades, stored);

      if (rung == null) {
        expect(result.passed, isFalse,
            reason: 'no rung re-derived, but a rung is stored');
      } else {
        expect(result.passed, isTrue);
        expect(result.compared, 1);
      }
    });
  });
}
