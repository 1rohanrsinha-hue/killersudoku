import 'dart:convert';

import 'grid_config.dart';
import 'killer_puzzle.dart';
import 'kpz1.dart';
import 'seen_state_store.dart';
import 'tier_table.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE POOL LOADER (docs/STEP8_POOL_LOADER.md).
//
// Serves puzzles from the bundled pool: next-unseen, then LRS on exhaustion.
// The tests in pool_loader_test.dart were written FIRST, against an
// UnimplementedError skeleton, and this body was written to satisfy them.
//
// ── WHAT THIS IMPLEMENTATION HONOURS ───────────────────────────────────────
//
// ⛔ IDS ARE READ FROM RECORDS, NEVER SYNTHESIZED. `count` is `puzzles.length`,
// NOT `maxIndex + 1` — PG1 states that gaps in `i` are legal and expected, and
// every listed pack in the pool built to date happens to be contiguous, so an
// implementation that builds ids as `formatPuzzleId(packId, k) for k in
// 0..count-1` PASSES ON TODAY'S DATA and shifts every id past the first
// ever-filtered record. That is the i-as-offset trap one level above where PG1
// warns about it. `_buildIndex` reads `record['id']` and nothing else.
//
// ⛔ THE MANIFEST IS THE POOL — NEVER DIRECTORY-SCAN. Unlisted pack files are
// PG3 reserve and are never opened: the only `readPack` calls are for a
// manifest entry's `file`.
//
// ⛔ NO ID PARSING. The id is opaque; `formatPuzzleId` is the one definition.
// Ordering is `List<String>.sort()` — lexicographic `String.compareTo` on the
// RAW string, never numeric on parsed parts. The tier and geometry filters read
// the MANIFEST'S OWN FIELDS, never the id.
//
// ⛔ NO `dart:io`. Packs arrive through an injected [PackSource]; the app
// supplies the Flutter asset bundle and tests supply an in-memory map.
//
// ⛔ NEITHER HASH IS READ. `h` and `fileHash` are build-time artefacts — a
// content-drift tripwire and an arrival-integrity check. Neither is ever what
// the client keys seen-state on, and this loader does not consult either.
// ═══════════════════════════════════════════════════════════════════════════

/// Where pack bytes come from.
///
/// ⚠️ ASYNC BY NECESSITY, NOT BY TASTE. Phase 3's implementation reads the
/// Flutter asset bundle, whose `loadString` returns a `Future`; a synchronous
/// interface here would be unimplementable against the real source and would
/// have to be redesigned at exactly the point it was first used for real.
abstract class PackSource {
  /// The manifest JSON text.
  Future<String> readManifest();

  /// The pack JSON text at [file], as named by a manifest entry's `file` field.
  Future<String> readPack(String file);
}

/// A puzzle and the id it was served under.
///
/// The id is returned because the caller needs it: it is the LRS key the save
/// state records, and it cannot be recovered from the [KillerPuzzle], which
/// carries no identity of its own.
class ServedPuzzle {
  const ServedPuzzle({required this.id, required this.puzzle});

  final String id;
  final KillerPuzzle puzzle;
}

/// Where a record lives: which pack file, and its position in that file's
/// `puzzles` array.
///
/// ⛔ THE POSITION IS A LOCATOR, NEVER AN IDENTITY. It is used only to fetch
/// the record again; the id came from the record's own `id` field and the two
/// are asserted to agree at fetch time. Nothing here infers an id from a
/// position — that is the corruption the whole id scheme exists to prevent.
class _RecordRef {
  const _RecordRef(this.file, this.position);

  final String file;
  final int position;
}

/// One tier's resident index: its ids, and where each record lives.
///
/// ⛔ THE KPZ1 BYTES ARE NOT HELD HERE, AND THAT IS THE POINT. Serving needs
/// the id list plus ONE decoded puzzle, never the tier's decoded set — so the
/// largest bucket's decode cost is never paid at all.
class _TierIndex {
  const _TierIndex(this.ids, this.locator);

  /// Ascending lexicographic — the one ordering rule, used for both
  /// next-unseen "first" and the LRS tiebreak.
  final List<String> ids;
  final Map<String, _RecordRef> locator;
}

/// Serves puzzles from the bundled pool: next-unseen, then LRS on exhaustion.
class PoolLoader {
  PoolLoader({required PackSource source, required SeenStateStore seen})
      : _source = source,
        _seen = seen;

  final PackSource _source;
  final SeenStateStore _seen;

  /// One tier's index, built on first use of that tier and kept thereafter.
  final Map<String, _TierIndex> _indexes = <String, _TierIndex>{};

  /// The manifest's `packs` list, parsed ONCE and held for this loader's life.
  ///
  /// ⚠️ MEMOISED ON FIRST TIER BUILD, NOT READ AT CONSTRUCTION — and that is
  /// forced, not a preference. The constructor is synchronous and
  /// `PackSource.readManifest()` is a `Future` by necessity (the app reads the
  /// Flutter asset bundle), so "eager at construction" was never implementable
  /// without an async `init()` every caller would have to remember. This holds
  /// the same residency the design intends — one parse per loader, not one per
  /// tier — without adding a construction step. See docs/STEP8_POOL_LOADER.md
  /// Component 3.
  List<dynamic>? _packEntries;

  static const Kpz1 _kpz1 = Kpz1();

  /// The next puzzle for [tier] at [config], stamped as served at [now].
  ///
  /// Normal path is the first UNSEEN id in the tier. On exhaustion — every
  /// puzzle in the tier seen — the least-recently-served one is returned and
  /// re-stamped, so the gap before a repeat is maximal by construction. Never a
  /// fixed-order reset, never a hard stop.
  ///
  /// ⚠️ The server top-up rung sits between those two, and is phase 3. Because
  /// a top-up is just another pack appended to the manifest (PG1's Model Y),
  /// wiring it later adds no branch here.
  Future<ServedPuzzle> serve({
    required GridConfig config,
    required Difficulty tier,
    required DateTime now,
  }) async {
    final index = await _indexFor(config, tier);
    if (index.ids.isEmpty) {
      throw StateError(
        'no puzzles listed for ${config.size}x${config.size} ${tier.name} — '
        'the manifest lists no pack for that (geometry, tier)',
      );
    }

    final id = _select(index);
    final puzzle = await _decode(index, id);
    _seen.stamp(id, now);
    return ServedPuzzle(id: id, puzzle: puzzle);
  }

  /// Which `(geometry, tier)` pairs the manifest lists packs for.
  ///
  /// ⛔ THE SELECTION SCREEN'S GUARD, DERIVED RATHER THAN DECLARED. [serve]
  /// throws `StateError` for a `(geometry, tier)` no pack is listed for, and
  /// `Difficulty` carries `beginner` and `expert` this pool cannot serve. A
  /// hand-maintained tier list is correct only until the pool changes; this
  /// cannot be wrong about the pool because it IS the pool.
  ///
  /// ⭐ IT OPENS NO PACK FILE — the manifest answers it alone. Probing instead
  /// by calling [serve] and catching would build a FULL TIER INDEX per probe,
  /// up to 81 asset files for 6x6-hard, which is why this is an API and not a
  /// try/catch. The result is deliberately NOT memoised: the expensive half is
  /// already held by [_packEntries], and a second memo would be a second thing
  /// to invalidate when a top-up appends to the manifest.
  ///
  /// ⚠️ AN UNRECOGNISED TIER NAME IS SKIPPED, SILENTLY AND ON PURPOSE. The
  /// manifest is appendable, so a future pack may carry a tier this client's
  /// `Difficulty` cannot name — and a tier it cannot NAME is one it cannot
  /// SERVE, since [serve] takes a `Difficulty` and there is no value to pass.
  /// Excluding it is the correct answer, not an error; throwing would let one
  /// unknown pack leave an older client unable to list ANY bucket. No log and
  /// no assert: `engine/lib` has no logging seam, and an assert would crash on
  /// data this contract calls legal. The drift surfaces in the SUITE instead.
  ///
  /// ⛔ A STRUCTURALLY WRONG ENTRY STILL THROWS. The line is UNRECOGNISED, not
  /// MALFORMED — skipping a malformed entry would hide a corrupt manifest
  /// behind a shorter list.
  Future<Map<GridConfig, Set<Difficulty>>> availableBuckets() async {
    final entries = await _manifestEntries();

    // ⛔ LOCAL, THEREFORE PRIVATE TO THIS METHOD BY CONSTRUCTION — a local
    // cannot be exported, so the string -> Difficulty direction cannot become
    // a second definition until a second caller earns one. It is also NOT a
    // field: the only memo on this loader stays `_packEntries`.
    final byName = <String, Difficulty>{
      for (final difficulty in Difficulty.values) difficulty.name: difficulty,
    };

    final buckets = <GridConfig, Set<Difficulty>>{};

    for (final raw in entries) {
      final entry = _asMap(raw, 'manifest pack entry');

      // ── MALFORMED: the wrong TYPE, and it THROWS. Read-then-`is!`-then-
      // throw, the idiom _buildIndex uses for `file` and _decode for `p`/`s`.
      //
      // ⛔ ONLY `tier`, `boxRows`, `boxCols` ARE READ. Never `packId`, never
      // `file`: a packId LOOKS like it carries `9x9-easy-s…`, and parsing it
      // would be a second definition of the id free to drift from
      // `formatPuzzleId` (F1). The manifest carries geometry as first-class
      // fields, so there is no motive to.
      final tier = entry['tier'];
      if (tier is! String) {
        throw const FormatException('manifest entry: `tier` must be a string');
      }
      final boxRows = entry['boxRows'];
      if (boxRows is! int) {
        throw const FormatException('manifest entry: `boxRows` must be an int');
      }
      final boxCols = entry['boxCols'];
      if (boxCols is! int) {
        throw const FormatException('manifest entry: `boxCols` must be an int');
      }

      // ── UNRECOGNISED: the right type, an unknown NAME, and it SKIPS.
      //
      // ⭐ A NULL-RETURNING LOOKUP, NEVER `Difficulty.values.byName` IN A TRY.
      // `byName` throws `ArgumentError` for an unknown name, so catching it
      // would put a catch around this region — and a catch cannot tell the
      // unknown name it is FOR from anything else thrown inside it. The two
      // outcomes must not collapse, so they are decided by two different
      // mechanisms: a TYPE TEST that throws, then a MAP LOOKUP that returns
      // null. Nothing here catches anything.
      //
      // ⚠️ AND THE TYPE CHECKS RUN FIRST, WHICH IS LOAD-BEARING RATHER THAN
      // TIDY: an entry with an unnameable tier AND a malformed box dimension
      // still throws. Skipping before validating would let a corrupt entry
      // hide behind an unknown tier name.
      final difficulty = byName[tier];
      if (difficulty == null) continue;

      // ⭐ GEOMETRY IS CONSTRUCTED HERE, IN THE ENGINE, from the manifest's own
      // ints (invariant #4). Returning raw ints would push box-shape
      // arithmetic into widget code, where it can be wrong silently for
      // exactly one grid size. The region lists are `late final` and take no
      // part in equality, so a config per entry is two int fields.
      (buckets[GridConfig(boxRows, boxCols)] ??= <Difficulty>{})
          .add(difficulty);
    }

    return buckets;
  }

  /// Next-unseen, else least-recently-served.
  String _select(_TierIndex index) {
    // `ids` is ascending, so the first unseen one IS the lexicographically
    // smallest unseen one.
    for (final id in index.ids) {
      if (_seen.lastServedAt(id) == null) return id;
    }

    // ── Exhausted: LRS. ──
    // ⭐ THE TIEBREAK FALLS OUT OF THE ITERATION ORDER, and deliberately so.
    // `ids` is ascending and the comparison is STRICTLY earlier, so among
    // equal-minimum timestamps the first — lexicographically smallest — id is
    // kept. Same-millisecond ties are real, and this makes the winner
    // independent of map or file iteration order.
    var best = index.ids.first;
    var bestAt = _seen.lastServedAt(best)!;
    for (final id in index.ids) {
      final servedAt = _seen.lastServedAt(id)!;
      if (servedAt.isBefore(bestAt)) {
        best = id;
        bestAt = servedAt;
      }
    }
    return best;
  }

  /// The tier's index, built on first use from the manifest's listed packs.
  Future<_TierIndex> _indexFor(GridConfig config, Difficulty tier) async {
    final key = '${config.boxRows}x${config.boxCols}-${tier.name}';
    final cached = _indexes[key];
    if (cached != null) return cached;

    final built = await _buildIndex(config, tier);
    _indexes[key] = built;
    return built;
  }

  /// The manifest's `packs` entries, read and parsed at most once per loader.
  ///
  /// ⛔ THE `packs`-SHAPE CHECK LIVES HERE SO FIRST-CALL BEHAVIOUR IS
  /// UNCHANGED: a malformed manifest still throws `FormatException` on the
  /// first tier build, exactly as it did when the parse sat inline. Nothing is
  /// cached on the throwing path — `_packEntries` stays null — so a retry
  /// re-reads rather than serving a half-built cache.
  Future<List<dynamic>> _manifestEntries() async {
    final cached = _packEntries;
    if (cached != null) return cached;

    final manifest = _asMap(jsonDecode(await _source.readManifest()),
        'manifest');
    final entries = manifest['packs'];
    if (entries is! List) {
      throw const FormatException('manifest: `packs` must be a list');
    }
    return _packEntries = entries;
  }

  Future<_TierIndex> _buildIndex(GridConfig config, Difficulty tier) async {
    final entries = await _manifestEntries();

    final ids = <String>[];
    final locator = <String, _RecordRef>{};

    for (final raw in entries) {
      final entry = _asMap(raw, 'manifest pack entry');
      // ⛔ The MANIFEST'S OWN FIELDS drive both filters. The `9x9` inside a
      // packId is a label and must never be parsed for geometry (invariant #4).
      if (entry['tier'] != tier.name) continue;
      if (entry['boxRows'] != config.boxRows ||
          entry['boxCols'] != config.boxCols) {
        continue;
      }

      final file = entry['file'];
      if (file is! String) {
        throw const FormatException('manifest entry: `file` must be a string');
      }

      final pack = _asMap(jsonDecode(await _source.readPack(file)), 'pack');
      final records = pack['puzzles'];
      if (records is! List) {
        throw FormatException('$file: `puzzles` must be a list');
      }

      for (var position = 0; position < records.length; position++) {
        final record = _asMap(records[position], '$file record $position');
        // ⛔ READ FROM THE RECORD. Never `formatPuzzleId(packId, position)`,
        // and never derived from `count` — see the header.
        final id = record['id'];
        if (id is! String) {
          throw FormatException('$file record $position: `id` must be a string');
        }
        if (locator.containsKey(id)) {
          // Global id uniqueness is the LRS key's foundational requirement.
          throw FormatException('duplicate puzzle id across the pool: $id');
        }
        ids.add(id);
        locator[id] = _RecordRef(file, position);
      }
    }

    // The one ordering rule: lexicographic on the raw id string.
    ids.sort();
    return _TierIndex(ids, locator);
  }

  /// Decodes exactly the one selected record.
  Future<KillerPuzzle> _decode(_TierIndex index, String id) async {
    final ref = index.locator[id]!;
    final pack = _asMap(jsonDecode(await _source.readPack(ref.file)), 'pack');
    final records = pack['puzzles'] as List<dynamic>;
    final record = _asMap(records[ref.position], '${ref.file} record');

    // ⭐ THE LOCATOR IS CHECKED AGAINST THE IDENTITY IT CLAIMS TO POINT AT.
    // A position that no longer holds the record it was indexed from is
    // precisely the position-as-identity failure mode, so it fails loud rather
    // than serving the wrong puzzle under the right id.
    if (record['id'] != id) {
      throw FormatException(
        '${ref.file} position ${ref.position} holds `${record['id']}`, '
        'not `$id` — the locator and the record disagree',
      );
    }

    final p = record['p'];
    if (p is! String) {
      throw FormatException('$id: `p` must be a base64 string');
    }
    final s = record['s'];
    if (s is! String) {
      throw FormatException('$id: `s` must be a base64 string');
    }

    // ⛔ `s` IS REQUIRED, NOT OPTIONAL, AND THE GUARD ABOVE COVERS BOTH ABSENT
    // AND WRONG-TYPE (a missing key reads as null, which is not a String).
    // PG1's settled decision 3 stores the solution on every record precisely so
    // completion-detection and check-my-grid need not solve on load, and every
    // shipped record carries one — PG4 check 2 validated them element-wise. So
    // a record without a readable `s` is a CORRUPT PACK, not a servable puzzle,
    // and admitting it as a solution-less puzzle would push a null branch into
    // every consumer forever for a case the artifact cannot produce.
    //
    // ⚠️ THE ORDER IS FORCED: `p` MUST be decoded before `s` can be unpacked,
    // because the nibble run's length is only meaningful against a GridConfig
    // and the record carries no geometry of its own — the pack header does, but
    // the puzzle's own config is the one the solution must agree with.
    //
    // Every failure on this path is a FormatException and NONE is an assert
    // (the engine's deserialization rule): the two guards above throw directly,
    // `base64.decode` throws on an undecodable string, and `unpackCells` throws
    // on a wrong-length run, an out-of-range nibble, an empty cell under
    // `allowEmpty: false`, or non-zero odd-N padding. Nothing is wrapped or
    // translated.
    final puzzle = _kpz1.decode(base64.decode(p));
    final solution = _kpz1.unpackCells(
      base64.decode(s),
      puzzle.config,
      allowEmpty: false,
    );
    return puzzle.copyWith(solution: solution);
  }

  static Map<String, dynamic> _asMap(Object? value, String what) {
    if (value is! Map<String, dynamic>) {
      throw FormatException('$what: expected a JSON object');
    }
    return value;
  }
}
