import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// A tool imported by relative path, as pg3_pack_test.dart already does — the
// alternative is moving phase E's logic into engine/lib/src/, which would ship
// the pool builder inside the app.
import '../tool/pg3_manifest.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG3 PHASE E — the manifest writer.
//
// Fixtures are hand-built pack files rather than real pipeline output. Several
// cases below — a colliding id, a packId disagreeing with its own geometry, a
// hash collision — CANNOT be produced by a healthy pipeline, and a suite that
// could only use healthy input could not exercise the guards that exist for
// unhealthy input.
//
// ⚠️ THE TEST IMPORTS Kpz1; THE TOOL MUST NOT. Phase E's read path is JSON only
// (see its header). The fixtures need the codec to produce REAL canonical bytes,
// so that a duplicate `h` here is a genuine duplicate rather than a stipulated
// one — which is what makes DUP1 and DUP4 discriminate.
// ═══════════════════════════════════════════════════════════════════════════

final GridConfig six = GridConfig.six();
final GridConfig nine = GridConfig.classic9();
const Kpz1 kpz1 = Kpz1();

const Bucket sixHard = (boxRows: 2, boxCols: 3, tier: Difficulty.hard);
const Bucket nineHard = (boxRows: 3, boxCols: 3, tier: Difficulty.hard);

String _sha256_128(List<int> bytes) =>
    base64Url.encode(sha256.convert(bytes).bytes.sublist(0, 16))
        .replaceAll('=', '');

/// A puzzle whose CANONICAL BYTES differ for every distinct [variant].
///
/// ⚠️ THE VARIANT MUST MOVE THE CANONICAL BYTES, NOT THE SOLUTION. KPZ1 excludes
/// the solution deliberately, so two records differing only in it share an `h` —
/// which is exactly the property pg3_pack_test.dart's F4 pins, and exactly the
/// trap that would make every fixture here look like a duplicate. The variant is
/// therefore spent on the given cell and on two cage sums, all of which are IN
/// the bytes.
///
/// Capacity: totalCells x pairSpan x tripleSpan — 3,240 at 6x6 and 23,085 at
/// 9x9, comfortably above anything this suite asks for.
KillerPuzzle _puzzle(GridConfig config, int variant) {
  final size = config.size;
  final solution = Board.fromList(
    config,
    List<int>.generate(config.totalCells, (i) => (i % size) + 1),
  );

  final board = Board.empty(config);
  final cell = variant % config.totalCells;
  final row = cell ~/ size;
  final col = cell % size;
  board.setValue(row, col, solution.valueAt(row, col));

  const pairMin = 3;
  final pairSpan = (size + size - 1) - pairMin + 1;
  const tripleMin = 6;
  final tripleSpan = (size + size - 1 + size - 2) - tripleMin + 1;
  final rest = variant ~/ config.totalCells;

  final cages = <Cage>[
    Cage(config, [(0, 0), (0, 1)], pairMin + (rest % pairSpan)),
    Cage(config, [(1, 0), (2, 0), (2, 1)],
        tripleMin + ((rest ~/ pairSpan) % tripleSpan)),
  ];

  return KillerPuzzle(
    config: config,
    cages: cages,
    board: board,
    solution: solution,
  );
}

/// One record, per PG1 §(b). [hOverride] exists only to build DUP3's collision.
Map<String, dynamic> _record(
  String id,
  KillerPuzzle puzzle, {
  required int i,
  String? hOverride,
}) {
  final canonical = kpz1.encode(puzzle);
  return <String, dynamic>{
    'id': id,
    'i': i,
    'p': base64.encode(canonical),
    's': base64.encode(
      kpz1.packCells(puzzle.solution!, puzzle.config, allowEmpty: false),
    ),
    'h': hOverride ?? _sha256_128(canonical),
    'r': 5,
  };
}

/// A throwaway `<root>/packs/` pool, plus a variant allocator so every fixture
/// puzzle in a test is distinct unless a test deliberately repeats one.
class _Pool {
  _Pool() : root = Directory.systemTemp.createTempSync('pg3_manifest_test_') {
    Directory('${root.path}/$kPacksDirName').createSync(recursive: true);
  }

  final Directory root;
  int _nextVariant = 0;

  String get packsDir => '${root.path}/$kPacksDirName';
  File get manifestFile => File('${root.path}/$kManifestFileName');

  /// Records for one pack, at variants [variantBase]..+[count].
  List<Map<String, dynamic>> records(
    GridConfig config,
    String packId,
    int count, {
    int? variantBase,
  }) {
    final base = variantBase ?? _take(count);
    return <Map<String, dynamic>>[
      for (int k = 0; k < count; k++)
        _record(formatPuzzleId(packId, k), _puzzle(config, base + k), i: k),
    ];
  }

  int _take(int count) {
    final base = _nextVariant;
    _nextVariant += count;
    return base;
  }

  String writePack({
    required GridConfig config,
    required Difficulty tier,
    required int genSeed,
    int count = 0,
    int? variantBase,
    int formatVersion = kPackFormatVersion,
    String? packIdOverride,
    int? declaredCountOverride,
    List<Map<String, dynamic>>? recordsOverride,
    String? fileName,
    String drawProfile = 'easy',
  }) {
    final packId = packIdOverride ?? formatPackId(config, tier, genSeed);
    final puzzles = recordsOverride ??
        records(config, packId, count, variantBase: variantBase);
    final pack = <String, dynamic>{
      'formatVersion': formatVersion,
      'packId': packId,
      'boxRows': config.boxRows,
      'boxCols': config.boxCols,
      'tier': tier.name,
      'genSeed': genSeed,
      'givens': 0,
      'drawProfile': drawProfile,
      'canonicalLayoutVersion': kCanonicalLayoutVersion,
      'hashAlgorithm': 'sha256-128',
      'generatorVersion': 1,
      'count': declaredCountOverride ?? puzzles.length,
      'puzzles': puzzles,
    };
    final name = fileName ?? '$packId.json';
    writeRaw(name, '${jsonEncode(pack)}\n');
    return name;
  }

  void writeRaw(String fileName, String contents) =>
      File('$packsDir/$fileName').writeAsStringSync(contents);

  /// One pack per scope bucket at [perBucket] records, skipping [except], so a
  /// test can focus on a single bucket without tripping the short-bucket abort
  /// in the other five.
  void stockScope({required int perBucket, Bucket? except}) {
    var seed = 100;
    for (final bucket in kScope) {
      seed++;
      if (bucket == except) continue;
      writePack(
        config: GridConfig(bucket.boxRows, bucket.boxCols),
        tier: bucket.tier,
        genSeed: seed,
        count: perBucket,
      );
    }
  }

  List<ParsedPack> load() => loadPacks(packsDir);

  ManifestOutcome run({int target = kPerBucketTarget, int revision = 1,
          bool force = false}) =>
      runPhaseE(
          root: root.path, target: target, revision: revision, force: force);

  Map<String, dynamic> readManifest() =>
      jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;

  List<Map<String, dynamic>> manifestPacks() => List<Map<String, dynamic>>.from(
      readManifest()['packs'] as List<dynamic>);
}

_Pool _pool() {
  final pool = _Pool();
  addTearDown(() => pool.root.deleteSync(recursive: true));
  return pool;
}

void main() {
  group('SEL — selection, and its key', () {
    test('SEL1: overshoots to the nearest pack boundary, trimming nothing', () {
      final pool = _pool();
      pool.stockScope(perBucket: 100, except: nineHard);
      for (final seed in [901, 902, 903]) {
        pool.writePack(
            config: nine, tier: Difficulty.hard, genSeed: seed, count: 40);
      }

      final outcome = pool.run(target: 100);
      final selection = outcome.selections[nineHard]!;

      // 40 + 40 = 80 is short, so the third pack is taken WHOLE.
      expect(selection.listed.map((p) => p.packId),
          ['9x9-hard-s901', '9x9-hard-s902', '9x9-hard-s903']);
      expect(selection.listedCount, 120);
      expect(selection.overshoot, 20);
      expect(selection.reserve, isEmpty);

      // ⛔ NOT TRIMMED: the third entry ships all 40 of its records, not the 20
      // that would land exactly on target. Trimming would mint `i` gaps for a
      // cosmetic reason.
      final entries = pool
          .manifestPacks()
          .where((e) => e['packId'].toString().startsWith('9x9-hard'));
      expect(entries.map((e) => e['count']), [40, 40, 40]);
    });

    test('SEL2: the key is the BUCKET, not the tier — 6x6 Hard cannot be '
        'satisfied by 9x9 Hard', () {
      // ⭐⭐ THE DISCRIMINATOR OF THIS COMMIT. Every bucket but 6x6 Hard is
      // stocked, and 9x9 Hard is stocked twice over. A tier-keyed implementation
      // sums `hard` across both geometries, sees 200 against a target of 100,
      // and writes a manifest in which 6x6 Hard IS SIMPLY ABSENT — with every
      // count it prints agreeing.
      final pool = _pool();
      pool.stockScope(perBucket: 100, except: sixHard);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 950, count: 100);

      // The tier-keyed view, MEASURED rather than asserted: 0 + 200 >= 100.
      final tally = renderTally(pool.load());
      expect(tally, contains('6x6 hard 0'));
      expect(tally, contains('9x9 hard 200'));

      expect(
        () => pool.run(target: 100),
        throwsA(isA<ManifestAbort>()
            .having((e) => e.message, 'message', contains('6x6 hard'))),
      );
      expect(pool.manifestFile.existsSync(), isFalse);
    });

    test('SEL2 control: with both buckets stocked, each is satisfied on its '
        'own packs', () {
      final pool = _pool();
      pool.stockScope(perBucket: 100);

      final outcome = pool.run(target: 100);
      expect(outcome.selections[sixHard]!.listedCount, 100);
      expect(outcome.selections[nineHard]!.listedCount, 100);
      expect(outcome.selections[sixHard]!.listed.single.packId,
          startsWith('6x6-hard'));
      expect(outcome.selections[nineHard]!.listed.single.packId,
          startsWith('9x9-hard'));
    });

    test('SEL3: deterministic — packId order, and byte-identical on a re-run',
        () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      // File order is deliberately the REVERSE of packId order, so a selection
      // that leaned on directory listing order would be caught.
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 901,
          count: 4,
          fileName: 'zzz.json');
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 902,
          count: 4,
          fileName: 'mmm.json');
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 903,
          count: 4,
          fileName: 'aaa.json');
      expect(pool.load().map((p) => p.packId),
          contains('9x9-hard-s903'),
          reason: 'sanity: all three loaded');

      pool.run(target: 10);
      final first = pool.manifestFile.readAsBytesSync();
      final listedHard = pool
          .manifestPacks()
          .where((e) => e['packId'].toString().startsWith('9x9-hard'))
          .map((e) => e['packId'])
          .toList();
      expect(listedHard, ['9x9-hard-s901', '9x9-hard-s902', '9x9-hard-s903']);

      pool.run(target: 10, force: true);
      expect(pool.manifestFile.readAsBytesSync(), first);
    });

    test('SEL4: a short bucket aborts, names itself, and writes nothing', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 901, count: 3);

      expect(
        () => pool.run(target: 10),
        throwsA(isA<ManifestAbort>()
            .having((e) => e.message, 'message', contains('9x9 hard'))
            .having((e) => e.message, 'message', contains('short by 7'))),
      );
      expect(pool.manifestFile.existsSync(), isFalse);
    });

    test('SEL5: --target makes a small pool sufficient — PG4\'s validation pool',
        () {
      // ⭐ AND THE DEFAULT IS PINNED HERE rather than by building 24,000
      // records: the shipped target is a settled number, not a measured one.
      expect(kPerBucketTarget, 4000);
      expect(kScope, hasLength(6));
      expect(kScope.map((b) => b.tier).toSet(),
          {Difficulty.easy, Difficulty.medium, Difficulty.hard});

      final pool = _pool();
      pool.stockScope(perBucket: 100);
      final outcome = pool.run(target: 100);
      expect(outcome.target, 100);
      for (final bucket in kScope) {
        expect(outcome.selections[bucket]!.listedCount, 100, reason: '$bucket');
      }
    });

    test('SEL6: an out-of-scope tier is RESERVE and reported, never an abort',
        () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.writePack(
          config: nine, tier: Difficulty.beginner, genSeed: 999, count: 5);

      final outcome = pool.run(target: 10);
      const beginner =
          (boxRows: 3, boxCols: 3, tier: Difficulty.beginner);
      final selection = outcome.selections[beginner]!;

      expect(selection.inScope, isFalse);
      expect(selection.listed, isEmpty);
      expect(selection.reserveCount, 5);
      expect(selection.overshoot, 0);
      expect(pool.manifestPacks().map((e) => e['tier']),
          isNot(contains('beginner')));
    });

    test('SEL7: a single oversized pack ships whole', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 901, count: 25);

      final outcome = pool.run(target: 10);
      final selection = outcome.selections[nineHard]!;
      expect(selection.listed, hasLength(1));
      expect(selection.listedCount, 25);
      expect(selection.overshoot, 15);
    });
  });

  group('RES — reserve is negative space', () {
    test('RES1: no reserve FILE is written', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 950, count: 10);

      pool.run(target: 10);
      final names = pool.root
          .listSync()
          .map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last)
          .toSet();
      expect(names, {kManifestFileName, kPacksDirName});
    });

    test('RES2: reserve is exactly (everything on disk) minus (what is listed)',
        () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      for (final seed in [901, 902, 903]) {
        pool.writePack(
            config: nine, tier: Difficulty.hard, genSeed: seed, count: 10);
      }
      pool.writePack(
          config: nine, tier: Difficulty.beginner, genSeed: 999, count: 5);

      final outcome = pool.run(target: 10);

      final onDisk = pool.load().map((p) => p.packId).toSet();
      final listed = <String>{
        for (final s in outcome.selections.values)
          ...s.listed.map((p) => p.packId),
      };
      final reserve = <String>{
        for (final s in outcome.selections.values)
          ...s.reserve.map((p) => p.packId),
      };

      expect(listed.union(reserve), onDisk);
      expect(listed.intersection(reserve), isEmpty);
      expect(reserve,
          {'9x9-hard-s902', '9x9-hard-s903', '9x9-beginner-s999'});
    });

    test('RES3: activating reserve is an APPEND — the earlier selection is a '
        'prefix of the later one', () {
      final pool = _pool();
      pool.stockScope(perBucket: 30, except: nineHard);
      for (final seed in [901, 902, 903]) {
        pool.writePack(
            config: nine, tier: Difficulty.hard, genSeed: seed, count: 10);
      }

      pool.run(target: 10);
      final before = pool
          .manifestPacks()
          .where((e) => e['packId'].toString().startsWith('9x9-hard'))
          .toList();
      expect(before, hasLength(1));

      pool.run(target: 25, revision: 2, force: true);
      final after = pool
          .manifestPacks()
          .where((e) => e['packId'].toString().startsWith('9x9-hard'))
          .toList();
      expect(after, hasLength(3));

      // The previously-listed entry is UNCHANGED, in place — packId, count and
      // fileHash all identical. That is what makes a top-up an append.
      expect(after.first, before.first);
      expect(after.first['fileHash'], before.first['fileHash']);
    });
  });

  group('ID — check 6, across EVERY pack on disk', () {
    test('ID1: a duplicate id in an UNLISTED RESERVE pack aborts', () {
      // ⭐⭐ THE ITEM MOST EASILY UNDER-IMPLEMENTED. A uniqueness check written
      // over the SELECTED packs passes here, and the collision sits latent in
      // reserve until a future top-up appends it — months from the run that
      // produced it, and far from anything that would diagnose it.
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 700, count: 10);
      pool.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 800,
        recordsOverride: pool.records(nine, '9x9-hard-s700', 10),
      );

      // THE CONTROL, run first: the colliding pack is genuinely OUTSIDE the
      // selection, so a manifest-only check would never have looked at it.
      final selection = selectPacks(pool.load(), target: 10)[nineHard]!;
      expect(selection.listed.single.packId, '9x9-hard-s700');
      expect(selection.reserve.single.packId, '9x9-hard-s800');

      expect(
        () => pool.run(target: 10),
        throwsA(isA<ManifestAbort>()
            .having((e) => e.message, 'message', contains('duplicate id'))
            .having((e) => e.message, 'message', contains('9x9-hard-s800'))),
      );
      expect(pool.manifestFile.existsSync(), isFalse);
    });

    test('ID2: a duplicate id between two LISTED packs aborts', () {
      final pool = _pool();
      pool.stockScope(perBucket: 25, except: nineHard);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 700, count: 15);
      pool.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 800,
        recordsOverride: pool.records(nine, '9x9-hard-s700', 15),
      );

      final selection = selectPacks(pool.load(), target: 25)[nineHard]!;
      expect(selection.listed, hasLength(2), reason: 'both are listed');

      expect(() => pool.run(target: 25),
          throwsA(isA<ManifestAbort>()
              .having((e) => e.message, 'message', contains('duplicate id'))));
      expect(pool.manifestFile.existsSync(), isFalse);
    });

    test('ID3: a duplicate id WITHIN one pack aborts', () {
      // A per-pack loop's blind spot: two records under one id in the same file.
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      final rows = pool.records(nine, '9x9-hard-s700', 10);
      rows[7]['id'] = rows[2]['id'];
      pool.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 700,
        recordsOverride: rows,
      );

      expect(() => pool.run(target: 10),
          throwsA(isA<ManifestAbort>()
              .having((e) => e.message, 'message', contains('duplicate id'))));
      expect(pool.manifestFile.existsSync(), isFalse);
    });

    test('ID4: the clean control — and the id count PROVES reserve was '
        'enumerated', () {
      // ⭐ 60 listed + 20 reserve + 5 out-of-scope = 85 ids examined. If the
      // check had run over the selection only it would report 60, so this
      // measures coverage rather than assuming it.
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 950, count: 10);
      pool.writePack(
          config: six, tier: Difficulty.medium, genSeed: 951, count: 10);
      pool.writePack(
          config: nine, tier: Difficulty.beginner, genSeed: 999, count: 5);

      final outcome = pool.run(target: 10);
      expect(outcome.listedRecords, 60);
      expect(outcome.reserveRecords, 25);
      expect(outcome.idsChecked, 85);
      expect(outcome.packsOnDisk, 9);
    });
  });

  group('DUP — check 7, report NEVER fail', () {
    test('DUP1: the same puzzle in two packs is reported, and the manifest is '
        'still written', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 700,
          count: 10,
          variantBase: 0);
      // One record, the SAME puzzle as s700's record 0, under a different id.
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 800,
          count: 1,
          variantBase: 0);

      final outcome = pool.run(target: 10);

      expect(outcome.duplicates, hasLength(1));
      expect(outcome.duplicates.single.kind, DuplicateKind.duplicatePuzzle);
      expect(outcome.duplicates.single.ids,
          containsAll(['9x9-hard-s700-000000', '9x9-hard-s800-000000']));
      expect(pool.manifestFile.existsSync(), isTrue);
    });

    test('DUP2: a duplicate WITHIN one pack is reported', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      final rows = pool.records(nine, '9x9-hard-s700', 10, variantBase: 0);
      rows[7]['p'] = rows[2]['p'];
      rows[7]['h'] = rows[2]['h'];
      pool.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 700,
        recordsOverride: rows,
      );

      final outcome = pool.run(target: 10);
      expect(outcome.duplicates, hasLength(1));
      expect(outcome.duplicates.single.kind, DuplicateKind.duplicatePuzzle);
      expect(pool.manifestFile.existsSync(), isTrue);
    });

    test('DUP3: the same h over DIFFERENT content is a HASH COLLISION, '
        'reported distinctly', () {
      // A real 128-bit collision is unmanufacturable, so the fixture stipulates
      // one. The point is the CLASSIFICATION: two different puzzles under one
      // digest is not the same event as the same puzzle drawn twice, and
      // reporting them identically would bury the extraordinary one.
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      final rows = pool.records(nine, '9x9-hard-s700', 10, variantBase: 0);
      rows[7]['h'] = rows[2]['h'];
      expect(rows[7]['p'], isNot(rows[2]['p']));
      pool.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 700,
        recordsOverride: rows,
      );

      final outcome = pool.run(target: 10);
      expect(outcome.duplicates, hasLength(1));
      expect(outcome.duplicates.single.kind, DuplicateKind.hashCollision);
      expect(pool.manifestFile.existsSync(), isTrue);
    });

    test('DUP4: a clean pool reports ZERO duplicates', () {
      // The control without which DUP1 passes on an always-report bug.
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      final outcome = pool.run(target: 10);
      expect(outcome.duplicates, isEmpty);
    });
  });

  group('FH — fileHash: arrival integrity, DISTINCT from h', () {
    test('FH1: fileHash is sha256-128 over the pack FILE\'s bytes', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.run(target: 10);

      for (final entry in pool.manifestPacks()) {
        final file = File('${pool.root.path}/${entry['file']}');
        expect(entry['fileHash'], _sha256_128(file.readAsBytesSync()));
      }
    });

    test('FH2: the two hashes are NOT collapsed', () {
      // ⭐ A pack can arrive intact and be full of drifted puzzles; a pack of
      // correctly-generated puzzles can arrive truncated. Neither hash
      // substitutes for the other.
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 700,
          count: 10,
          variantBase: 0);

      pool.run(target: 10);
      final before = pool
          .manifestPacks()
          .firstWhere((e) => e['packId'] == '9x9-hard-s700');
      final recordHashesBefore = pool
          .load()
          .map((p) => p.records.map((r) => r.h).toList())
          .toList();

      // A byte change OUTSIDE the records: same puzzles, different file.
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 700,
          count: 10,
          variantBase: 0,
          drawProfile: 'medium');

      pool.run(target: 10, force: true);
      final after = pool
          .manifestPacks()
          .firstWhere((e) => e['packId'] == '9x9-hard-s700');
      final recordHashesAfter = pool
          .load()
          .map((p) => p.records.map((r) => r.h).toList())
          .toList();

      expect(after['fileHash'], isNot(before['fileHash']),
          reason: 'the FILE changed');
      expect(recordHashesAfter, recordHashesBefore,
          reason: 'no PUZZLE changed');
    });

    test('FH2b: changing a puzzle moves BOTH hashes', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 700,
          count: 10,
          variantBase: 0);
      pool.run(target: 10);
      final beforeFile = pool
          .manifestPacks()
          .firstWhere((e) => e['packId'] == '9x9-hard-s700')['fileHash'];
      final beforeRecord = pool
          .load()
          .firstWhere((p) => p.packId == '9x9-hard-s700')
          .records
          .first
          .h;

      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 700,
          count: 10,
          variantBase: 500);
      pool.run(target: 10, force: true);

      expect(
          pool
              .manifestPacks()
              .firstWhere((e) => e['packId'] == '9x9-hard-s700')['fileHash'],
          isNot(beforeFile));
      expect(
          pool
              .load()
              .firstWhere((p) => p.packId == '9x9-hard-s700')
              .records
              .first
              .h,
          isNot(beforeRecord));
    });

    test('FH3: 22 characters, base64url, unpadded', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.run(target: 10);
      for (final entry in pool.manifestPacks()) {
        final hash = entry['fileHash'] as String;
        expect(hash, hasLength(22));
        expect(hash, isNot(contains('=')));
        expect(hash, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
      }
    });
  });

  group('MAN — the manifest document (PG1 §(d))', () {
    test('MAN1: every field present and correct', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.run(target: 10, revision: 3);

      final manifest = pool.readManifest();
      expect(manifest['manifestFormatVersion'], kManifestFormatVersion);
      expect(manifest['manifestRevision'], 3);
      expect(manifest['minPackFormatVersion'], kPackFormatVersion);
      expect(manifest['maxPackFormatVersion'], kPackFormatVersion);
      expect(manifest['packs'], hasLength(6));

      for (final entry in pool.manifestPacks()) {
        expect(entry.keys.toSet(), {
          'packId',
          'tier',
          'boxRows',
          'boxCols',
          'count',
          'file',
          'fileHash',
        });
        expect(entry['count'], 10);
      }

      final sixEasyEntry = pool
          .manifestPacks()
          .firstWhere((e) => e['packId'].toString().startsWith('6x6-easy'));
      expect(sixEasyEntry['tier'], 'easy');
      expect(sixEasyEntry['boxRows'], 2);
      expect(sixEasyEntry['boxCols'], 3);
    });

    test('MAN2: `file` is relative to the manifest and resolves', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.run(target: 10);
      for (final entry in pool.manifestPacks()) {
        expect(entry['file'], '$kPacksDirName/${entry['packId']}.json');
        expect(File('${pool.root.path}/${entry['file']}').existsSync(), isTrue);
      }
    });

    test('MAN3: min/max are derived from the LISTED packs only', () {
      // ⚠️ THE SYNTHETIC v2 PACK IS CONSTRUCTED DIRECTLY, BYPASSING parsePack,
      // AND THAT IS THE POINT: a REAL v2 file is refused at parse (VAL3), so it
      // can never be selected in the first place. The two guards are ordered,
      // not redundant — this one pins the derivation, that one pins eligibility.
      final listed = _synthetic(packId: '9x9-hard-s1', formatVersion: 1);
      final unlisted = _synthetic(packId: '9x9-hard-s2', formatVersion: 2);

      final manifest = buildManifest(<Bucket, BucketSelection>{
        nineHard: BucketSelection(
          bucket: nineHard,
          inScope: true,
          target: 1,
          listed: <ParsedPack>[listed],
          reserve: <ParsedPack>[unlisted],
        ),
      }, revision: 1);

      expect(manifest['minPackFormatVersion'], 1);
      expect(manifest['maxPackFormatVersion'], 1);
      expect((manifest['packs'] as List).single['packId'], '9x9-hard-s1');

      // And the derivation is not simply always 1.
      expect(deriveVersionRange(<ParsedPack>[listed, unlisted]).max, 2);
    });

    test('MAN4: the manifest states the pack\'s real record count', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 901, count: 7);
      pool.run(target: 7);
      expect(
          pool
              .manifestPacks()
              .firstWhere((e) => e['packId'] == '9x9-hard-s901')['count'],
          7);
    });

    test('MAN5: revision defaults to 1, and a rebuild needs --force', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);

      pool.run(target: 10);
      expect(pool.readManifest()['manifestRevision'], 1);
      final untouched = pool.manifestFile.readAsBytesSync();

      // ⛔ Silently regenerating would reset manifestRevision and rewrite
      // entries a top-up is supposed to leave alone.
      expect(() => pool.run(target: 10),
          throwsA(isA<ManifestAbort>()
              .having((e) => e.message, 'message', contains('already exists'))));
      expect(pool.manifestFile.readAsBytesSync(), untouched);

      pool.run(target: 10, revision: 9, force: true);
      expect(pool.readManifest()['manifestRevision'], 9);
    });
  });

  group('VAL — phase E validates exactly what it CONSUMES', () {
    test('VAL1: a packId disagreeing with its own fields aborts', () {
      // ⭐ A COMPARISON, NEVER A PARSE. The pack states geometry, tier and seed;
      // the id is a function of those three. Re-deriving and comparing catches a
      // mangled pack without introducing the id parser this format declines to
      // define — and refuses it rather than resolving it in the label's favour.
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 901,
        count: 10,
        packIdOverride: '6x6-hard-s901',
        fileName: 'mislabelled.json',
      );

      expect(
        () => pool.run(target: 10),
        throwsA(isA<ManifestAbort>()
            .having((e) => e.message, 'message', contains('6x6-hard-s901'))
            .having((e) => e.message, 'message', contains('9x9-hard-s901'))),
      );
      expect(pool.manifestFile.existsSync(), isFalse);
    });

    test('VAL2: a declared count disagreeing with the records aborts', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 901,
          count: 10,
          declaredCountOverride: 99);

      expect(
          () => pool.run(target: 10),
          throwsA(isA<ManifestAbort>()
              .having((e) => e.message, 'message', contains('count 99'))));
      expect(pool.manifestFile.existsSync(), isFalse);
    });

    test('VAL3: an unknown formatVersion aborts AT PARSE, even in reserve', () {
      // ⭐ THE ORDERING IS THE CLAIM. This pack is beyond the target and would
      // never be listed, so a version gate applied at selection would let it sit
      // parsed in reserve. Refusing at parse is what makes it structurally
      // impossible for maxPackFormatVersion to advertise a version the app
      // cannot read.
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.writePack(
          config: nine,
          tier: Difficulty.hard,
          genSeed: 950,
          count: 10,
          formatVersion: kPackFormatVersion + 1);

      expect(
        () => pool.run(target: 10),
        throwsA(isA<ManifestAbort>()
            .having((e) => e.message, 'message', contains('formatVersion'))),
      );
      expect(pool.manifestFile.existsSync(), isFalse);
      // Even --tally refuses it: an unreadable pack makes the loop's arithmetic
      // wrong, so there is no softer path.
      expect(() => pool.load(), throwsA(isA<ManifestAbort>()));
    });

    test('VAL4: malformed input aborts', () {
      for (final entry in <String, String>{
        'not JSON at all': 'this is not json',
        'a JSON array, not an object': '[]',
      }.entries) {
        final pool = _pool();
        pool.stockScope(perBucket: 10);
        pool.writeRaw('broken.json', entry.value);
        expect(() => pool.run(target: 10), throwsA(isA<ManifestAbort>()),
            reason: entry.key);
        expect(pool.manifestFile.existsSync(), isFalse, reason: entry.key);
      }
    });

    test('VAL4b: a missing puzzles array, and a record without an id, abort',
        () {
      final noPuzzles = _pool();
      noPuzzles.stockScope(perBucket: 10);
      noPuzzles.writeRaw(
          'nopuzzles.json',
          jsonEncode(<String, dynamic>{
            'formatVersion': kPackFormatVersion,
            'packId': '9x9-hard-s950',
            'boxRows': 3,
            'boxCols': 3,
            'tier': 'hard',
            'genSeed': 950,
            'count': 0,
          }));
      expect(() => noPuzzles.run(target: 10),
          throwsA(isA<ManifestAbort>()
              .having((e) => e.message, 'message', contains('puzzles'))));

      final noId = _pool();
      noId.stockScope(perBucket: 10, except: nineHard);
      final rows = noId.records(nine, '9x9-hard-s901', 10);
      rows[4].remove('id');
      noId.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 901,
        recordsOverride: rows,
      );
      expect(() => noId.run(target: 10),
          throwsA(isA<ManifestAbort>()
              .having((e) => e.message, 'message', contains('"id"'))));
    });

    test('VAL5: a tier that is not a Difficulty aborts', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      final rows = pool.records(nine, '9x9-legendary-s950', 3);
      pool.writeRaw(
          'legendary.json',
          jsonEncode(<String, dynamic>{
            'formatVersion': kPackFormatVersion,
            'packId': '9x9-legendary-s950',
            'boxRows': 3,
            'boxCols': 3,
            'tier': 'legendary',
            'genSeed': 950,
            'count': rows.length,
            'puzzles': rows,
          }));

      expect(
          () => pool.run(target: 10),
          throwsA(isA<ManifestAbort>()
              .having((e) => e.message, 'message', contains('legendary'))));
    });

    test('VAL6: what phase E does NOT check passes through untouched', () {
      // ⭐ THE SCOPE BOUNDARY, ASSERTED. `i`, `s` and `r` are phase D's
      // write-time assertions and PG4's independent re-derivation. Phase E is an
      // INDEX: re-checking them here would build a second, weaker PG4 whose
      // disagreement with the real one would be its own bug.
      final pool = _pool();
      pool.stockScope(perBucket: 10, except: nineHard);
      final rows = pool.records(nine, '9x9-hard-s901', 10);
      rows[3]['i'] = 99999;
      rows[3]['s'] = 'not even base64 !!';
      rows[3]['r'] = -7;
      pool.writePack(
        config: nine,
        tier: Difficulty.hard,
        genSeed: 901,
        recordsOverride: rows,
      );

      final outcome = pool.run(target: 10);
      expect(outcome.selections[nineHard]!.listedCount, 10);
      expect(pool.manifestFile.existsSync(), isTrue);
    });
  });

  group('TAL — the wave loop\'s input', () {
    test('TAL1: one line per scope bucket, then out-of-scope; RECORDS not packs',
        () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      pool.writePack(
          config: nine, tier: Difficulty.hard, genSeed: 950, count: 7);
      pool.writePack(
          config: nine, tier: Difficulty.beginner, genSeed: 999, count: 5);

      expect(renderTally(pool.load()), <String>[
        '6x6 easy 10',
        '6x6 medium 10',
        '6x6 hard 10',
        '9x9 easy 10',
        '9x9 medium 10',
        // 10 + 7 across two packs: the loop's question is how many PUZZLES the
        // bucket holds, not how many files.
        '9x9 hard 17',
        '9x9 beginner 5',
      ]);
    });

    test('TAL2: shell-parseable — three fields, the third an integer', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      for (final line in renderTally(pool.load())) {
        final fields = line.split(' ');
        expect(fields, hasLength(3), reason: line);
        expect(int.tryParse(fields[2]), isNotNull, reason: line);
        expect(line, isNot(contains('{')), reason: 'no JSON reaches the shell');
      }
    });

    test('TAL3: tally succeeds on a short — and on an empty — pool, and writes '
        'nothing', () {
      final empty = _pool();
      expect(renderTally(empty.load()), <String>[
        '6x6 easy 0',
        '6x6 medium 0',
        '6x6 hard 0',
        '9x9 easy 0',
        '9x9 medium 0',
        '9x9 hard 0',
      ]);
      expect(empty.manifestFile.existsSync(), isFalse);

      final short = _pool();
      short.writePack(
          config: six, tier: Difficulty.easy, genSeed: 101, count: 2);
      expect(renderTally(short.load()), contains('6x6 easy 2'));
      expect(short.manifestFile.existsSync(), isFalse);
    });

    test('TAL4: deterministic line order, and it is kScope order', () {
      final pool = _pool();
      pool.stockScope(perBucket: 10);
      final first = renderTally(pool.load());
      expect(renderTally(pool.load()), first);
      expect(first.take(kScope.length).toList(), <String>[
        for (final bucket in kScope)
          '${bucket.boxRows * bucket.boxCols}x'
              '${bucket.boxRows * bucket.boxCols} ${bucket.tier.name}'
              ' 10',
      ]);
    });
  });
}

/// A [ParsedPack] built directly, so MAN3 can exercise the pure derivation on a
/// version the file reader would refuse.
ParsedPack _synthetic({required String packId, required int formatVersion}) =>
    ParsedPack(
      fileName: '$packId.json',
      packId: packId,
      config: GridConfig(3, 3),
      tier: Difficulty.hard,
      formatVersion: formatVersion,
      genSeed: 1,
      fileHash: 'x' * 22,
      records: <PackIndexRecord>[
        PackIndexRecord(id: '$packId-000000', h: 'y' * 22, p: 'zzzz'),
      ],
    );
