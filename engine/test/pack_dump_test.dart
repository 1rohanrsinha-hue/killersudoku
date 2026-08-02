import 'dart:convert';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ⚠️ TWO TOOLS IMPORTED BY RELATIVE PATH, and the second one is the point.
// pack_dump WRITES the marker; pg3_pack REFUSES on it. The guard is fail-closed
// only if those two agree, so this file exercises the JOIN rather than testing
// each side against its own idea of the contract.
import '../tool/pack_dump.dart';
import '../tool/pg3_pack.dart' show kDumpMarkerKey, parseGrades, PackAbort;

// ═══════════════════════════════════════════════════════════════════════════
// PG4 PACK DUMP — the check-3 seam.
//
// Fixtures are built by ENCODING a real puzzle through Kpz1 and then decoding
// it back, rather than by hand-writing base64. That way a test that passes
// proves the codec round-trips on data the codec itself produced, which is the
// property the dump depends on.
// ═══════════════════════════════════════════════════════════════════════════

final GridConfig nine = GridConfig(3, 3);
final GridConfig six = GridConfig(2, 3);
const Kpz1 kpz1 = Kpz1();

/// A small but real puzzle: one cage per row, sums taken from the solution, so
/// the partition tiles the grid and every cage sum is satisfiable.
KillerPuzzle _puzzle(GridConfig config, {int givens = 0}) {
  final size = config.size;
  // ⛔ A BOX-SHIFTED Latin square, DELIBERATELY IDENTICAL to the `_puzzle`
  // helper in pg4_validate_test.dart — do not "simplify" either one back to the
  // cyclic `((r + c) % size) + 1`. That form has valid rows and columns but
  // REPEATING BOXES (box 0 would hold 1,2,3 / 2,3,4 / 3,4,5), so it is not a
  // legal solved grid. It was inert here, since nothing in this file calls
  // `Board.isSolved` — but it made pg4_validate_test's clean control assert
  // that an INVALID solution passes, and two same-named helpers differing in
  // validity is precisely how that drift returns. Derived from
  // boxRows/boxCols, so it is correct at 6x6 as well as 9x9 (invariant #4).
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
    config: config,
    cages: cages,
    board: board,
    solution: solution,
  );
}

/// The `p` and `s` a pack record would carry for [puzzle].
(String, String) _encodeRecord(KillerPuzzle puzzle) => (
      base64.encode(kpz1.encode(puzzle)),
      base64.encode(
        kpz1.packCells(puzzle.solution!, puzzle.config, allowEmpty: false),
      ),
    );

/// Wraps a phase-A-shaped envelope in phase B's and phase C's, exactly as the
/// real chain nests them, and returns grade lines phase D would consume.
List<String> _nestedGradeLines(Map<String, dynamic> phaseAEnvelope) {
  final phaseC = <String, dynamic>{
    'kind': 'envelope',
    'run': 'hard-yield phase C (grading)',
    'sourceEnvelope': <String, dynamic>{
      'kind': 'envelope',
      'run': 'hard-yield phase B',
      'sourceComplete': true,
      'sourceEnvelope': phaseAEnvelope,
    },
  };
  final puzzle = _puzzle(nine);
  return <String>[
    jsonEncode(phaseC),
    jsonEncode(<String, dynamic>{
      'kind': 'grade',
      'id': 'seam/0',
      'graded': true,
      'outcome': 'solved',
      'tier': 'hard',
      'hardestRung': 5,
      'puzzle': puzzle.toJson(),
    }),
    jsonEncode(<String, dynamic>{
      'kind': 'trailer',
      'complete': true,
      'gatePassed': true,
      'gateFailures': <String>[],
    }),
  ];
}

Map<String, dynamic> _envelope({String bucket = '9x9-hard'}) => buildEnvelope(
      bucket: bucket,
      grid: '9x9',
      drawProfile: 'easy',
      candidateTarget: 100,
      startedAt: '2026-08-02T00:00:00.000',
    );

void main() {
  group('lossless decode — p + s reconstruct the CP-SAT payload', () {
    test('D1: cages, sums, geometry and the SOLUTION all survive', () {
      final original = _puzzle(nine);
      final (p, s) = _encodeRecord(original);

      final rebuilt = reconstruct(recordId: 'd/1', p: p, s: s);

      expect(rebuilt.config, original.config);
      expect(rebuilt.cages, hasLength(original.cages.length));
      expect(rebuilt.totalCageSum, original.totalCageSum);
      // ⭐ THE CLAUSE THAT MATTERS: KPZ1 does NOT carry a solution, so a decode
      // alone yields null here. It is present only because `s` was read through
      // the same nibble codec and reattached.
      expect(rebuilt.solution, isNotNull);
      expect(rebuilt.solution!.toCellList(), original.solution!.toCellList());
    });

    test('D2: the GIVEN MASK survives — the 9x9-easy case', () {
      final original = _puzzle(nine, givens: 12);
      final (p, s) = _encodeRecord(original);

      final rebuilt = reconstruct(recordId: 'd/2', p: p, s: s);

      expect(rebuilt.board.toCellList(), original.board.toCellList());
      expect(rebuilt.board.toCellList().where((v) => v != 0), hasLength(12));
    });

    test('D3: 6x6 round-trips too — geometry is DERIVED, never assumed', () {
      final original = _puzzle(six);
      final (p, s) = _encodeRecord(original);

      final rebuilt = reconstruct(recordId: 'd/3', p: p, s: s);

      expect(rebuilt.config.boxRows, 2);
      expect(rebuilt.config.boxCols, 3);
      expect(rebuilt.solution!.toCellList(), original.solution!.toCellList());
    });

    test('D4: the toJson payload carries everything corpus_io parses', () {
      final (p, s) = _encodeRecord(_puzzle(nine, givens: 12));
      final json = reconstruct(recordId: 'd/4', p: p, s: s).toJson();

      // The exact key set `corpus_io.parse_puzzle` reads.
      expect(json['v'], isNotNull);
      expect(json['boxRows'], 3);
      expect(json['boxCols'], 3);
      expect(json['cells'], isA<List<dynamic>>());
      expect(json['solution'], isA<List<dynamic>>());
      expect(json['cages'], isA<List<dynamic>>());
    });
  });

  // ⚠️ THE ROUND TRIP IS NARROWER THAN IT LOOKS, and D5/D5b pin both edges of
  // it: it catches decode/encode ASYMMETRY (non-canonical cage order), and it
  // does NOT catch corruption that leaves a legal blob. It is also NOT check 1,
  // which runs over every record and asserts more.
  group('the round-trip self-check (NOT check 1)', () {
    test('D5: bytes whose cages are NOT in canonical order are refused', () {
      // ⭐ THE DEFECT THE ROUND TRIP ACTUALLY CATCHES. `decode` accepts any cage
      // order; `encode` SORTS by minimum cell index. So a pack written without
      // that sort decodes fine and re-encodes to different bytes — meaning its
      // stored content hash was taken over non-canonical bytes and the drift
      // tripwire rests on sand.
      //
      // Built by swapping two whole cage blocks in a REAL encoding, so the blob
      // stays individually legal: each cage is still strictly ascending, no
      // cell is claimed twice, and nothing overlaps.
      final (p, s) = _encodeRecord(_puzzle(nine));
      final bytes = base64.decode(p);
      // Header is 9 bytes; each row cage here is 2 (sum) + 1 (count) + 9
      // (cells) = 12 bytes, so blocks 0 and 1 are equal-length and swappable.
      const header = 9;
      const block = 12;
      final swapped = List<int>.of(bytes);
      for (int k = 0; k < block; k++) {
        swapped[header + k] = bytes[header + block + k];
        swapped[header + block + k] = bytes[header + k];
      }

      expect(
        () => reconstruct(
            recordId: 'd/5', p: base64.encode(swapped), s: s),
        throwsA(isA<DumpAbort>()
            .having((e) => e.message, 'message', contains('ROUND TRIP'))),
      );
    });

    test('D5b: LEGAL-but-wrong content round-trips — a documented LIMIT, not a '
        'defect', () {
      // ⚠️ PINS THE BOUNDARY SO NOBODY OVER-READS A GREEN DUMP. Flip a given's
      // nibble: the blob decodes to a DIFFERENT puzzle, re-encodes to those
      // same flipped bytes, and round-trips perfectly. Catching this is check
      // 3's job (CP-SAT) and check 2's, never the round trip's.
      final original = _puzzle(nine, givens: 12);
      final (p, s) = _encodeRecord(original);
      final bytes = base64.decode(p);
      final givenGridStart = bytes.length - ((nine.totalCells + 1) ~/ 2);
      // The first given's high nibble, 1..9, nudged to a different digit.
      final high = (bytes[givenGridStart] >> 4) & 0x0F;
      bytes[givenGridStart] =
          (((high % nine.size) + 1) << 4) | (bytes[givenGridStart] & 0x0F);

      final rebuilt =
          reconstruct(recordId: 'd/5b', p: base64.encode(bytes), s: s);

      // It survived the round trip — and it is NOT the puzzle that shipped.
      expect(rebuilt.board.toCellList(),
          isNot(equals(original.board.toCellList())));
    });

    test('D6: a truncated `p` is refused with a decode message', () {
      final (p, s) = _encodeRecord(_puzzle(nine));
      final bytes = base64.decode(p);
      final truncated = base64.encode(bytes.sublist(0, bytes.length - 4));

      expect(
        () => reconstruct(recordId: 'd/6', p: truncated, s: s),
        throwsA(isA<DumpAbort>()),
      );
    });

    test('D7: an `s` with an empty cell is refused — a solution has no holes',
        () {
      final puzzle = _puzzle(nine);
      final (p, _) = _encodeRecord(puzzle);
      // Pack the (mostly empty) BOARD as though it were the solution.
      final holed = base64.encode(
        kpz1.packCells(puzzle.board, puzzle.config, allowEmpty: true),
      );

      expect(
        () => reconstruct(recordId: 'd/7', p: p, s: holed),
        throwsA(isA<DumpAbort>()),
      );
    });
  });

  group('⛔ CONTRACT (a) — every envelope carries the marker', () {
    test('C1: buildEnvelope stamps kDumpMarkerKey at the TOP LEVEL', () {
      // Top level of the dump's own object is precisely where phase D reads it
      // once phase B and phase C have nested it.
      expect(_envelope().containsKey(kDumpMarkerKey), isTrue);
    });

    test('C2: the writer VERIFIES ITS OWN OUTPUT and throws on a stripped '
        'marker', () {
      final stripped = Map<String, dynamic>.of(_envelope())
        ..remove(kDumpMarkerKey);

      expect(
        () => encodeEnvelopeLine(stripped),
        throwsA(isA<DumpAbort>()
            .having((e) => e.message, 'message', contains(kDumpMarkerKey))),
      );
    });

    test('C3: a marked envelope serializes, and the marker survives JSON', () {
      final decoded =
          jsonDecode(encodeEnvelopeLine(_envelope())) as Map<String, dynamic>;
      expect(decoded.containsKey(kDumpMarkerKey), isTrue);
    });

    test('C4 — THE SEAM: an envelope this tool wrote makes phase D ABORT', () {
      // ⭐ THE TEST THIS FILE EXISTS FOR. Not "pack_dump writes a marker" and
      // separately "phase D refuses a marker", which two files could satisfy
      // while disagreeing about the key or its placement — but the real
      // envelope, through the real nesting, into phase D's real parser.
      expect(
        () => parseGrades(_nestedGradeLines(_envelope())),
        throwsA(isA<PackAbort>()
            .having((e) => e.message, 'message', contains(kDumpMarkerKey))),
      );
    });

    test('C5 — the seam CONTROL: the same chain without a dump envelope packs',
        () {
      // Without the control, C4 would pass even if phase D refused every
      // envelope. This is what makes C4 mean "dumps are refused".
      final plainPhaseA = <String, dynamic>{
        'kind': 'envelope',
        'grid': '9x9',
        'difficultyProfile': 'easy',
        'baseSeed': 20260801,
      };
      final grades = parseGrades(_nestedGradeLines(plainPhaseA));
      expect(grades.rows, hasLength(1));
      expect(grades.genSeed, 20260801);
    });
  });

  group('selection — deterministic, bucket-keyed, no randomness', () {
    test('S1: edge anchors come first — first pack i=0, last pack last record',
        () {
      final picks = selectPicks([5, 5, 5], 100);
      expect(picks.first, (0, 0));
      expect(picks[1], (2, 4));
    });

    test('S2: round-robin spans packs rather than draining one', () {
      final picks = selectPicks([10, 10, 10], 6);
      final packsTouched = picks.map((pick) => pick.$1).toSet();
      expect(packsTouched, hasLength(3));
    });

    test('S3: the per-bucket cap is respected exactly', () {
      expect(selectPicks([50, 50, 50, 50], 100), hasLength(100));
    });

    test('S4: identical arguments give identical picks', () {
      expect(selectPicks([7, 3, 11], 12), selectPicks([7, 3, 11], 12));
    });

    test('S5: a SHORT bucket comes back short, never padded and never looping',
        () {
      // Total records (4) below the ask (100): terminates and reports 4.
      final picks = selectPicks([2, 2], 100);
      expect(picks, hasLength(4));
      expect(picks.toSet(), hasLength(4), reason: 'no duplicate picks');
    });

    test('S6: no pick is ever out of range, and none repeats', () {
      final counts = [3, 1, 9, 4];
      final picks = selectPicks(counts, 100);
      for (final (pack, record) in picks) {
        expect(record, lessThan(counts[pack]));
        expect(record, greaterThanOrEqualTo(0));
      }
      expect(picks.toSet(), hasLength(picks.length));
    });

    test('S7: an empty bucket yields no picks rather than throwing', () {
      expect(selectPicks(<int>[], 100), isEmpty);
    });
  });

  group('the emitted JSONL is phase-A shaped', () {
    test('E1: envelope carries every key candidates_io requires', () {
      final envelope = _envelope();
      for (final key in const [
        'runSchemaVersion',
        'run',
        'writtenBy',
        'grid',
        'difficultyProfile',
        'baseSeed',
        'candidateTarget',
        'warmupCandidates',
        'partitionsPerGrid',
        'startedAt',
        'label',
      ]) {
        expect(envelope.containsKey(key), isTrue, reason: 'missing $key');
      }
      expect(envelope['runSchemaVersion'], 1);
    });

    test('E2: unrecoverable provenance is -1, NOT a plausible-looking value',
        () {
      final envelope = _envelope();
      // ⛔ The pack's genSeed here would be a FALSE claim: a real gridSeed is
      // genSeed + gridIndex, and the sample spans many packs anyway.
      expect(envelope['baseSeed'], -1);

      final (p, s) = _encodeRecord(_puzzle(nine));
      final row = buildCandidateRow(DumpSample(
        recordId: 'e/2',
        packId: '9x9-hard-s1000000000000',
        index: 42,
        puzzle: reconstruct(recordId: 'e/2', p: p, s: s),
      ));
      expect(row['gridSeed'], -1);
      expect(row['gridId'], -1);
      expect(row['gridBuildMs'], 0.0);
      expect(row['partitionMs'], 0.0);
      expect(row['warmup'], isFalse);
    });

    test('E3: a row carries every key candidates_io requires, plus provenance',
        () {
      final (p, s) = _encodeRecord(_puzzle(nine));
      final row = buildCandidateRow(DumpSample(
        recordId: '9x9-hard-s1000000000000-000042',
        packId: '9x9-hard-s1000000000000',
        index: 42,
        puzzle: reconstruct(recordId: 'e/3', p: p, s: s),
      ));
      for (final key in const [
        'id',
        'gridId',
        'gridSeed',
        'partitionIndexInGrid',
        'warmup',
        'cageCount',
        'gridBuildMs',
        'partitionMs',
        'label',
        'puzzle',
      ]) {
        expect(row.containsKey(key), isTrue, reason: 'missing $key');
      }
      // The id is the RECORD's id, so a verdict row joins straight back.
      expect(row['id'], '9x9-hard-s1000000000000-000042');
      expect(row['sourcePackId'], '9x9-hard-s1000000000000');
      expect(row['sourceIndex'], 42);
    });

    test('E4: the trailer records the row count, and -1 draw counters', () {
      final trailer = buildTrailer(37);
      expect(trailer['candidatesWritten'], 37);
      expect(trailer['complete'], isTrue);
      // -1, not 0 — a 0 would read as a measured zero.
      expect(trailer['drawAttempts'], -1);
      expect(trailer['partitionRejected'], -1);
      expect(trailer['solvedGridsBuilt'], -1);
      expect(trailer['attemptCapTripped'], isFalse);
    });

    test('E5: the PACK-DUMP-not-DRAW label rides on envelope AND row', () {
      final (p, s) = _encodeRecord(_puzzle(nine));
      final row = buildCandidateRow(DumpSample(
        recordId: 'e/5',
        packId: '9x9-hard-s1000000000000',
        index: 0,
        puzzle: reconstruct(recordId: 'e/5', p: p, s: s),
      ));
      expect('${_envelope()['label']}', contains('NOT A DRAW'));
      expect('${row['label']}', contains('NOT A DRAW'));
    });
  });

  group('bucket keying', () {
    test('B1: the key is (gridSize, tier) — six buckets, never three tiers',
        () {
      expect(bucketOf(nine, 'hard'), '9x9-hard');
      expect(bucketOf(six, 'hard'), '6x6-hard');
      // ⛔ The two must not collapse: a tier-keyed sample would draw 9x9 and
      // 6x6 Hard as one population.
      expect(bucketOf(nine, 'hard') == bucketOf(six, 'hard'), isFalse);
    });
  });
}
