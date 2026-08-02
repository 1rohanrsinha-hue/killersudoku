import 'package:test/test.dart';

import '../tool/pg4_check4.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG4 CHECK 4 — the replay driver's pure layer.
//
// ⚠️ WHAT A GREEN SUITE HERE DOES AND DOES NOT PROVE, stated up front because
// the gap is real. These fixtures stand in for `SHARD` and `phase_d.log`; the
// tests exercise the PARSING, the REFUSALS, the selection rule, the outcome
// split and the byte comparison. They do NOT exercise reading the real files
// off disk, and they cannot run a replay. The tool's IO layer is reviewed by
// eye, not covered here.
//
// ⛔ THE LITERALS ARE ASSERTED AS LITERALS. The NOT-RUN discipline is phrased
// identically across pg4_validate, the h check and this tool, and a paraphrase
// at one site is how that erodes — so these compare whole strings rather than
// substrings.
// ═══════════════════════════════════════════════════════════════════════════

const String _digShard = '''
arm            9x9-easy
runLabel       9x9-easy
genSeed        2000000000000
shardSize      500
gridSize       9
dig            yes
digNodeBudget  100000
cpsatTimeLimit 60
startedAt      2026-07-30T16:31:17Z
''';

const String _givensFreeShard = '''
arm            9x9-mh
runLabel       9x9-mh
genSeed        1000000000000
shardSize      50
gridSize       9
dig            no
digNodeBudget  n/a
cpsatTimeLimit 60
startedAt      2026-07-30T16:25:27Z
''';

const String _phaseDLog = '''
══ PG3 PHASE D — PACK ══════════════════════════════════════
[pg3d] in:  /x/grades.jsonl
[pg3d] out: /x/packs
[pg3d] emission cap: 100000  (a net; should never bind)

[pg3d] 9x9-medium-s1000000000000      2 records   givens=0  drawProfile=easy
''';

/// A minimal manifest packs[] list spanning both geometries.
List<Map<String, dynamic>> _listed() => [
      {'packId': '9x9-hard-s1000010000000', 'tier': 'hard', 'boxRows': 3, 'boxCols': 3},
      {'packId': '9x9-hard-s1000000000000', 'tier': 'hard', 'boxRows': 3, 'boxCols': 3},
      {'packId': '9x9-medium-s1000000000000', 'tier': 'medium', 'boxRows': 3, 'boxCols': 3},
      {'packId': '9x9-easy-s2000000000000', 'tier': 'easy', 'boxRows': 3, 'boxCols': 3},
      {'packId': '6x6-easy-s3000010000000', 'tier': 'easy', 'boxRows': 2, 'boxCols': 3},
      {'packId': '6x6-easy-s3000000000000', 'tier': 'easy', 'boxRows': 2, 'boxCols': 3},
      {'packId': '6x6-hard-s3000000000000', 'tier': 'hard', 'boxRows': 2, 'boxCols': 3},
    ];

String _pack(String packId, List<(String, String)> records) {
  final puzzles = records
      .map((r) => '{"id":"${r.$1}","i":0,"p":"${r.$2}","s":"s","h":"h","r":5}')
      .join(',');
  return '{"formatVersion":1,"packId":"$packId","count":${records.length},'
      '"puzzles":[$puzzles]}\n';
}

List<int> _bytes(String s) => s.codeUnits;

void main() {
  group('1 — SHARD parsing, and REFUSE-never-default', () {
    test('P1: every field is extracted from a dig-arm SHARD', () {
      final params = parseShardFile(_digShard, '/pool/out/runs/x/SHARD');
      expect(params.arm, '9x9-easy');
      expect(params.runLabel, '9x9-easy');
      expect(params.genSeed, '2000000000000');
      expect(params.shardSize, 500);
      expect(params.gridSize, 9);
      expect(params.dig, isTrue);
      // ⭐ CONTRACT (b): the value PG2 made required-with-no-default, recovered
      // from the shard's own record rather than assumed.
      expect(params.digNodeBudget, 100000);
      expect(params.cpsatTimeLimit, 60);
      expect(params.sourcePath, '/pool/out/runs/x/SHARD');
    });

    test('P2: a givens-free SHARD parses with a null budget', () {
      final params = parseShardFile(_givensFreeShard, '/x/SHARD');
      expect(params.dig, isFalse);
      expect(params.digNodeBudget, isNull);
    });

    test('P3 — THE LOAD-BEARING REFUSAL: a dig arm with "n/a" is REFUSED, '
        'never defaulted', () {
      final broken = _digShard.replaceFirst('100000', 'n/a');
      expect(
        () => parseShardFile(broken, '/x/SHARD'),
        throwsA(isA<Check4Abort>()
            .having((e) => e.message, 'message', contains('NO DEFAULT'))),
      );
    });

    test('P4: a MISSING field is refused, naming the file and the field', () {
      final broken =
          _digShard.split('\n').where((l) => !l.startsWith('shardSize')).join('\n');
      expect(
        () => parseShardFile(broken, '/pool/out/runs/x/SHARD'),
        throwsA(isA<Check4Abort>()
            .having((e) => e.message, 'message', contains('shardSize'))
            .having((e) => e.message, 'message',
                contains('/pool/out/runs/x/SHARD'))),
      );
    });

    test('P5: a numeric budget on a GIVENS-FREE arm is refused as an '
        'inconsistency', () {
      final broken = _givensFreeShard.replaceFirst('n/a', '100000');
      expect(
        () => parseShardFile(broken, '/x/SHARD'),
        throwsA(isA<Check4Abort>()),
      );
    });

    test('P6: an unknown arm is refused', () {
      final broken = _digShard.replaceFirst('9x9-easy', '9x9-nonsense');
      expect(() => parseShardFile(broken, '/x/SHARD'),
          throwsA(isA<Check4Abort>()));
    });
  });

  group('2 — the emission cap is LOG-sourced, and refused when absent', () {
    test('E1: parsed out of phase_d.log', () {
      expect(parseEmissionCap(_phaseDLog, '/x/phase_d.log'), 100000);
    });

    test('E2: a log without the line is REFUSED, not defaulted', () {
      // ⛔ Phase D writes no trailer, so this log is the only record. The
      // tool's own default would probably be right — and "probably right" is
      // exactly what a drift tripwire may not rest on.
      const noLine = '══ PG3 PHASE D — PACK ══\n[pg3d] in: /x\n';
      expect(
        () => parseEmissionCap(noLine, '/x/phase_d.log'),
        throwsA(isA<Check4Abort>()
            .having((e) => e.message, 'message', contains('/x/phase_d.log'))),
      );
    });
  });

  group('3 — shard selection by the pre-committed rule', () {
    test('S1: the arm\'s FIRST bucket is bucket-name ascending', () {
      expect(firstBucketFor('9x9-mh'), '9x9-hard');
      expect(firstBucketFor('9x9-easy'), '9x9-easy');
      expect(firstBucketFor('6x6-all'), '6x6-easy');
    });

    test('S2: the first listed pack of that bucket, in packId order', () {
      expect(selectPackId(_listed(), '9x9-hard'), '9x9-hard-s1000000000000');
      expect(selectPackId(_listed(), '6x6-easy'), '6x6-easy-s3000000000000');
    });

    test('S3: selection does not depend on manifest order', () {
      final reversed = _listed().reversed.toList();
      expect(selectPackId(reversed, '9x9-hard'), '9x9-hard-s1000000000000');
    });

    test('S4: a bucket with no listed packs is refused', () {
      expect(() => selectPackId(_listed(), '6x6-medium'),
          throwsA(isA<Check4Abort>()));
    });

    test('S5: genSeed is read off the packId suffix', () {
      expect(genSeedOf('9x9-hard-s1000000000000'), '1000000000000');
      expect(genSeedOf('6x6-easy-s3000010000000'), '3000010000000');
    });
  });

  group('4 — byte-identity, and per-record diagnosis below it', () {
    test('B1: identical bytes pass', () {
      final pack = _pack('9x9-hard-s1', [('9x9-hard-s1-000000', 'AAAA')]);
      final result = comparePack(
        packId: '9x9-hard-s1',
        shipped: _bytes(pack),
        replayed: _bytes(pack),
      );
      expect(result.identical, isTrue);
    });

    test('B2: a one-byte difference FAILS and names the differing record', () {
      final shipped = _pack('9x9-hard-s1', [
        ('9x9-hard-s1-000000', 'AAAA'),
        ('9x9-hard-s1-000001', 'BBBB'),
      ]);
      final replayed = _pack('9x9-hard-s1', [
        ('9x9-hard-s1-000000', 'AAAA'),
        ('9x9-hard-s1-000001', 'BBBC'),
      ]);
      final result = comparePack(
        packId: '9x9-hard-s1',
        shipped: _bytes(shipped),
        replayed: _bytes(replayed),
      );
      expect(result.identical, isFalse);
      expect(result.differingRecordIds, contains('9x9-hard-s1-000001'));
      expect(result.differingRecordIds, isNot(contains('9x9-hard-s1-000000')));
    });

    test('B3: a record absent from the replay is named as absent', () {
      final shipped = _pack('9x9-hard-s1', [
        ('9x9-hard-s1-000000', 'AAAA'),
        ('9x9-hard-s1-000001', 'BBBB'),
      ]);
      final replayed =
          _pack('9x9-hard-s1', [('9x9-hard-s1-000000', 'AAAA')]);
      final result = comparePack(
        packId: '9x9-hard-s1',
        shipped: _bytes(shipped),
        replayed: _bytes(replayed),
      );
      expect(result.identical, isFalse);
      expect(result.differingRecordIds.join(' '), contains('absent from the '
          'replay'));
    });

    test('B4: identical records in a DIFFERENT ORDER still fail the bar', () {
      // ⭐ The bar is the BYTES. Record order is part of what check 4 verifies,
      // because a reordered pack means the pipeline did not reproduce itself.
      final shipped = _pack('9x9-hard-s1', [
        ('9x9-hard-s1-000000', 'AAAA'),
        ('9x9-hard-s1-000001', 'BBBB'),
      ]);
      final replayed = _pack('9x9-hard-s1', [
        ('9x9-hard-s1-000001', 'BBBB'),
        ('9x9-hard-s1-000000', 'AAAA'),
      ]);
      final result = comparePack(
        packId: '9x9-hard-s1',
        shipped: _bytes(shipped),
        replayed: _bytes(replayed),
      );
      expect(result.identical, isFalse);
      // Every record matches individually, so the diagnosis must say so rather
      // than list nothing and look like a spurious failure.
      expect(result.differingRecordIds, isEmpty);
      expect(result.detail, contains('RECORD ORDER'));
    });
  });

  group('5 — the three-way replay outcome, asserted as LITERALS', () {
    test('O1: packs present ⇒ comparable', () {
      expect(
        classifyReplay(hasPacks: true, hasAbortedMarker: false),
        ReplayOutcome.comparable,
      );
    });

    test('O2: no packs + ABORTED marker ⇒ the cap-hit NOT-RUN string', () {
      final outcome =
          classifyReplay(hasPacks: false, hasAbortedMarker: true);
      expect(outcome, ReplayOutcome.capHitNotRun);
      expect(
        messageFor(outcome),
        'check 4 did not run on this arm — NOT RUN is not passed',
      );
    });

    test('O3: no packs AND no marker ⇒ the INDETERMINATE string', () {
      // ⛔ THE CASE THAT MUST NOT MASQUERADE AS A CLEAN CAP-HIT. A replay that
      // crashed, was killed, or never ran is "we do not know what happened" —
      // reporting it as a cap-hit finding would launder that into "we know, and
      // it was benign".
      final outcome =
          classifyReplay(hasPacks: false, hasAbortedMarker: false);
      expect(outcome, ReplayOutcome.indeterminate);
      expect(
        messageFor(outcome),
        'replay produced neither packs nor abort marker — indeterminate, '
        'check did not run on this arm',
      );
    });

    test('O4: the two non-comparable messages are DISTINCT', () {
      expect(kCapHitNotRun, isNot(equals(kIndeterminate)));
    });

    test('O5: an ABORTED marker alongside packs is still comparable — packs '
        'win', () {
      // A marker left over from an earlier attempt must not suppress a
      // comparison the replay actually made possible.
      expect(
        classifyReplay(hasPacks: true, hasAbortedMarker: true),
        ReplayOutcome.comparable,
      );
    });
  });

  group('6 — scratch out-root containment', () {
    test('C1: a scratch path INSIDE the pool is refused', () {
      expect(
        () => assertScratchOutsidePool('pool/out', 'pool/out/replay'),
        throwsA(isA<Check4Abort>()
            .having((e) => e.message, 'message', contains('RETIRES A SEED'))),
      );
    });

    test('C2: the pool itself as scratch is refused', () {
      expect(() => assertScratchOutsidePool('pool/out', 'pool/out'),
          throwsA(isA<Check4Abort>()));
    });

    test('C3: a sibling directory is allowed', () {
      expect(() => assertScratchOutsidePool('pool/out', 'pool/replay_scratch'),
          returnsNormally);
    });

    test('C4: a path merely PREFIXED by the pool name is allowed', () {
      // "pool/outside" starts with "pool/out" as a STRING but is not inside it.
      expect(() => assertScratchOutsidePool('pool/out', 'pool/outside'),
          returnsNormally);
    });
  });

  group('7 — the arm table', () {
    test('A1: three arms, and every bucket belongs to exactly one', () {
      expect(kArmBuckets.keys.toList()..sort(),
          ['6x6-all', '9x9-easy', '9x9-mh']);
      final all = kArmBuckets.values.expand((b) => b).toList();
      expect(all.toSet(), hasLength(all.length),
          reason: 'a bucket claimed by two arms would make selection ambiguous');
      // The six pool buckets, no more and no less.
      expect(all.toSet(), hasLength(6));
    });
  });
}
