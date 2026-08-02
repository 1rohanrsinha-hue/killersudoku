import 'dart:convert';
import 'dart:io';

import 'package:killer_engine/engine.dart';

// ⭐ ONE DEFINITION, IMPORTED RATHER THAN RE-TYPED. The phase-D guard is
// fail-closed only while the writer and the reader agree on the key, so the
// literal lives in exactly one place and this tool borrows it. A `show` clause
// keeps the rest of phase D (its main, its PackAbort, its pack types) out of
// scope — the dependency is one constant, and it is stated as one constant.
import 'pg3_pack.dart' show kDumpMarkerKey;

// ═══════════════════════════════════════════════════════════════════════════
// PG4 — PACK DUMP. The check-3 seam, and nothing else.
//
// Decodes a deterministic sample of SHIPPED pack records back into
// phase-A-shaped JSONL, so `spike/cpsat/run_hard_yield.py` adjudicates them
// UNCHANGED for a fourth consecutive run.
//
//   dart run --enable-asserts tool/pack_dump.dart \
//     --pool-out ../pool/out --out-dir <scratch> [--per-bucket 100]
//
// ── ⛔ SCOPE — WHAT THIS TOOL DELIBERATELY DOES NOT DO ─────────────────────
//
//   * NO VALIDATION. Checks 1, 2, 5 are `tool/pg4_validate.dart`'s, over the
//     whole pool. This tool decodes a sample and stops.
//   * NO REPLAY, AND NO READING OF SHARD TRAILERS. Check 4's replay params —
//     `--dig-node-budget` and the shard parameters, which live ONLY in
//     gitignored `pool/out/` trailers — belong to the check-4 replay driver
//     that CONSUMES them, not to the dump. A dump has no reason to open a
//     shard directory and does not.
//   * NO WRITING INTO `pool/out/`. Structurally refused below, not merely
//     avoided by convention.
//   * NO REGENERATION. Every puzzle is reconstructed by LOSSLESS DECODE of the
//     bytes that shipped. Check 3's authority is "is THIS SHIPPED PUZZLE
//     unique", and a regenerate-from-seed path would validate the generator
//     rather than the artifact. Per-record regeneration is unavailable anyway:
//     the record carries no `gridIndex`, and PG1's D4 declined the sidecar that
//     would have supplied one, so `regenerate(id)` is SHARD REPLAY (check 4).
//
// ── THE RECONSTRUCTION, AND WHY IT IS TOTAL ───────────────────────────────
//
// KPZ1 carries geometry, cages, sums and givens; it deliberately does NOT carry
// the solution (PG1 settled decision 3 excludes it from the hashed bytes). The
// record pairs `p` with a separately packed `s`, and BOTH are read through the
// same nibble codec, so the pair supplies everything `KillerPuzzle.toJson`
// needs for `corpus_io.parse_puzzle`:
//
//   Kpz1.decode(p)                          → config + cages + givens board
//   Kpz1.unpackCells(s, allowEmpty: false)  → the solution board
//   .copyWith(solution: …).toJson()         → the CP-SAT payload
//
// ⚠️ Decode returns cages in CANONICAL order (ascending minimum cell index)
// rather than partitioner construction order, because the encoder sorts. That
// is immaterial here: `model.py` and `corpus_io` treat cages as an unordered
// collection, and re-encoding re-sorts. It is NOT immaterial to a re-grade,
// which is why check 8's zero bar was measured before it was written
// (`tool/pg4_order_probe.dart`).
//
// ── ⛔ THE MARKER — CONTRACT (a), AND WHY IT IS SELF-VERIFYING ─────────────
//
// Every envelope this tool emits carries [kDumpMarkerKey] at the TOP LEVEL of
// its own object — which is precisely the object phase D reads as "phase A's
// envelope" once phase B and phase C have nested it.
//
// The phase-D guard keys on that marker's PRESENCE and refuses to pack. That
// guard is fail-closed ONLY IF THIS TOOL NEVER EMITS AN UNMARKED ENVELOPE, so
// the property is not left to discipline: there is ONE envelope-writing path
// ([encodeEnvelopeLine]), it stamps the marker, and it VERIFIES ITS OWN OUTPUT
// before serializing. A second emitting path cannot appear without going
// through it, and a stripped marker throws rather than shipping.
//
// The seam is pinned from both ends: `pack_dump_test.dart` feeds an envelope
// this tool produced to phase D's real `parseGrades` and asserts it ABORTS.
// Two tools, one assertion, at the join rather than in two files that would
// otherwise have to agree by good intentions.
//
// ── ⛔ WHAT THE PROVENANCE FIELDS SAY, AND WHY THEY LIE ABOUT NOTHING ──────
//
// A dump has no draw behind it, so the fields a draw would fill are recorded as
// UNRECOVERABLE rather than plausibly faked:
//
//   gridSeed / gridId          -1   a real gridSeed is genSeed + gridIndex;
//                                   writing the pack's genSeed here would be a
//                                   FALSE provenance claim, not a convenience
//   baseSeed                   -1   the sample SPANS many packs and therefore
//                                   many seeds; there is no single base seed,
//                                   and -1 says so
//   gridBuildMs / partitionMs  0.0  nothing was built or partitioned
//   trailer draw counters      -1   not 0, which would read as a MEASURED zero
//
// Phase C already treats a non-int `gridSeed` as -1, so this is the existing
// convention for "unknown", not a new one.
//
// ── ⛔ NO RANDOMNESS ───────────────────────────────────────────────────────
//
// `dart:math` is not imported. Selection is integer arithmetic over packId
// order, so the sample regenerates exactly from the arguments alone — the same
// structural bar pg3_pack.dart and pg3_manifest.dart hold.
// ═══════════════════════════════════════════════════════════════════════════

/// Loud at envelope level AND on every row.
///
/// Carried at both levels for the reason the spike corpus carries its proxy
/// label at five sites: a consumer that greps rows and never reads the envelope
/// must still see it.
const String kDumpLabel =
    'PG4 PACK DUMP — decoded from a BUILT PACK, NOT A DRAW. Provenance '
    '(gridSeed, gridId, timings) is NOT RECOVERABLE and is recorded as -1. '
    'For CP-SAT re-adjudication only. NEVER an input to phase D.';

/// Phase A's `kRunSchemaVersion`, which `candidates_io` pins at 1.
///
/// ⚠️ Duplicated as a literal rather than imported from `hard_yield_draw.dart`:
/// importing an UNCHANGED phase-A tool to borrow a constant would couple this
/// tool to it for no benefit. If phase A's run schema is ever bumped,
/// `candidates_io.SUPPORTED_RUN_SCHEMA_VERSION` is what both must follow.
const int kRunSchemaVersion = 1;

/// Raised when the dump cannot be trusted. Nothing further is written.
class DumpAbort implements Exception {
  DumpAbort(this.message);

  final String message;

  @override
  String toString() => 'DumpAbort: $message';
}

Never _abort(String message) => throw DumpAbort(message);

/// One record selected for the dump, with where it came from.
class DumpSample {
  DumpSample({
    required this.recordId,
    required this.packId,
    required this.index,
    required this.puzzle,
  });

  final String recordId;
  final String packId;

  /// The record's `i` — ⛔ the COORDINATE INDEX, read from the record, never
  /// inferred from its position in the `puzzles` array.
  final int index;

  final KillerPuzzle puzzle;
}

/// A listed pack, loaded.
class LoadedPack {
  LoadedPack({
    required this.packId,
    required this.tier,
    required this.config,
    required this.drawProfile,
    required this.records,
  });

  final String packId;
  final String tier;
  final GridConfig config;
  final String drawProfile;
  final List<Map<String, dynamic>> records;
}

const Kpz1 _kpz1 = Kpz1();

// ── RECONSTRUCTION ─────────────────────────────────────────────────────────

/// Rebuilds the shipped puzzle from a record's `p` and `s`.
///
/// ⭐ AND SELF-CHECKS THE ROUND TRIP: the reconstructed puzzle is re-encoded and
/// its bytes compared against the stored `p`.
///
/// ⛔ THIS IS NOT PG4 CHECK 1, AND MUST NEVER BE REPORTED AS DISCHARGING IT.
/// Check 1 runs over ALL 84,581 records and additionally asserts that the
/// puzzle constructs and that `isCompletePartition` holds; this runs over the
/// ~600 sampled records only.
///
/// ⚠️ AND BE PRECISE ABOUT WHAT A ROUND TRIP CAN AND CANNOT CATCH, because the
/// intuitive reading of it is wrong.
///
///   * IT CATCHES ASYMMETRY between decode and encode — most concretely, bytes
///     whose cages are NOT in canonical order. `decode` accepts any cage order;
///     `encode` sorts. So a pack written without the sort re-encodes to
///     different bytes, which means its stored content hash was taken over
///     non-canonical bytes and the whole tripwire rests on sand. That is a real
///     defect this catches locally and cheaply.
///   * IT DOES NOT CATCH CORRUPTION THAT REMAINS A LEGAL BLOB. Flip a given's
///     nibble and the result decodes to a different puzzle, re-encodes to those
///     same flipped bytes, and round-trips perfectly. Detecting THAT is check
///     3's job (CP-SAT returns a different verdict or a mismatched solution)
///     and check 2's. **A green round trip is not a statement that the bytes
///     are right — only that they are self-consistent under this codec.**
KillerPuzzle reconstruct({
  required String recordId,
  required String p,
  required String s,
}) {
  final canonical = base64.decode(p);
  final KillerPuzzle decoded;
  try {
    decoded = _kpz1.decode(canonical);
  } on FormatException catch (bad) {
    _abort('$recordId: `p` did not decode — $bad');
  }

  final Board solution;
  try {
    solution = _kpz1.unpackCells(
      base64.decode(s),
      decoded.config,
      allowEmpty: false,
    );
  } on FormatException catch (bad) {
    _abort('$recordId: `s` did not unpack — $bad');
  }

  final puzzle = decoded.copyWith(solution: solution);

  final reEncoded = base64.encode(_kpz1.encode(puzzle));
  if (reEncoded != p) {
    _abort('$recordId: ROUND TRIP FAILED — re-encoding the decoded puzzle did '
        'not reproduce `p`. The puzzle this dump would hand to CP-SAT is not '
        'the puzzle in the pack, and the stored content hash was taken over '
        'bytes that no longer round-trip. Refusing to adjudicate it.');
  }

  return puzzle;
}

// ── SELECTION (pure — no IO, no dart:math) ─────────────────────────────────

/// Chooses `(packIndex, recordIndex)` picks for one bucket.
///
/// EDGE ANCHORS FIRST — the first pack's record 0 and the last pack's final
/// record — because off-by-one and odd-`N` nibble-padding defects cluster at
/// the ends of a run, and a pure stride can miss both. Then ROUND-ROBIN across
/// packs in `packId` order, taking each pack's next unused record, so the
/// sample spans as many distinct packs as it can rather than clustering in one.
///
/// Deterministic and total: identical inputs give identical output, and it
/// terminates when every pack is exhausted even if that is short of [perBucket].
List<(int, int)> selectPicks(List<int> recordCounts, int perBucket) {
  final picks = <(int, int)>[];
  final used = List.generate(recordCounts.length, (_) => <int>{});

  void take(int pack, int record) {
    if (picks.length >= perBucket) return;
    if (pack < 0 || pack >= recordCounts.length) return;
    if (record < 0 || record >= recordCounts[pack]) return;
    if (!used[pack].add(record)) return;
    picks.add((pack, record));
  }

  if (recordCounts.isNotEmpty) {
    take(0, 0);
    take(recordCounts.length - 1, recordCounts[recordCounts.length - 1] - 1);
  }

  // Bounded by the largest pack, so termination is structural rather than
  // argued: `take` already ignores an out-of-range or already-used slot, so a
  // pass that finds nothing simply adds nothing. A bucket whose packs hold
  // fewer than [perBucket] records in total comes back SHORT — reported by the
  // caller, never padded.
  final maxCount = _maxOf(recordCounts);
  for (int pass = 0; pass < maxCount && picks.length < perBucket; pass++) {
    for (int p = 0; p < recordCounts.length && picks.length < perBucket; p++) {
      take(p, pass);
    }
  }
  return picks;
}

int _maxOf(List<int> values) {
  var max = 0;
  for (final v in values) {
    if (v > max) max = v;
  }
  return max;
}

// ── THE EMITTED JSONL ──────────────────────────────────────────────────────

/// Builds the dump's envelope — which becomes "phase A's envelope" once phase B
/// and phase C nest it.
///
/// ⛔ [kDumpMarkerKey] is stamped HERE, at the top level, which is exactly where
/// phase D reads it.
Map<String, dynamic> buildEnvelope({
  required String bucket,
  required String grid,
  required String drawProfile,
  required int candidateTarget,
  required String startedAt,
}) =>
    <String, dynamic>{
      'kind': 'envelope',
      'runSchemaVersion': kRunSchemaVersion,
      'run': 'PG4 pack dump (decode of shipped packs; NOT a draw)',
      'writtenBy': 'engine/tool/pack_dump.dart',
      // ⛔ THE REFUSAL SIGNAL. Its PRESENCE is what phase D keys on.
      kDumpMarkerKey: bucket,
      'grid': grid,
      'difficultyProfile': drawProfile,
      // -1: the sample spans many packs and therefore many seeds. There is no
      // single base seed, and a plausible-looking one would be a false claim.
      'baseSeed': -1,
      'candidateTarget': candidateTarget,
      'warmupCandidates': 0,
      // Each packed record really did come from its own fresh solved grid.
      'partitionsPerGrid': 1,
      'startedAt': startedAt,
      'label': kDumpLabel,
      'provenanceNote':
          'gridSeed/gridId/timings are NOT RECOVERABLE from a pack and are '
              'recorded as -1 rather than faked.',
    };

/// ⭐ THE SINGLE ENVELOPE-WRITING PATH, AND IT VERIFIES ITS OWN OUTPUT.
///
/// ⛔ CONTRACT (a). The phase-D guard is fail-closed only if this tool never
/// emits an unmarked envelope. Rather than trust that, every envelope is
/// serialized through here and checked for the marker first — so a refactor
/// that dropped the stamp fails loudly at the dump instead of silently handing
/// phase D something it would happily pack.
String encodeEnvelopeLine(Map<String, dynamic> envelope) {
  if (!envelope.containsKey(kDumpMarkerKey)) {
    _abort('an envelope reached the writer without "$kDumpMarkerKey". That '
        'marker is the ONLY thing standing between a dump and phase D packing '
        'it under an existing packId re-indexed from 0. Refusing to write an '
        'envelope that would slip the guard.');
  }
  return jsonEncode(envelope);
}

/// One `kind: "candidate"` row.
///
/// `sourcePackId` / `sourceIndex` ride along as provenance. They are extra keys
/// `candidates_io` ignores, and they mean a verdict row can be traced to its
/// pack record without re-deriving the sample.
Map<String, dynamic> buildCandidateRow(DumpSample sample) => <String, dynamic>{
      'kind': 'candidate',
      'id': sample.recordId,
      'label': kDumpLabel,
      'gridId': -1,
      'gridSeed': -1,
      'partitionIndexInGrid': -1,
      'warmup': false,
      'cageCount': sample.puzzle.cages.length,
      'gridBuildMs': 0.0,
      'partitionMs': 0.0,
      'sourcePackId': sample.packId,
      'sourceIndex': sample.index,
      'puzzle': sample.puzzle.toJson(),
    };

/// The trailer. Its PRESENCE is the completeness signal `candidates_io` needs;
/// `candidatesWritten` must equal the row count or the loader refuses.
Map<String, dynamic> buildTrailer(int written) => <String, dynamic>{
      'kind': 'trailer',
      'complete': true,
      'label': kDumpLabel,
      'candidatesWritten': written,
      // -1, not 0: no draw happened, and a 0 would read as a measured zero.
      'drawAttempts': -1,
      'partitionRejected': -1,
      'solvedGridsBuilt': -1,
      'attemptCapTripped': false,
      'totalWallMs': -1.0,
    };

// ── IO ─────────────────────────────────────────────────────────────────────

Map<String, dynamic> _requireMap(Object? value, String what) {
  if (value is! Map<String, dynamic>) {
    _abort('expected $what to be a JSON object, found ${value.runtimeType}');
  }
  return value;
}

/// The manifest's LISTED packs — the shipped selection, not the disk inventory.
///
/// ⛔ Check 3 validates WHAT SHIPS. Reserve packs are `pg4_validate.dart`'s
/// business (it walks every pack on disk), not this tool's.
List<Map<String, dynamic>> loadListedPacks(String poolOut) {
  final file = File('$poolOut/manifest.json');
  if (!file.existsSync()) {
    _abort('no manifest at ${file.path} — without a selection there is no '
        '"what ships" to sample from.');
  }
  final manifest = _requireMap(jsonDecode(file.readAsStringSync()), 'manifest');
  final packs = manifest['packs'];
  if (packs is! List || packs.isEmpty) {
    _abort('the manifest lists no packs.');
  }
  return [for (final p in packs) _requireMap(p, 'a manifest packs[] entry')];
}

LoadedPack loadPack(String poolOut, Map<String, dynamic> entry) {
  final packId = '${entry['packId']}';
  final file = File('$poolOut/${entry['file']}');
  if (!file.existsSync()) _abort('$packId: no pack file at ${file.path}');

  final json = _requireMap(jsonDecode(file.readAsStringSync()), 'pack $packId');
  final records = json['puzzles'];
  if (records is! List) _abort('$packId: "puzzles" is not a list');

  // ⛔ AUTHORITATIVE GEOMETRY. The "9x9" inside packId is a LABEL and is never
  // parsed for geometry (invariant #4).
  final boxRows = json['boxRows'];
  final boxCols = json['boxCols'];
  if (boxRows is! int || boxCols is! int) {
    _abort('$packId: boxRows/boxCols are not integers');
  }

  return LoadedPack(
    packId: packId,
    tier: '${json['tier']}',
    config: GridConfig(boxRows, boxCols),
    drawProfile: '${json['drawProfile']}',
    records: [for (final r in records) _requireMap(r, '$packId record')],
  );
}

/// `{size}x{size}-{tier}` — ⛔ the BUCKET key. Six buckets, never three tiers.
String bucketOf(GridConfig config, String tier) =>
    '${config.size}x${config.size}-$tier';

// ── CLI ────────────────────────────────────────────────────────────────────

const String _usageText = '''
usage: dart run --enable-asserts tool/pack_dump.dart \\
         --pool-out <path> --out-dir <scratch path> [--per-bucket 100]

REQUIRED:
  --pool-out     the built pool (reads manifest.json and packs/ only)
  --out-dir      a SCRATCH directory. ⛔ Must NOT be inside --pool-out.

OPTIONAL:
  --per-bucket   records per (gridSize, tier) bucket; default 100

Writes one JSONL per bucket, phase-A-shaped, for CP-SAT adjudication by
spike/cpsat/run_hard_yield.py UNCHANGED.
''';

Never _usage(String message) {
  stdout.writeln('');
  stdout.writeln('  ARGUMENT ERROR: $message');
  stdout.writeln('');
  stdout.writeln(_usageText);
  exit(2);
}

void main(List<String> argv) {
  final values = <String, String>{};
  for (int i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (!token.startsWith('--')) _usage('unexpected positional "$token"');
    final key = token.substring(2);
    if (i + 1 >= argv.length) _usage('--$key needs a value');
    if (values.containsKey(key)) _usage('--$key given more than once');
    values[key] = argv[++i];
  }
  for (final key in values.keys) {
    if (!const {'pool-out', 'out-dir', 'per-bucket'}.contains(key)) {
      _usage('unknown option --$key');
    }
  }

  final poolOut = values['pool-out'];
  if (poolOut == null) _usage('--pool-out is required');
  final outDir = values['out-dir'];
  if (outDir == null) _usage('--out-dir is required');

  var perBucket = 100;
  final rawPerBucket = values['per-bucket'];
  if (rawPerBucket != null) {
    final parsed = int.tryParse(rawPerBucket);
    if (parsed == null || parsed < 1) {
      _usage('--per-bucket must be a positive integer, got "$rawPerBucket"');
    }
    perBucket = parsed;
  }

  // ⛔ STRUCTURAL, NOT CONVENTIONAL. `pool/out/` is the built pool; a dump
  // written inside it could be mistaken for pipeline output, and phase E's
  // pack scan and the shard-directory ledger both live there.
  final poolAbs = Directory(poolOut).absolute.path;
  final outAbs = Directory(outDir).absolute.path;
  if (outAbs == poolAbs || outAbs.startsWith('$poolAbs/')) {
    _usage('--out-dir ($outAbs) is inside --pool-out ($poolAbs). A dump is '
        'SCRATCH and must never be written into the built pool.');
  }

  stdout.writeln('══ PG4 PACK DUMP — the check-3 seam ════════════════════════');
  stdout.writeln('⚠️ $kDumpLabel');
  stdout.writeln('');
  stdout.writeln('[dump] pool out    $poolOut');
  stdout.writeln('[dump] out dir     $outDir');
  stdout.writeln('[dump] per bucket  $perBucket');
  stdout.writeln('');

  try {
    _run(poolOut: poolOut, outDir: outDir, perBucket: perBucket);
  } on DumpAbort catch (abort) {
    stdout.writeln('');
    stdout.writeln('  ⛔ DUMP ABORTED.');
    stdout.writeln('     ${abort.message}');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    exit(1);
  }
}

void _run({
  required String poolOut,
  required String outDir,
  required int perBucket,
}) {
  final listed = loadListedPacks(poolOut);

  // Group by BUCKET, deterministic order throughout.
  final byBucket = <String, List<Map<String, dynamic>>>{};
  for (final entry in listed) {
    final boxRows = entry['boxRows'];
    final boxCols = entry['boxCols'];
    if (boxRows is! int || boxCols is! int) {
      _abort('manifest entry ${entry['packId']}: boxRows/boxCols not integers');
    }
    final bucket = bucketOf(GridConfig(boxRows, boxCols), '${entry['tier']}');
    byBucket.putIfAbsent(bucket, () => []).add(entry);
  }
  for (final entries in byBucket.values) {
    entries.sort((a, b) => '${a['packId']}'.compareTo('${b['packId']}'));
  }
  final buckets = byBucket.keys.toList()..sort();

  Directory(outDir).createSync(recursive: true);
  final startedAt = DateTime.now().toIso8601String();

  var totalWritten = 0;
  for (final bucket in buckets) {
    final packs = [
      for (final entry in byBucket[bucket]!) loadPack(poolOut, entry),
    ];

    // Every pack in a bucket must agree on geometry and draw profile —
    // re-derived here rather than assumed, since the envelope states one of
    // each for the whole file.
    final config = packs.first.config;
    final drawProfile = packs.first.drawProfile;
    for (final pack in packs) {
      if (pack.config != config) {
        _abort('$bucket: ${pack.packId} is ${pack.config}, but the bucket is '
            '$config');
      }
      if (pack.drawProfile != drawProfile) {
        _abort('$bucket: ${pack.packId} has drawProfile "${pack.drawProfile}", '
            'but the bucket is "$drawProfile"');
      }
    }

    final picks = selectPicks(
      [for (final pack in packs) pack.records.length],
      perBucket,
    );

    stdout.writeln('── $bucket  ${packs.length} listed pack(s), '
        '${picks.length} record(s) selected ──');

    final samples = <DumpSample>[];
    for (final (packIndex, recordIndex) in picks) {
      final pack = packs[packIndex];
      final record = pack.records[recordIndex];
      final recordId = '${record['id']}';
      // ⛔ THE COORDINATE INDEX, READ FROM THE RECORD. `recordIndex` is this
      // record's ARRAY POSITION and is emphatically not the same thing — gaps
      // in `i` are legal, and inferring `i` from position is the
      // position-in-pack corruption the id scheme exists to prevent.
      final i = record['i'];
      if (i is! int) _abort('$recordId: "i" is not an integer');

      // ⭐ PRINTED BEFORE THE RECORD IS PROCESSED, so a run that aborts on the
      // next line still names the record that tripped it.
      stdout.writeln('  $recordId  ←  ${pack.packId} i=$i');

      samples.add(DumpSample(
        recordId: recordId,
        packId: pack.packId,
        index: i,
        puzzle: reconstruct(
          recordId: recordId,
          p: '${record['p']}',
          s: '${record['s']}',
        ),
      ));
    }

    final grid = '${config.size}x${config.size}';
    final lines = <String>[
      encodeEnvelopeLine(buildEnvelope(
        bucket: bucket,
        grid: grid,
        drawProfile: drawProfile,
        candidateTarget: perBucket,
        startedAt: startedAt,
      )),
      for (final sample in samples) jsonEncode(buildCandidateRow(sample)),
      jsonEncode(buildTrailer(samples.length)),
    ];

    final outFile = File('$outDir/dump_${bucket.replaceAll('-', '_')}.jsonl');
    outFile.writeAsStringSync('${lines.join('\n')}\n');
    totalWritten += samples.length;

    stdout.writeln('  → ${outFile.path}  (${samples.length} candidates)');
    if (samples.length < perBucket) {
      // ⛔ REPORTED, NEVER PADDED. A short bucket is a fact about the pool.
      stdout.writeln('  ⚠️ SHORT: asked for $perBucket, the listed packs held '
          'only ${samples.length}.');
    }
    stdout.writeln('');
  }

  stdout.writeln('[dump] $totalWritten record(s) across ${buckets.length} '
      'bucket(s).');
  stdout.writeln('');
  stdout.writeln('⚠️ THE ROUND-TRIP SELF-CHECK THAT RAN HERE IS NOT PG4 CHECK '
      '1. It covers the');
  stdout.writeln('   sampled records only and asserts just that re-encoding '
      'reproduces `p`.');
  stdout.writeln('   Check 1 is pg4_validate.dart, over all records, and also '
      'asserts the puzzle');
  stdout.writeln('   constructs and that isCompletePartition holds.');
  stdout.writeln('');
  stdout.writeln('NEXT: adjudicate each file with '
      'spike/cpsat/run_hard_yield.py, UNCHANGED.');
  stdout.writeln('⛔ These files are NOT phase-A output and must never reach '
      'phase D — every');
  stdout.writeln('   envelope carries "$kDumpMarkerKey", and pg3_pack.dart '
      'refuses on it.');
  stdout.writeln('════════════════════════════════════════════════════════════');
}
