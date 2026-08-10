import 'dart:convert';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

import 'pack_fixture.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE POOL LOADER — next-unseen, then LRS (docs/STEP8_POOL_LOADER.md).
//
// ⚠️ WRITTEN BEFORE THE IMPLEMENTATION, against a skeleton whose `serve` threw
// UnimplementedError — every test below failed for that reason, and only that
// reason, before the body existed. The tests were not written to fit the
// implementation; the implementation was written to satisfy them.
//
// ⭐ THE FIXTURE IS SYNTHETIC AND COMMITTED. `pool/out/` is gitignored, so no
// test may read the real pool. Records are built by encoding a real
// KillerPuzzle through Kpz1().encode(), the same discipline pack_dump_test
// states: a passing test then proves the codec round-trips on data the codec
// itself produced.
//
// ⚠️ EVERY RECORD'S `h` IS DELIBERATE GARBAGE. The content hash is a
// BUILD-TIME drift tripwire; PG1 is explicit that neither hash is ever what the
// client keys seen-state on. A loader that reads `h` fails these tests, which
// is the point — the garbage is a trap, not an oversight.
// ═══════════════════════════════════════════════════════════════════════════

final GridConfig nine = GridConfig(3, 3);
const Kpz1 kpz1 = Kpz1();

/// A pack source over an in-memory map — never a file read.
///
/// ⛔ `engine/lib` contains no `dart:io` and must not gain any: the app reads
/// packs from the Flutter asset bundle. That the tests can drive the loader
/// from a plain Map is the evidence the seam is real.
class MapPackSource implements PackSource {
  MapPackSource({required this.manifest, required this.packs});

  final String manifest;
  final Map<String, String> packs;

  /// Every `readPack` call made, in order — so a test can assert which packs
  /// were opened, and which were NOT.
  final List<String> reads = <String>[];

  /// How many times the manifest was read, mirroring [reads] for packs.
  ///
  /// ⭐ WITHOUT THIS COUNTER THE MEMOISATION IS INVISIBLE. Held-once and
  /// read-per-tier are indistinguishable from the outside: both serve the right
  /// puzzles. Test 9 is the only thing that can see the difference.
  int manifestReads = 0;

  @override
  Future<String> readManifest() async {
    manifestReads++;
    return manifest;
  }

  @override
  Future<String> readPack(String file) async {
    reads.add(file);
    final pack = packs[file];
    if (pack == null) throw StateError('no such pack: $file');
    return pack;
  }
}

/// One pack's JSON, with a record at each index in [indices].
///
/// ⛔ [indices] IS NOT `0..count-1`, AND THAT IS THE POINT. `count` is the
/// number of records; the indices are identities. Passing a gapped list is how
/// test 3 reproduces a post-generation filter.
String packJson({
  required String packId,
  required List<int> indices,
  GridConfig? config,
  String tier = 'easy',
  int genSeed = 1000000000000,
  int givens = 0,
  // ── The `s` knobs (group 10) ───────────────────────────────────────────────
  //
  // ⛔ AN OPTIONAL PARAMETER, NOT A FORKED BUILDER. pack_fixture.dart's header
  // records that seven private `_puzzle` helpers exist across this suite and
  // TWO OF THEM ALREADY DRIFTED — one silently asserting that an INVALID
  // solution passed. A second packJson would be that defect again, one level
  // up, so the corrupt cases are knobs on the one builder every other group
  // already uses.
  //
  /// What to write as each record's `s`. Null (the default) writes the CORRECT
  /// packed solution; any other value is written verbatim.
  Object? solutionOverride,

  /// Omit the `s` key entirely.
  ///
  /// ⚠️ Kept SEPARATE from [solutionOverride] on purpose: the loader's guard
  /// treats absent and present-but-wrong-type identically (a missing key reads
  /// as null, which is not a String), and a fixture that could only express one
  /// of them would leave that equivalence untested rather than asserted.
  bool omitSolution = false,
}) {
  final geometry = config ?? nine;
  final puzzle = boxValidPuzzle(geometry, givens: givens);
  final canonical = kpz1.encode(puzzle);
  final solution = kpz1.packCells(
    puzzle.solution!,
    geometry,
    allowEmpty: false,
  );

  return jsonEncode(<String, dynamic>{
    'formatVersion': 1,
    'packId': packId,
    'boxRows': geometry.boxRows,
    'boxCols': geometry.boxCols,
    'tier': tier,
    'genSeed': genSeed,
    'givens': givens,
    'drawProfile': 'easy',
    'canonicalLayoutVersion': 1,
    'hashAlgorithm': 'sha256-128',
    'generatorVersion': 1,
    'count': indices.length,
    'puzzles': [
      for (final i in indices)
        <String, dynamic>{
          'id': formatPuzzleId(packId, i),
          'i': i,
          'p': base64.encode(canonical),
          if (!omitSolution) 's': solutionOverride ?? base64.encode(solution),
          // Deliberate garbage — see the header note.
          'h': 'AAAAAAAAAAAAAAAAAAAAAA',
          'r': 2,
        },
    ],
  });
}

/// A manifest listing [entries] as `(packId, tier, count)`.
///
/// ── The per-entry knobs (availableBuckets, docs/AVAILABLE_BUCKETS_DESIGN.md
///    step 0) ───────────────────────────────────────────────────────────────
///
/// ⛔ OPTIONAL PARAMETERS, NOT A FORKED BUILDER — [packJson]'s rule above,
/// applied one level up. A second manifest builder would be the drift
/// pack_fixture.dart's header records, at the manifest instead of the record.
///
/// Both maps are keyed by `packId` — unique within a manifest, and already in
/// the caller's tuple. Both default to empty, and with both empty this emits
/// exactly what it emitted before they existed: one [config] geometry across
/// every entry, every field at its PG1 type, in PG1 key order.
String manifestJson(
  List<(String, String, int)> entries, {
  GridConfig? config,

  /// Geometry for INDIVIDUAL entries. An entry whose `packId` is a key here
  /// uses that geometry; every other entry falls through to [config].
  ///
  /// ⭐ AN OVERRIDE MAP, NOT A WIDER TUPLE AND NOT A PARALLEL LIST. Widening
  /// the tuple would break every existing call site; a parallel list would
  /// couple two arguments BY POSITION and let their lengths disagree — the
  /// position-as-identity coupling test 3 in this file exists to reject.
  Map<String, GridConfig> perEntryGeometry = const {},

  /// Raw values written over a computed entry: `packId → {field → value}`.
  ///
  /// The malformed-manifest knob (design §4.1): `{'tier': 42}` writes a
  /// non-String tier, `{'boxRows': 'three'}` a non-int box dimension. Typed
  /// `Object?` and written VERBATIM — [packJson]'s `solutionOverride` idiom.
  ///
  /// ⚠️ PER-ENTRY, AND THAT IS THE POINT. The claim under test is that a
  /// malformed entry THROWS rather than being dropped from the list, so the
  /// fixture must be able to sit one beside a well-formed one.
  ///
  /// ⚠️ NAME A FIELD THE ENTRY ALREADY CARRIES. An existing key is updated in
  /// place, so PG1 key order is preserved; an unrecognised name APPENDS
  /// instead, leaving the real field well-formed — a malformed-entry test then
  /// sees no throw and fails, rather than passing for the wrong reason.
  ///
  /// ⛔ It cannot OMIT a key. Absent-vs-wrong-type parity with [packJson]'s
  /// `omitSolution` wants its own knob, added deliberately by whoever needs it;
  /// §4.1 names only the wrong-type case.
  Map<String, Map<String, Object?>> fieldOverrides = const {},
}) {
  final geometry = config ?? nine;

  // ⚠️ A KEY NAMING NO ENTRY IS A TYPO, AND A SILENT ONE: the override simply
  // never applies, so the fixture builds the DEFAULT manifest under a name that
  // claims otherwise. Asserts are live here — CLAUDE.md's testing rule runs the
  // engine suite under `dart run --enable-asserts`.
  final packIds = {for (final (packId, _, _) in entries) packId};
  assert(
    perEntryGeometry.keys.every(packIds.contains),
    'perEntryGeometry names a packId that is not in entries',
  );
  assert(
    fieldOverrides.keys.every(packIds.contains),
    'fieldOverrides names a packId that is not in entries',
  );

  return jsonEncode(<String, dynamic>{
    'manifestFormatVersion': 1,
    'manifestRevision': 1,
    'minPackFormatVersion': 1,
    'maxPackFormatVersion': 1,
    'packs': [
      for (final (packId, tier, count) in entries)
        <String, dynamic>{
          'packId': packId,
          'tier': tier,
          'boxRows': (perEntryGeometry[packId] ?? geometry).boxRows,
          'boxCols': (perEntryGeometry[packId] ?? geometry).boxCols,
          'count': count,
          'file': 'packs/$packId.json',
          'fileHash': 'AAAAAAAAAAAAAAAAAAAAAA',
        }..addAll(fieldOverrides[packId] ?? const {}),
    ],
  });
}

/// A loader over one easy pack whose records sit at [indices].
(PoolLoader, InMemorySeenStateStore, MapPackSource) loaderOver(
  List<int> indices, {
  String packId = '9x9-easy-s1000000000000',
}) {
  final source = MapPackSource(
    manifest: manifestJson([(packId, 'easy', indices.length)]),
    packs: {'packs/$packId.json': packJson(packId: packId, indices: indices)},
  );
  final seen = InMemorySeenStateStore();
  return (PoolLoader(source: source, seen: seen), seen, source);
}

DateTime at(int minute) => DateTime.utc(2026, 8, 3, 12, minute);

void main() {
  group('1 — next-unseen, empty store', () {
    test('serves the LOWEST id in the tier', () async {
      final (loader, _, _) = loaderOver([0, 1, 2]);

      final served = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(0),
      );

      expect(served.id, '9x9-easy-s1000000000000-000000');
      expect(served.puzzle.cages, isNotEmpty);
    });
  });

  group('2 — next-unseen, partially seen', () {
    test('skips seen ids and serves the first ABSENT one', () async {
      final (loader, seen, _) = loaderOver([0, 1, 2]);
      seen.stamp('9x9-easy-s1000000000000-000000', at(0));
      seen.stamp('9x9-easy-s1000000000000-000001', at(1));

      final served = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(2),
      );

      expect(served.id, '9x9-easy-s1000000000000-000002');
    });

    test('serving STAMPS, so the next call advances', () async {
      final (loader, seen, _) = loaderOver([0, 1, 2]);

      final first = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(0),
      );
      final second = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(1),
      );

      expect(first.id, isNot(second.id));
      expect(seen.lastServedAt(first.id), at(0));
      expect(seen.lastServedAt(second.id), at(1));
    });
  });

  group('3 — ⭐ THE KEYSTONE: gaps in `i` are IDENTIFIERS, not offsets', () {
    // ⛔ THE ONLY TEST HERE THAT FAILS IF IDS ARE SYNTHESIZED FROM `count`.
    // Every listed pack in the pool built to date is contiguous, so a loader
    // building ids as `formatPuzzleId(packId, k) for k in 0..count-1` passes
    // EVERY OTHER TEST IN THIS FILE and ships. It then serves id ...-000002,
    // which does not exist, and never serves ...-000003 or ...-000007, which
    // do — corrupting the client's {puzzleId -> lastServedAt} record silently.
    //
    // ⭐ THIS TEST SHIPS *BECAUSE* THE LIVE POOL IS CONTIGUOUS, NOT DESPITE IT.

    test('count=4 with indices [0,1,3,7] serves exactly those four ids',
        () async {
      final (loader, _, _) = loaderOver([0, 1, 3, 7]);

      final servedIds = <String>[];
      for (int n = 0; n < 4; n++) {
        final s = await loader.serve(
          config: nine,
          tier: Difficulty.easy,
          now: at(n),
        );
        servedIds.add(s.id);
      }

      expect(servedIds, [
        '9x9-easy-s1000000000000-000000',
        '9x9-easy-s1000000000000-000001',
        '9x9-easy-s1000000000000-000003',
        '9x9-easy-s1000000000000-000007',
      ]);
    });

    test('the id at the GAP is never produced, even once the tier recycles',
        () async {
      final (loader, _, _) = loaderOver([0, 1, 3, 7]);

      final servedIds = <String>[];
      // Eight serves over a four-puzzle tier: four unseen, then four LRS.
      for (int n = 0; n < 8; n++) {
        final s = await loader.serve(
          config: nine,
          tier: Difficulty.easy,
          now: at(n),
        );
        servedIds.add(s.id);
      }

      expect(servedIds, isNot(contains('9x9-easy-s1000000000000-000002')));
      expect(servedIds.toSet().length, 4, reason: 'exactly four real puzzles');
    });
  });

  group('4 — LRS on exhaustion', () {
    test('every puzzle seen → the OLDEST-served one comes back', () async {
      final (loader, seen, _) = loaderOver([0, 1, 2]);
      // Deliberately NOT in id order: the oldest is the middle id.
      seen.stamp('9x9-easy-s1000000000000-000000', at(5));
      seen.stamp('9x9-easy-s1000000000000-000001', at(1));
      seen.stamp('9x9-easy-s1000000000000-000002', at(9));

      final served = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(20),
      );

      expect(served.id, '9x9-easy-s1000000000000-000001');
    });

    test('exhaustion NEVER throws and never returns nothing', () async {
      final (loader, _, _) = loaderOver([0]);

      // One puzzle, served repeatedly: the tier must keep serving forever.
      for (int n = 0; n < 5; n++) {
        final s = await loader.serve(
          config: nine,
          tier: Difficulty.easy,
          now: at(n),
        );
        expect(s.id, '9x9-easy-s1000000000000-000000');
      }
    });
  });

  group('5 — LRS tiebreak is deterministic', () {
    test('equal timestamps → lexicographically smallest id', () async {
      final (loader, seen, _) = loaderOver([0, 1, 2]);
      for (final i in [0, 1, 2]) {
        seen.stamp(formatPuzzleId('9x9-easy-s1000000000000', i), at(3));
      }

      final served = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(10),
      );

      expect(served.id, '9x9-easy-s1000000000000-000000');
    });

    test('the tiebreak is STABLE across repeated independent runs', () async {
      // ⚠️ Same-millisecond ties are real, so the winner must not depend on
      // map or file iteration order.
      final winners = <String>{};
      for (int run = 0; run < 5; run++) {
        final (loader, seen, _) = loaderOver([0, 1, 2]);
        for (final i in [0, 1, 2]) {
          seen.stamp(formatPuzzleId('9x9-easy-s1000000000000', i), at(3));
        }
        final s = await loader.serve(
          config: nine,
          tier: Difficulty.easy,
          now: at(10),
        );
        winners.add(s.id);
      }

      expect(winners.length, 1, reason: 'one winner across all runs: $winners');
    });
  });

  group('6 — LRS re-stamps', () {
    test('the same puzzle is not returned twice running', () async {
      final (loader, _, _) = loaderOver([0, 1, 2]);

      // Exhaust the tier.
      for (int n = 0; n < 3; n++) {
        await loader.serve(config: nine, tier: Difficulty.easy, now: at(n));
      }

      final a = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(10),
      );
      final b = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(11),
      );

      // Without the re-stamp, `a` would still hold the minimum timestamp and
      // would be selected again immediately.
      expect(a.id, isNot(b.id));
    });
  });

  group('7 — the MANIFEST is the pool, not the directory', () {
    test('a pack present in the source but UNLISTED is never served', () async {
      const listed = '9x9-easy-s2000000000000';
      // ⚠️ The unlisted pack's ids sort FIRST lexicographically, so a loader
      // that scanned the source map would serve it before the listed one.
      const unlisted = '9x9-easy-s1000000000000';

      final source = MapPackSource(
        manifest: manifestJson([(listed, 'easy', 2)]),
        packs: {
          'packs/$listed.json': packJson(packId: listed, indices: [0, 1]),
          'packs/$unlisted.json': packJson(packId: unlisted, indices: [0, 1]),
        },
      );
      final loader = PoolLoader(
        source: source,
        seen: InMemorySeenStateStore(),
      );

      final served = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(0),
      );

      expect(served.id, startsWith(listed));
      expect(source.reads, isNot(contains('packs/$unlisted.json')),
          reason: 'the unlisted pack must never even be OPENED');
    });
  });

  group('8 — verify by absence: the loader never PARSES an id', () {
    // ── STRUCTURAL, and distinct from test 3. Test 3 catches ids being
    // SYNTHESIZED; this catches them being DECOMPOSED. The source of truth is
    // the grep set, exactly as killer_generator_test's containment group does
    // it; this test pins the behaviour that grep set exists to protect, so the
    // check does not depend on someone remembering to run it:
    //
    //   grep -n "split\|substring\|RegExp\|indexOf" engine/lib/src/pool_loader.dart
    //       -> no occurrence applied to a puzzle id.
    //
    // THE BEHAVIOURAL PIN: ordering is lexicographic on the RAW id string, and
    // a loader that parsed out `genSeed` and compared it NUMERICALLY would
    // order these two packs the other way round. Seeds 9 and 10 are chosen so
    // the two orderings DISAGREE: "…-s10-000000" < "…-s9-000000" as strings,
    // because '1' < '9', while 9 < 10 as integers.

    test('ordering follows the STRING, not a parsed seed', () async {
      final source = MapPackSource(
        manifest: manifestJson([
          ('9x9-easy-s9', 'easy', 1),
          ('9x9-easy-s10', 'easy', 1),
        ]),
        packs: {
          'packs/9x9-easy-s9.json':
              packJson(packId: '9x9-easy-s9', indices: [0], genSeed: 9),
          'packs/9x9-easy-s10.json':
              packJson(packId: '9x9-easy-s10', indices: [0], genSeed: 10),
        },
      );
      final loader = PoolLoader(
        source: source,
        seen: InMemorySeenStateStore(),
      );

      final served = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(0),
      );

      expect(served.id, '9x9-easy-s10-000000',
          reason: 'lexicographic on the raw id; numeric parsing would pick s9');
    });
  });

  group('9 — the manifest is parsed ONCE per loader, not once per tier', () {
    // ── THE WITNESS FOR THE MEMOISATION. Before this test the loader re-read
    // and re-parsed the manifest inside every _buildIndex — up to six times per
    // instance on the shipped pool — while its own comment claimed the manifest
    // was held. NO OTHER TEST IN THIS FILE CAN SEE THAT: all twelve serve a
    // single (config, tier), so exactly one _buildIndex ever runs and hold-once
    // is indistinguishable from re-read.
    //
    // ⭐ THE COUNT ALONE IS NOT ENOUGH, WHICH IS WHY THIS ASSERTS BOTH HALVES.
    // A loader that read the manifest once and then reused the FIRST tier's
    // entries for every subsequent tier would also report manifestReads == 1 —
    // and would serve the wrong puzzle for the second bucket, or none at all.
    // So the second serve's id is checked too: the held manifest must still
    // drive each tier's index independently.

    test('two tiers on one loader → one manifest read, both served correctly',
        () async {
      const easyPack = '9x9-easy-s1000000000000';
      const mediumPack = '9x9-medium-s1000000000000';
      final source = MapPackSource(
        manifest: manifestJson([
          (easyPack, 'easy', 1),
          (mediumPack, 'medium', 1),
        ]),
        packs: {
          'packs/$easyPack.json':
              packJson(packId: easyPack, indices: [0]),
          'packs/$mediumPack.json':
              packJson(packId: mediumPack, indices: [0], tier: 'medium'),
        },
      );
      final loader = PoolLoader(
        source: source,
        seen: InMemorySeenStateStore(),
      );

      // Two DISTINCT buckets → two _buildIndex calls on the same instance.
      final easy = await loader.serve(
        config: nine,
        tier: Difficulty.easy,
        now: at(0),
      );
      expect(source.manifestReads, 1, reason: 'first build reads it once');

      final medium = await loader.serve(
        config: nine,
        tier: Difficulty.medium,
        now: at(1),
      );

      // (a) the memoisation itself
      expect(source.manifestReads, 1,
          reason: 'the second tier build re-read the manifest');

      // (b) the held manifest still drives BOTH indexes
      expect(easy.id, '$easyPack-000000');
      expect(medium.id, '$mediumPack-000000',
          reason: 'the second bucket resolved from the memoised entries');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 10 — THE RECORD'S `s` IS READ, REQUIRED, AND VALIDATED
  //
  // GAME_SCREEN_DESIGN.md §4.1 sub-calls (i) and (ii). Until G1 the loader read
  // `p` alone and every served puzzle came back with `solution == null`.
  //
  // ⛔ REQUIRED, NOT OPTIONAL. Every shipped record carries an `s` (PG4 check 2
  // validated them element-wise), so a record without a readable one is a
  // corrupt pack rather than a servable puzzle — and admitting it would push a
  // null branch into every consumer forever for a case the artifact cannot
  // produce. The screen's mistake channel and hint depend on the serve path
  // guaranteeing non-null.
  //
  // ⚠️ `KillerPuzzle.solution` STAYS NULLABLE ON THE TYPE, and nothing here
  // says otherwise: the generator legitimately produces puzzles without one.
  // What these tests pin is the guarantee on the SERVE path.
  // ═════════════════════════════════════════════════════════════════════════

  group('10 — the record\'s `s` is read, required, and validated', () {
    const packId = '9x9-easy-s1000000000000';

    PoolLoader loaderWith({Object? solutionOverride, bool omitSolution = false}) {
      return PoolLoader(
        source: MapPackSource(
          manifest: manifestJson([(packId, 'easy', 1)]),
          packs: {
            'packs/$packId.json': packJson(
              packId: packId,
              indices: const [0],
              solutionOverride: solutionOverride,
              omitSolution: omitSolution,
            ),
          },
        ),
        seen: InMemorySeenStateStore(),
      );
    }

    Future<KillerPuzzle> serveOne(PoolLoader loader) async =>
        (await loader.serve(config: nine, tier: Difficulty.easy, now: at(0)))
            .puzzle;

    /// The bytes the fixture writes into `s`, so a test can corrupt them.
    List<int> packedSolution() =>
        kpz1.packCells(boxValidPuzzle(nine).solution!, nine, allowEmpty: false);

    test('a valid `s` comes back as the puzzle\'s solution, CELL FOR CELL',
        () async {
      final puzzle = await serveOne(loaderWith());
      final solution = puzzle.solution;

      expect(solution, isNotNull, reason: 'the loader must populate it');
      expect(solution!.isComplete, isTrue);

      // ⭐ ELEMENT-WISE, NOT MERELY NON-NULL — and that is the point of this
      // assertion rather than a stronger-sounding restatement of the one above.
      // A non-null check passes an implementation that unpacked the wrong run
      // of bytes: the canonical blob's own board is the right SHAPE and the
      // wrong CONTENT, and at `givens: 0` it is entirely empty. Only comparing
      // values catches that.
      final expected = boxValidPuzzle(nine).solution!;
      for (var r = 0; r < nine.size; r++) {
        for (var c = 0; c < nine.size; c++) {
          expect(solution.valueAt(r, c), expected.valueAt(r, c),
              reason: 'cell ($r, $c)');
        }
      }
    });

    test('the served BOARD is still the puzzle, not the solution', () async {
      // The companion to the test above: proving the solution arrived is worth
      // nothing if it arrived by overwriting the board the player must solve.
      final puzzle = await serveOne(loaderWith());
      expect(puzzle.board.isComplete, isFalse);
    });

    test('an ABSENT `s` throws FormatException — never a solution-less puzzle',
        () async {
      await expectLater(
        serveOne(loaderWith(omitSolution: true)),
        throwsFormatException,
      );
    });

    test('a NON-STRING `s` throws FormatException', () async {
      await expectLater(
        serveOne(loaderWith(solutionOverride: 42)),
        throwsFormatException,
      );
    });

    test('an UNDECODABLE `s` throws FormatException — base64.decode\'s own',
        () async {
      // Propagate-don't-wrap: this one is not our guard at all.
      await expectLater(
        serveOne(loaderWith(solutionOverride: 'not base64!!')),
        throwsFormatException,
      );
    });

    test('an `s` of the WRONG LENGTH throws FormatException', () async {
      final packed = packedSolution();
      final short = packed.sublist(0, packed.length - 1);
      await expectLater(
        serveOne(loaderWith(solutionOverride: base64.encode(short))),
        throwsFormatException,
      );
    });

    test('an `s` holding an EMPTY cell throws — allowEmpty is false', () async {
      // Zeroing the first HIGH nibble empties cell (0, 0). A solution with a
      // hole in it is exactly what `allowEmpty: false` exists to reject, and it
      // is the corruption that would otherwise reach the screen as a cell whose
      // "correct" value is 0 — every entry there a mistake.
      final packed = packedSolution();
      final holed = packed.sublist(0)..[0] = packed[0] & 0x0F;
      await expectLater(
        serveOne(loaderWith(solutionOverride: base64.encode(holed))),
        throwsFormatException,
      );
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // 11 — availableBuckets: WHICH (geometry, tier) PAIRS THE POOL CAN SERVE
  //
  // docs/AVAILABLE_BUCKETS_DESIGN.md, tests T1–T8. Written BEFORE the method,
  // against a skeleton that threw UnimplementedError — every case below failed
  // for that reason, and only that reason, before the body existed.
  //
  // ⛔ WHY THE GUARD IS DERIVED, NOT DECLARED. `serve` throws StateError for a
  // (geometry, tier) the manifest lists no pack for, and `Difficulty` carries
  // `beginner` and `expert` the pool cannot serve. A hand-maintained tier list
  // in the selection screen is correct only until the pool changes; a derived
  // one cannot be wrong about the pool because it IS the pool.
  //
  // ⭐ EVERY CASE BUT T7/T8 RESOLVES WITH NO PACK FILE PRESENT AT ALL. The
  // helper hands MapPackSource an EMPTY `packs` map, whose own `readPack`
  // throws StateError for any file — so a method that opened one fails loudly,
  // structurally, in every case. No throwing fake was added; that is the
  // existing MapPackSource doing what it already did.
  // ═════════════════════════════════════════════════════════════════════════

  group('11 — availableBuckets: the pool\'s bucket inventory', () {
    // 6×6. GROUP-LOCAL because only this group needs it; `nine` is file-level
    // because every group does. Same split group 10 makes with its `packId`.
    final GridConfig six = GridConfig(2, 3);

    /// A loader over [manifest] with NO pack files at all.
    (PoolLoader, MapPackSource) loaderOverManifest(String manifest) {
      final source = MapPackSource(manifest: manifest, packs: const {});
      return (
        PoolLoader(source: source, seen: InMemorySeenStateStore()),
        source,
      );
    }

    test('T1 — an empty manifest yields an EMPTY map', () async {
      final (loader, _) = loaderOverManifest(manifestJson(const []));

      expect(await loader.availableBuckets(), isEmpty);
    });

    test('T2 — a single bucket yields ONE key carrying ONE tier', () async {
      final (loader, _) = loaderOverManifest(
        manifestJson([('9x9-easy-s1', 'easy', 5)]),
      );

      final buckets = await loader.availableBuckets();

      expect(buckets.keys.toSet(), {nine});
      expect(buckets[nine], {Difficulty.easy});
    });

    test('T3 — tiers under ONE geometry collapse to one key', () async {
      // ⭐ TWO `easy` PACKS, DELIBERATELY. Under Model Y a tier's pool is MANY
      // packs, so the Set in the return type is doing real work: the second
      // easy pack must not produce a second anything.
      final (loader, _) = loaderOverManifest(
        manifestJson([
          ('9x9-easy-s1', 'easy', 5),
          ('9x9-easy-s2', 'easy', 5),
          ('9x9-medium-s1', 'medium', 5),
          ('9x9-hard-s1', 'hard', 5),
        ]),
      );

      final buckets = await loader.availableBuckets();

      expect(buckets.keys.toSet(), {nine});
      expect(
        buckets[nine],
        {Difficulty.easy, Difficulty.medium, Difficulty.hard},
      );
    });

    test('T4 — ⭐ multiple geometries yield multiple KEYS', () async {
      // ── THE CENTRAL CASE. The return type is a Map KEYED BY GEOMETRY and
      // this is the only case that exercises the key at all.
      //
      // ⭐ THE TIER SETS DIFFER PER GEOMETRY ON PURPOSE. Symmetric sets would
      // pass even if the method pooled every tier under every key — which is
      // exactly the bug a Map is chosen to make impossible.
      final (loader, _) = loaderOverManifest(
        manifestJson(
          [
            ('9x9-easy-s1', 'easy', 5),
            ('6x6-medium-s1', 'medium', 5),
            ('6x6-hard-s1', 'hard', 5),
          ],
          perEntryGeometry: {'6x6-medium-s1': six, '6x6-hard-s1': six},
        ),
      );

      final buckets = await loader.availableBuckets();

      // ⚠️ EXACT SET EQUALITY, NEVER containsAll. A superset assertion passes
      // when a seventh bucket appears, and a seventh bucket is precisely the
      // event the selection screen needs to be told about.
      expect(buckets.keys.toSet(), {nine, six});
      expect(buckets[nine], {Difficulty.easy});
      expect(buckets[six], {Difficulty.medium, Difficulty.hard});
    });

    test('T5 — an unrecognised but WELL-FORMED tier is SKIPPED, not thrown',
        () async {
      // §4.1. The manifest is appendable, so a future pack can carry a tier
      // this client's `Difficulty` cannot name. A tier it cannot NAME is one it
      // cannot SERVE — `serve` takes a Difficulty and there is no value to pass
      // — so excluding it is the correct answer, not an error. Throwing would
      // let one unknown pack leave an older client unable to list ANY bucket.
      final (loader, _) = loaderOverManifest(
        manifestJson([
          ('9x9-easy-s1', 'easy', 5),
          ('9x9-legendary-s1', 'legendary', 5),
        ]),
      );

      final buckets = await loader.availableBuckets();

      expect(buckets.keys.toSet(), {nine});
      expect(buckets[nine], {Difficulty.easy},
          reason: 'the unnameable tier is dropped and `easy` survives it');
    });

    test('T6 — a MALFORMED entry throws FormatException, beside a good one',
        () async {
      // ⛔ THE LINE IS "UNRECOGNISED", NOT "MALFORMED" (§4.1). A well-formed
      // string that is not a Difficulty name is skipped (T5); a structurally
      // wrong entry still throws, exactly as _buildIndex would. Skipping it
      // would hide a corrupt manifest behind a SHORTER LIST.
      //
      // ⭐ THE CONTROL IS WHAT MAKES THIS "THROWS" RATHER THAN "DROPS". Each
      // fixture carries a well-formed sibling, and the same manifest WITHOUT
      // the malformed entry demonstrably resolves — so the throw is caused by
      // the malformed entry and by nothing else about the fixture.
      const good = ('9x9-easy-s1', 'easy', 5);
      const bad = '9x9-broken-s1';

      final control = loaderOverManifest(manifestJson([good])).$1;
      expect((await control.availableBuckets())[nine], {Difficulty.easy},
          reason: 'the sibling entry alone resolves — the fixture is sane');

      for (final override in <Map<String, Object?>>[
        {'tier': 42}, //        `tier` not a string
        {'boxRows': 'three'}, // box dimension not an int
        {'boxCols': 3.5}, //    box dimension a JSON number that is not an int
      ]) {
        final (loader, _) = loaderOverManifest(
          manifestJson(
            [good, (bad, 'easy', 5)],
            fieldOverrides: {bad: override},
          ),
        );

        await expectLater(
          loader.availableBuckets(),
          throwsFormatException,
          reason: '$override must throw, not shorten the list',
        );
      }
    });

    test('T7 — NO pack file is opened', () async {
      // §5. availableBuckets reads the manifest and stops. Probing availability
      // by calling `serve` and catching StateError would build a FULL TIER
      // INDEX per probe — up to 81 asset files for 6×6-hard — which is why the
      // guard is an API and not a try/catch.
      //
      // ⭐ THE PACK IS PRESENT AND STILL NOT OPENED. An absent pack would make
      // this pass by accident; group 7 uses the same negative-containment idiom
      // with a real file present, for the same reason.
      const packId = '9x9-easy-s1';
      final source = MapPackSource(
        manifest: manifestJson([(packId, 'easy', 1)]),
        packs: {'packs/$packId.json': packJson(packId: packId, indices: [0])},
      );
      final loader = PoolLoader(source: source, seen: InMemorySeenStateStore());

      await loader.availableBuckets();

      expect(source.reads, isEmpty,
          reason: 'the manifest alone answers this question');
    });

    test('T8 — the manifest is read ONCE, and the memo is SHARED with serve',
        () async {
      // §5. It must reach the manifest through _manifestEntries(), never
      // _source.readManifest() directly — the direct call reintroduces the
      // re-read the manifest-held-once fix removed.
      //
      // ⭐ ONE CALL CANNOT SEE THIS. A direct readManifest() also reports 1
      // after a single call; only a SECOND observation separates them. Both are
      // made — a second availableBuckets, and a serve — which together pin that
      // the memo is written by this path AND shared with the other one.
      const packId = '9x9-easy-s1';
      final source = MapPackSource(
        manifest: manifestJson([(packId, 'easy', 1)]),
        packs: {'packs/$packId.json': packJson(packId: packId, indices: [0])},
      );
      final loader = PoolLoader(source: source, seen: InMemorySeenStateStore());

      final first = await loader.availableBuckets();
      expect(source.manifestReads, 1, reason: 'the first call reads it once');

      final second = await loader.availableBuckets();
      expect(source.manifestReads, 1,
          reason: 'the second call reused the memo — still 1');
      expect(second.keys.toSet(), first.keys.toSet());

      await loader.serve(config: nine, tier: Difficulty.easy, now: at(0));
      expect(source.manifestReads, 1,
          reason: 'serve re-read it — availableBuckets bypassed the memo');
    });
  });
}
