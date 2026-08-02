import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ⚠️ A TOOL IS IMPORTED BY RELATIVE PATH, AND THAT IS NEW HERE. No existing
// test does it. The alternative was moving phase D's logic into
// engine/lib/src/ so a normal package import would reach it — which would SHIP
// the pool builder, and its crypto dependency, inside the app. Importing the
// tool keeps the logic where it belongs while still being unit-testable.
import '../tool/pg3_pack.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG3 PHASE D — the pack writer.
//
// Fixtures are hand-built phase-C grade lines rather than real pipeline output.
// Several cases below — an undecided row, a tier that disagrees with its rung —
// CANNOT be produced by a healthy pipeline, and a suite that could only use
// healthy input could not exercise the guards that exist for unhealthy input.
// ═══════════════════════════════════════════════════════════════════════════

final GridConfig six = GridConfig.six();
final GridConfig nine = GridConfig.classic9();
const Kpz1 kpz1 = Kpz1();
const TierTable tierTable = TierTable();

/// A puzzle with [givens] cells revealed from a synthetic full board.
///
/// ⚠️ The solution is NOT a valid solved grid and does not need to be:
/// `KillerPuzzle` validates a solution's GEOMETRY only, and nothing in phase D
/// re-solves anything. An obviously synthetic grid keeps that visible.
KillerPuzzle _puzzle(GridConfig config, {int givens = 0, int shift = 0}) {
  final solution = Board.fromList(
    config,
    List<int>.generate(
      config.totalCells,
      (i) => ((i + shift) % config.size) + 1,
    ),
  );
  final board = Board.empty(config);
  for (int i = 0; i < givens; i++) {
    final row = i ~/ config.size;
    final col = i % config.size;
    board.setValue(row, col, solution.valueAt(row, col));
  }
  final cages = config.size == 6
      ? <Cage>[
          Cage(config, [(0, 0), (0, 1)], 5),
          Cage(config, [(1, 0), (2, 0), (2, 1)], 9),
        ]
      : <Cage>[
          Cage(config, [(0, 0), (0, 1), (1, 0)], 12),
          Cage(config, [(4, 4), (4, 5)], 9),
        ];
  return KillerPuzzle(
    config: config,
    cages: cages,
    board: board,
    solution: solution,
  );
}

/// A phase-C envelope, with phase B's and phase A's nested inside it exactly as
/// the real chain nests them.
Map<String, dynamic> _envelope({
  String profile = 'easy',
  int baseSeed = 20260801,
  int? givensTarget,
  bool sourceComplete = true,
  String grid = '9x9',
  String? dumpedFromPack,
}) =>
    <String, dynamic>{
      'kind': 'envelope',
      'run': 'hard-yield phase C (grading)',
      'sourceEnvelope': <String, dynamic>{
        'kind': 'envelope',
        'run': 'hard-yield phase B',
        'sourceComplete': sourceComplete,
        'sourceEnvelope': <String, dynamic>{
          'kind': 'envelope',
          'run': 'phase A (draw)',
          'grid': grid,
          'difficultyProfile': profile,
          'baseSeed': baseSeed,
          // ⚠️ A CONDITIONAL SPREAD, not `if (x != null)` and not a null-aware
          // element. `use_null_aware_elements` rejects the first; the second
          // does not apply, because the nullable thing here is the VALUE and
          // the key is a plain string literal, so `?` on the key is meaningless
          // (`invalid_null_aware_operator`).
          //
          // ⭐ WHAT MATTERS FOR THE FIXTURE, whichever form is used: the field
          // is ABSENT when there is no givens target, never present-and-null —
          // which is what a real givens-free phase-A envelope looks like, and
          // in turn why phase D's fallback is 0 rather than an error.
          ...(givensTarget != null
              ? <String, dynamic>{'givensTarget': givensTarget}
              : <String, dynamic>{}),
          // ⛔ ABSENT unless a fixture asks for it — the same conditional-spread
          // shape as givensTarget, and for a sharper reason: the guard keys on
          // the key's PRESENCE, so a fixture that emitted it as
          // present-and-null would trip the guard on every ordinary draw and
          // the control test could never pass.
          ...(dumpedFromPack != null
              ? <String, dynamic>{kDumpMarkerKey: dumpedFromPack}
              : <String, dynamic>{}),
        },
      },
    };

Map<String, dynamic> _trailer({bool gatePassed = true}) => <String, dynamic>{
      'kind': 'trailer',
      'complete': true,
      'gatePassed': gatePassed,
      'gateFailures': gatePassed ? <String>[] : <String>['synthetic failure'],
    };

/// A graded, solved row. [tierOverride] exists only to build the divergent
/// fixture W3-negative needs.
Map<String, dynamic> _solvedRow(
  String id,
  KillerPuzzle puzzle, {
  required int rung,
  String? tierOverride,
}) =>
    <String, dynamic>{
      'kind': 'grade',
      'id': id,
      'graded': true,
      'outcome': 'solved',
      'tier': tierOverride ?? tierTable.tierFor(rung, puzzle.config).name,
      'hardestRung': rung,
      'puzzle': puzzle.toJson(),
    };

/// A row phase B did not return `UniqueSolution` for.
Map<String, dynamic> _skippedRow(String id, String verdict) =>
    <String, dynamic>{
      'kind': 'grade',
      'id': id,
      'graded': false,
      'skippedBecause': verdict,
      'puzzle': <String, dynamic>{},
    };

/// A graded row that did not solve.
Map<String, dynamic> _stalledRow(String id, KillerPuzzle puzzle) =>
    <String, dynamic>{
      'kind': 'grade',
      'id': id,
      'graded': true,
      'outcome': 'stalled',
      'tier': null,
      'hardestRung': null,
      'puzzle': puzzle.toJson(),
    };

List<String> _lines(
  Map<String, dynamic> envelope,
  List<Map<String, dynamic>> rows,
  Map<String, dynamic> trailer,
) =>
    <String>[
      jsonEncode(envelope),
      for (final r in rows) jsonEncode(r),
      jsonEncode(trailer),
    ];

Directory _tempDir() => Directory.systemTemp.createTempSync('pg3_pack_test_');

/// Runs phase D into a throwaway directory and returns the outcome.
PackOutcome _run(
  List<Map<String, dynamic>> rows, {
  Map<String, dynamic>? envelope,
  int emissionCap = kDefaultEmissionCap,
}) {
  final dir = _tempDir();
  try {
    return runPhaseD(
      gradeLines: _lines(envelope ?? _envelope(), rows, _trailer()),
      outDir: dir.path,
      emissionCap: emissionCap,
    );
  } finally {
    dir.deleteSync(recursive: true);
  }
}

/// Non-zero givenGrid nibbles in a record's canonical bytes.
int _countNibbles(PackRecord record, GridConfig config) {
  final bytes = base64.decode(record.p);
  final n = config.totalCells;
  final offset = bytes.length - ((n + 1) ~/ 2);
  var count = 0;
  for (int i = 0; i < n; i++) {
    final b = bytes[offset + (i >> 1)];
    final v = i.isEven ? (b >> 4) & 0x0F : b & 0x0F;
    if (v != 0) count++;
  }
  return count;
}

void main() {
  group('INVARIANT A — abort semantics', () {
    test('A1: a CpSatAbandoned row aborts, names the row, writes nothing', () {
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      final lines = _lines(_envelope(), [
        _solvedRow('a/0', _puzzle(nine), rung: 5),
        _skippedRow('a/1', 'CpSatAbandoned'),
      ], _trailer());

      expect(
        () => runPhaseD(gradeLines: lines, outDir: dir.path),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains('a/1'))),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('A2: ZERO written when the abandoned row is LAST', () {
      // ⭐ THE "NO PARTIAL PACK" CLAIM. Three would-be keepers precede the
      // undecided row, so a writer that streamed records as it routed them
      // would already have flushed a three-record pack. Nothing may exist.
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      final lines = _lines(_envelope(), [
        _solvedRow('b/0', _puzzle(nine, shift: 0), rung: 5),
        _solvedRow('b/1', _puzzle(nine, shift: 1), rung: 5),
        _solvedRow('b/2', _puzzle(nine, shift: 2), rung: 5),
        _skippedRow('b/3', 'CpSatAbandoned'),
      ], _trailer());

      expect(() => runPhaseD(gradeLines: lines, outDir: dir.path),
          throwsA(isA<PackAbort>()));
      expect(dir.listSync(), isEmpty);
      expect(File('${dir.path}/9x9-hard-s20260801.json').existsSync(), isFalse);
    });

    test('A3: the index-shift corruption — prevented, with its control', () {
      // Five rows, the middle one undecided. Dropping-and-continuing would
      // yield four records at indices 0,1,2,3 — every id after the hole shifted
      // by one, nothing thrown, every count agreeing.
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      List<Map<String, dynamic>> rows(Map<String, dynamic> middle) =>
          <Map<String, dynamic>>[
            _solvedRow('c/0', _puzzle(nine, shift: 0), rung: 5),
            _solvedRow('c/1', _puzzle(nine, shift: 1), rung: 5),
            middle,
            _solvedRow('c/3', _puzzle(nine, shift: 3), rung: 5),
            _solvedRow('c/4', _puzzle(nine, shift: 4), rung: 5),
          ];

      expect(
        () => runPhaseD(
          gradeLines: _lines(_envelope(),
              rows(_skippedRow('c/2', 'CpSatAbandoned')), _trailer()),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()),
      );
      expect(dir.listSync(), isEmpty);

      // THE CONTROL: the same five rows with the middle one DECIDED produce
      // five records at indices 0..4, the middle puzzle at index 2. This is
      // what the abort protects.
      final outcome = runPhaseD(
        gradeLines: _lines(
            _envelope(),
            rows(_solvedRow('c/2', _puzzle(nine, shift: 2), rung: 5)),
            _trailer()),
        outDir: dir.path,
      );
      final pack = outcome.packs.single;
      expect(pack.records.map((r) => r.i), [0, 1, 2, 3, 4]);
      expect(pack.records[2].id, '9x9-hard-s20260801-000002');
    });

    test('A4: MultipleSolutions and NoSolution do NOT abort', () {
      // ⭐⭐ THE DISCRIMINATOR THAT MAKES A1 MEAN ANYTHING. An implementation
      // aborting on any non-unique verdict would pass A1 and be catastrophically
      // wrong: roughly 80% of a real shard's rows are MultipleSolutions. Abort
      // is about UNDECIDED, never about not-a-keeper.
      final outcome = _run([
        _skippedRow('d/0', 'MultipleSolutions'),
        _solvedRow('d/1', _puzzle(nine), rung: 5),
        _skippedRow('d/2', 'NoSolution'),
        _skippedRow('d/3', 'MultipleSolutions'),
      ]);

      expect(outcome.packs.single.records, hasLength(1));
      expect(outcome.skippedByVerdict['MultipleSolutions'], 2);
      expect(outcome.skippedByVerdict['NoSolution'], 1);
    });

    test('A4b: a stalled row is counted and skipped, never fatal', () {
      final outcome = _run([
        _solvedRow('e/0', _puzzle(nine), rung: 5),
        _stalledRow('e/1', _puzzle(nine, shift: 1)),
      ]);
      expect(outcome.packs.single.records, hasLength(1));
      expect(outcome.skippedByOutcome['stalled'], 1);
    });

    test('A5: the trigger is the VERDICT, not phase B\'s capHit boolean', () {
      // Phase C does not carry capHit forward at all — its skipped-row record is
      // {kind,id,label,graded,skippedBecause,puzzle}. A row abandoned under a
      // limit BELOW the 60s cliff has capHit false upstream and is still
      // undecided, so the verdict string is both the only surviving signal and
      // the correct one.
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      final row = _skippedRow('f/0', 'CpSatAbandoned')..['capHit'] = false;
      expect(
        () => runPhaseD(
          gradeLines: _lines(_envelope(), [row], _trailer()),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('A6: phase A complete:false refuses, on the SAME terms', () {
      // ⚠️ DEFENCE IN DEPTH. The real abort for a short phase-A run is the
      // ORCHESTRATOR's, before phase B ever starts (PG3 commit 5). This is the
      // same rule enforced at the last place that can still refuse to write —
      // and it is the same abort path, not a softer variant.
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      expect(
        () => runPhaseD(
          gradeLines: _lines(
            _envelope(sourceComplete: false),
            [_solvedRow('g/0', _puzzle(nine), rung: 5)],
            _trailer(),
          ),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains('SHORT'))),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('A7: phase C gatePassed:false refuses, on the SAME terms', () {
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      expect(
        () => runPhaseD(
          gradeLines: _lines(
            _envelope(),
            [_solvedRow('h/0', _puzzle(nine), rung: 5)],
            _trailer(gatePassed: false),
          ),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains('gatePassed'))),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('A8: a missing trailer refuses, on the SAME terms', () {
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      final truncated = <String>[
        jsonEncode(_envelope()),
        jsonEncode(_solvedRow('i/0', _puzzle(nine), rung: 5)),
      ];
      expect(
        () => runPhaseD(gradeLines: truncated, outDir: dir.path),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains('trailer'))),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('A9: a PG4 dump-marked envelope refuses, on the SAME terms', () {
      // ⛔ THE VALIDATOR'S OWN OUTPUT, FENCED OUT OF THE WRITE PATH. A pack dump
      // is phase-A-SHAPED by design so phase B runs unchanged — which makes it
      // structurally indistinguishable from a draw to everything downstream.
      // Packing one would write under an ALREADY-EXISTING packId, re-indexed
      // from 0, reassigning every shipped id to a different puzzle while
      // nothing throws and every count still agrees.
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      expect(
        () => runPhaseD(
          gradeLines: _lines(
            _envelope(dumpedFromPack: '9x9-hard-s1000000000000'),
            [_solvedRow('k/0', _puzzle(nine), rung: 5)],
            _trailer(),
          ),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains(kDumpMarkerKey))),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('A9-control: an UNMARKED envelope still packs normally', () {
      // ⭐ THE GUARD'S OTHER HALF. A refusal that also refused real draws would
      // pass A9 and break the pipeline, so the control is what makes A9 mean
      // "dumps are refused" rather than "something is refused". Identical
      // fixture to A9 except the marker is absent.
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));

      final outcome = runPhaseD(
        gradeLines: _lines(
          _envelope(),
          [_solvedRow('k/1', _puzzle(nine), rung: 5)],
          _trailer(),
        ),
        outDir: dir.path,
      );

      expect(outcome.packs, hasLength(1));
      expect(outcome.packs.single.records, hasLength(1));
      expect(dir.listSync(), isNotEmpty);
    });

    test('all five triggers share ONE abort path and ONE set of terms', () {
      // One abort path, several triggers — not a softer variant for the milder
      // ones. Every case: PackAbort, and an untouched out-dir.
      //
      // ⚠️ THE COUNT IN THIS TEST'S NAME IS A CLAIM ABOUT THE MAP BELOW. It read
      // "four" until the dump-marker trigger was added. `triggers` is not in the
      // counted-phrase sweep's noun list, so the sweep CANNOT see this header —
      // it is verified by hand against the cases, exactly as CLAUDE.md says new
      // counted headers must be.
      final cases = <String, List<String>>{
        'undecided row': _lines(
            _envelope(), [_skippedRow('j/0', 'CpSatAbandoned')], _trailer()),
        'phase A short': _lines(_envelope(sourceComplete: false),
            [_solvedRow('j/1', _puzzle(nine), rung: 5)], _trailer()),
        'phase C red': _lines(
            _envelope(),
            [_solvedRow('j/2', _puzzle(nine), rung: 5)],
            _trailer(gatePassed: false)),
        'no trailer': <String>[
          jsonEncode(_envelope()),
          jsonEncode(_solvedRow('j/3', _puzzle(nine), rung: 5)),
        ],
        'PG4 pack dump': _lines(
            _envelope(dumpedFromPack: '6x6-medium-s3000000000000'),
            [_solvedRow('j/4', _puzzle(nine), rung: 5)],
            _trailer()),
      };

      cases.forEach((label, lines) {
        final dir = _tempDir();
        addTearDown(() => dir.deleteSync(recursive: true));
        expect(() => runPhaseD(gradeLines: lines, outDir: dir.path),
            throwsA(isA<PackAbort>()),
            reason: label);
        expect(dir.listSync(), isEmpty, reason: label);
      });
    });
  });

  group('write-time checked redundancies (PG4 check 5)', () {
    test('W1: id == formatPuzzleId(packId, i) on every record', () {
      final outcome = _run([
        _solvedRow('k/0', _puzzle(nine, shift: 0), rung: 5),
        _solvedRow('k/1', _puzzle(nine, shift: 1), rung: 5),
      ]);
      final pack = outcome.packs.single;
      for (final record in pack.records) {
        expect(record.id, formatPuzzleId(pack.packId, record.i));
      }
    });

    test('W2: nibble count == pack.givens — 12 on the dig arm', () {
      final outcome = _run(
        [_solvedRow('l/0', _puzzle(nine, givens: 12), rung: 5)],
        envelope: _envelope(givensTarget: 12),
      );
      final pack = outcome.packs.single;
      expect(pack.givens, 12);
      expect(_countNibbles(pack.records.single, nine), 12);
    });

    test('W2: nibble count == pack.givens — 0 on a givens-free arm', () {
      final outcome = _run([_solvedRow('m/0', _puzzle(nine), rung: 5)]);
      final pack = outcome.packs.single;
      expect(pack.givens, 0);
      expect(_countNibbles(pack.records.single, nine), 0);
    });

    test('W2 negative: a givens count disagreeing with the pack aborts', () {
      // The envelope declares 12; the puzzle carries 4.
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(
        () => runPhaseD(
          gradeLines: _lines(
            _envelope(givensTarget: 12),
            [_solvedRow('n/0', _puzzle(nine, givens: 4), rung: 5)],
            _trailer(),
          ),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains('givens'))),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('W3: tierFor(r, config) == pack.tier', () {
      final outcome = _run([_solvedRow('o/0', _puzzle(nine), rung: 3)]);
      final pack = outcome.packs.single;
      expect(pack.tier, tierTable.tierFor(3, nine));
      expect(pack.records.single.r, 3);
    });

    test('W3 negative: a recorded tier DIVERGING from its rung is fatal', () {
      // ⭐ THE FIXTURE GENUINELY DIVERGES, so this bites rather than asserting a
      // tautology: rung 5 re-derives to `hard` at 9x9 and the row claims
      // `medium`. Phase D routes by the RE-DERIVED tier, so a disagreement means
      // phase C and phase D read different tier tables — an engine bug, never a
      // row to re-route silently.
      expect(tierTable.tierFor(5, nine), Difficulty.hard);
      expect(tierTable.tierFor(5, nine).name, isNot('medium'));

      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(
        () => runPhaseD(
          gradeLines: _lines(
            _envelope(),
            [
              _solvedRow('p/0', _puzzle(nine), rung: 5, tierOverride: 'medium'),
            ],
            _trailer(),
          ),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains('medium'))),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('W4: count == puzzles.length', () {
      final outcome = _run([
        _solvedRow('q/0', _puzzle(nine, shift: 0), rung: 5),
        _solvedRow('q/1', _puzzle(nine, shift: 1), rung: 5),
        _solvedRow('q/2', _puzzle(nine, shift: 2), rung: 5),
      ]);
      final json = outcome.packs.single.toJson();
      expect(json['count'], 3);
      expect((json['puzzles'] as List).length, 3);
    });

    test('W5: every record\'s geometry equals the pack\'s', () {
      final outcome = _run(
        [_solvedRow('r/0', _puzzle(six), rung: 5)],
        envelope: _envelope(grid: '6x6'),
      );
      final pack = outcome.packs.single;
      expect(pack.config.boxRows, 2);
      expect(pack.config.boxCols, 3);
      final decoded = kpz1.decode(
        Uint8List.fromList(base64.decode(pack.records.single.p)),
      );
      expect(decoded.config, pack.config);
    });

    test('W6: a solved row with no solution is fatal', () {
      // Constructs cleanly: KillerPuzzle's solution parameter is optional and
      // its geometry check is skipped when null, so this reaches phase D's
      // guard rather than throwing at construction.
      final withoutSolution = KillerPuzzle(
        config: nine,
        cages: <Cage>[
          Cage(nine, [(0, 0), (0, 1), (1, 0)], 12),
        ],
        board: Board.empty(nine),
      );
      expect(withoutSolution.solution, isNull);

      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(
        () => runPhaseD(
          gradeLines: _lines(_envelope(),
              [_solvedRow('s/0', withoutSolution, rung: 5)], _trailer()),
          outDir: dir.path,
        ),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains('solution'))),
      );
      expect(dir.listSync(), isEmpty);
    });
  });

  group('i is STORED, never inferred from position', () {
    test('I1: i on every record equals the accumulator counter', () {
      final outcome = _run([
        for (int k = 0; k < 4; k++)
          _solvedRow('t/$k', _puzzle(nine, shift: k), rung: 5),
      ]);
      expect(outcome.packs.single.records.map((r) => r.i), [0, 1, 2, 3]);
    });

    test('I2: a pack with a GAP keeps its ids — position 2 holds i = 3', () {
      // ⛔ The record-level twin of pack_format_test.dart's P4. A post-generation
      // filter leaves a hole while the surrounding records keep their
      // identities; a reader inferring i from array position would shift every
      // id after the hole and silently corrupt the LRS key.
      final outcome = _run([
        for (int k = 0; k < 5; k++)
          _solvedRow('u/$k', _puzzle(nine, shift: k), rung: 5),
      ]);
      final pack = outcome.packs.single;

      final json = pack.toJson();
      final puzzles = List<Map<String, dynamic>>.from(json['puzzles'] as List)
        ..removeAt(2);

      expect(puzzles.map((p) => p['i']), [0, 1, 3, 4]);
      expect(puzzles[2]['i'], 3);
      expect(puzzles[2]['id'], '${pack.packId}-000003');
      expect(puzzles[2]['id'], isNot('${pack.packId}-000002'));
      for (final p in puzzles) {
        expect(p['id'], formatPuzzleId(pack.packId, p['i'] as int));
      }
    });
  });

  group('the surplus levers', () {
    test('S1: keep-up-to-cap — ten keepers, cap 100, ten written', () {
      // ⭐ AND phase D has NO TARGET CONCEPT. The pool target for this tier is
      // 4,000 and a per-shard target would be a few hundred; neither exists in
      // this tool and neither changes the outcome. Bounding production is the
      // orchestrator's lever; bounding what SHIPS is phase E's.
      final outcome = _run(
        [
          for (int k = 0; k < 10; k++)
            _solvedRow('v/$k', _puzzle(nine, shift: k), rung: 5),
        ],
        emissionCap: 100,
      );
      expect(outcome.packs.single.records, hasLength(10));
      expect(outcome.packs.single.surplusBeyondCap, 0);
    });

    test('S2: beyond the cap is COUNTED and reported, never silently dropped',
        () {
      final outcome = _run(
        [
          for (int k = 0; k < 10; k++)
            _solvedRow('w/$k', _puzzle(nine, shift: k), rung: 5),
        ],
        emissionCap: 6,
      );
      final pack = outcome.packs.single;
      expect(pack.records, hasLength(6));
      expect(pack.surplusBeyondCap, 4);
    });

    test('S2b: with MIXED rungs and the cap BINDING, each written r matches '
        'its own puzzle', () {
      // ⭐⭐ THE TEST FOR THE PARALLEL-LIST BUG CLASS. Every other fixture uses a
      // single rung, so a rung attached to the wrong puzzle would be invisible.
      // Rungs 3 and 4 BOTH map to medium at 9x9 (TierTable._byRung), so mixed
      // rungs land in ONE accumulator and the emission cap cuts across them —
      // exactly where two lists appended in lockstep could drift apart.
      expect(tierTable.tierFor(3, nine), Difficulty.medium);
      expect(tierTable.tierFor(4, nine), Difficulty.medium);

      const rungs = [3, 4, 3, 4, 3, 4];
      final outcome = _run(
        [
          for (int k = 0; k < rungs.length; k++)
            _solvedRow('ss/$k', _puzzle(nine, shift: k), rung: rungs[k]),
        ],
        emissionCap: 4,
      );

      final pack = outcome.packs.single;
      expect(pack.tier, Difficulty.medium);
      expect(pack.records, hasLength(4));
      expect(pack.surplusBeyondCap, 2);

      // The written records are the FIRST four keepers, in order, each carrying
      // its OWN rung — not a shifted or truncated rung sequence.
      expect(pack.records.map((r) => r.r), [3, 4, 3, 4]);

      // And every stored r still re-derives to the pack's tier: the redundancy
      // PG4 check 5 re-runs.
      for (final record in pack.records) {
        expect(tierTable.tierFor(record.r, pack.config), pack.tier);
      }
    });

    test('S3: phase D consumes the whole file — it does not draw-stop', () {
      final outcome = _run([
        for (int k = 0; k < 7; k++)
          _solvedRow('x/$k', _puzzle(nine, shift: k), rung: 5),
      ]);
      expect(outcome.packs.single.records, hasLength(7));
    });

    test('S4: phase D writes NO manifest — selection is phase E\'s', () {
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));
      runPhaseD(
        gradeLines: _lines(_envelope(),
            [_solvedRow('y/0', _puzzle(nine), rung: 5)], _trailer()),
        outDir: dir.path,
      );
      final names = dir.listSync().map((e) => e.uri.pathSegments.last).toList();
      expect(names, ['9x9-hard-s20260801.json']);
      expect(File('${dir.path}/manifest.json').existsSync(), isFalse);
    });

    test('S5: F4 — three tiers, three packs, one genSeed, each i from 0', () {
      final outcome = _run(
        [
          _solvedRow('z/0', _puzzle(six, shift: 0), rung: 2),
          _solvedRow('z/1', _puzzle(six, shift: 1), rung: 3),
          _solvedRow('z/2', _puzzle(six, shift: 2), rung: 5),
          _solvedRow('z/3', _puzzle(six, shift: 3), rung: 2),
        ],
        envelope: _envelope(grid: '6x6'),
      );

      expect(outcome.packs, hasLength(3));
      expect(outcome.packs.map((p) => p.packId).toSet(), {
        '6x6-easy-s20260801',
        '6x6-medium-s20260801',
        '6x6-hard-s20260801',
      });
      for (final pack in outcome.packs) {
        expect(pack.genSeed, 20260801);
        expect(pack.records.first.i, 0, reason: pack.packId);
      }
      expect(
        outcome.packs.firstWhere((p) => p.tier == Difficulty.easy).records,
        hasLength(2),
      );
    });

    test('S6: an empty tier writes NO pack, not a count:0 file', () {
      final outcome = _run([
        _solvedRow('aa/0', _puzzle(nine, shift: 0), rung: 5),
        _solvedRow('aa/1', _puzzle(nine, shift: 1), rung: 3),
      ]);
      expect(outcome.packs, hasLength(2));
      expect(
          outcome.packs.map((p) => p.tier), isNot(contains(Difficulty.easy)));
    });
  });

  group('record and pack fields', () {
    test('F1: drawProfile records the BIAS APPLIED, not the tier', () {
      // ⭐ A `hard` pack carrying `drawProfile: "easy"` is CORRECT. At 9x9 the
      // profile inversion makes them anti-correlated — every Hard keeper comes
      // from an Easy-profile draw — so normalizing this field to the tier would
      // destroy the provenance that makes regenerate(id) well-defined.
      final outcome = _run([_solvedRow('bb/0', _puzzle(nine), rung: 5)]);
      final pack = outcome.packs.single;
      expect(pack.tier, Difficulty.hard);
      expect(pack.drawProfile, 'easy');
      expect(pack.drawProfile, isNot('hard'));
      expect(pack.toJson()['drawProfile'], 'easy');
    });

    test('F1b: at 6x6 the same profile yields a real Easy band', () {
      final outcome = _run(
        [_solvedRow('cc/0', _puzzle(six), rung: 2)],
        envelope: _envelope(grid: '6x6'),
      );
      final pack = outcome.packs.single;
      expect(pack.tier, Difficulty.easy);
      expect(pack.drawProfile, 'easy');
    });

    test('F2: r is stored per record', () {
      final outcome = _run([
        _solvedRow('dd/0', _puzzle(nine, shift: 0), rung: 5),
        _solvedRow('dd/1', _puzzle(nine, shift: 1), rung: 5),
      ]);
      expect(outcome.packs.single.records.map((r) => r.r), [5, 5]);
    });

    test('F3: h is sha256-128 — leading 16 bytes, base64url, unpadded, 22', () {
      final outcome = _run([_solvedRow('ee/0', _puzzle(nine), rung: 5)]);
      final record = outcome.packs.single.records.single;

      expect(record.h, hasLength(22));
      expect(record.h, isNot(contains('=')));

      // An INDEPENDENT expectation, computed here rather than read back from the
      // tool's own output.
      final canonical = base64.decode(record.p);
      final expected = base64Url
          .encode(sha256.convert(canonical).bytes.sublist(0, 16))
          .replaceAll('=', '');
      expect(record.h, expected);
    });

    test('F4: h EXCLUDES the solution', () {
      // Two puzzles differing ONLY in the stored solution: same geometry, same
      // partition, same sums, same (zero) givens. Both solutions are 9x9, so
      // KillerPuzzle's solution-geometry check passes and construction succeeds.
      final a = _puzzle(nine, shift: 0);
      final b = KillerPuzzle(
        config: nine,
        cages: a.cages,
        board: a.board,
        solution: Board.fromList(
          nine,
          List<int>.generate(nine.totalCells, (i) => ((i + 4) % 9) + 1),
        ),
      );
      final outcome = _run([
        _solvedRow('ff/0', a, rung: 5),
        _solvedRow('ff/1', b, rung: 5),
      ]);
      final records = outcome.packs.single.records;
      expect(records[0].h, records[1].h);
      expect(records[0].p, records[1].p);
      expect(records[0].s, isNot(records[1].s));
    });

    test('F5: every pack-level field is present and correct', () {
      final outcome = _run(
        [_solvedRow('gg/0', _puzzle(nine, givens: 12), rung: 5)],
        envelope: _envelope(givensTarget: 12),
      );
      final json = outcome.packs.single.toJson();

      expect(json['formatVersion'], kPackFormatVersion);
      expect(json['packId'], '9x9-hard-s20260801');
      expect(json['boxRows'], 3);
      expect(json['boxCols'], 3);
      expect(json['tier'], 'hard');
      expect(json['genSeed'], 20260801);
      expect(json['givens'], 12);
      expect(json['drawProfile'], 'easy');
      expect(json['canonicalLayoutVersion'], kCanonicalLayoutVersion);
      expect(json['hashAlgorithm'], 'sha256-128');
      expect(json['generatorVersion'], kGeneratorVersion);
      expect(json['count'], 1);
    });

    test('F6: genSeed comes from phase A\'s baseSeed, not the CLI', () {
      final outcome = _run(
        [_solvedRow('hh/0', _puzzle(nine), rung: 5)],
        envelope: _envelope(baseSeed: 31415926),
      );
      expect(outcome.packs.single.genSeed, 31415926);
      expect(outcome.packs.single.packId, endsWith('-s31415926'));
    });

    test('a written pack round-trips through JSON', () {
      final dir = _tempDir();
      addTearDown(() => dir.deleteSync(recursive: true));
      runPhaseD(
        gradeLines: _lines(_envelope(),
            [_solvedRow('ii/0', _puzzle(nine), rung: 5)], _trailer()),
        outDir: dir.path,
      );
      final file = File('${dir.path}/9x9-hard-s20260801.json');
      expect(file.existsSync(), isTrue);
      final decoded =
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      expect(decoded['packId'], '9x9-hard-s20260801');
      expect((decoded['puzzles'] as List).single, isA<Map<String, dynamic>>());
    });
  });
}
