import 'dart:convert';
import 'dart:io';

import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG4 — CAGE-ORDER INVARIANCE PROBE.
//
// ⚠️ A THROWAWAY INSTRUMENT CHECK, NOT A SCORED PG4 BAR. Same class as the
// 6x6-Easy confirm's "regenerate the existing 9x9 column and diff it empty":
// it exists to decide whether a bar may be written, not to be one. Nothing here
// validates the pool, and no PG4 check is discharged by running it.
//
// ── WHAT IT DECIDES ───────────────────────────────────────────────────────
//
// PG4's proposed 8th check re-grades each sampled record and compares the fresh
// `hardestRung` against the record's stored `r`, at a ZERO-disagreement bar.
// That comparison CROSSES A CAGE-ORDER BOUNDARY:
//
//   * stored `r` was graded by phase C on KillerPuzzle.fromJson(row['puzzle']),
//     whose cages are in PARTITIONER CONSTRUCTION ORDER;
//   * a re-grade from the shipped artifact goes through Kpz1.decode, which
//     returns cages in CANONICAL (ascending minimum cell index) ORDER, because
//     Kpz1.encode sorts them and the hash is taken over the sorted bytes.
//
// Cage-list order reaches the ladder at four sites — rung 1
// (CageMaskElimination iterates puzzle.cages and returns on the FIRST cage that
// changed), rungs 3 and 5 (puzzle.cages into RegionSum), and rungs 2 and 4
// (KillerPuzzle._buildUnits appends cage units to allUnits in cages order, and
// those techniques return on first success).
//
// There is a good ARGUMENT that `hardestRung` is order-invariant anyway — every
// technique is sound and monotone, so exhausting rungs 1..k reaches a unique
// least fixpoint regardless of internal ordering, and CageMaskElimination's own
// doc-comment makes exactly that argument for itself. ⛔ BUT AN ARGUMENT IS NOT
// A MEASUREMENT, and a zero bar resting on an unmeasured invariance claim is
// what would false-alarm: a disagreement would be an artifact of the
// re-derivation path, neither a grader bug nor a tier-calibration finding.
//
// ── ⛔ THE COVERAGE TRAP, AND WHY IT IS COUNTED AND PRINTED ────────────────
//
// If a sampled record's construction order HAPPENS to equal its canonical
// order, grading it both ways compares a puzzle with itself and proves nothing.
// A probe that sampled only such records would print all-green having tested
// NOTHING. Same discipline as run_hard_yield.py's "a gate that never ran is not
// a gate that passed": ORDER-DIFFERING COVERAGE IS COUNTED, PRINTED, AND ITS
// ABSENCE IS REPORTED AS A FAILURE TO TEST rather than as a pass.
//
// ── THE THREE AXES IT MEASURES, NEVER COLLAPSED ───────────────────────────
//
//   1. DETERMINISM      phase C's recorded hardestRung  vs  a fresh re-grade of
//                       the SAME construction-order puzzle. Pure determinism:
//                       same input, same object shape, different process.
//   2. ORDER (EXACT)    construction order  vs  canonical order. THE BOUNDARY
//                       CHECK 8 ACTUALLY CROSSES.
//   3. ORDER (STRESS)   canonical order  vs  REVERSED canonical order. A second
//                       permutation, which still exercises axis 3 on records
//                       where construction and canonical coincide and axis 2 is
//                       therefore vacuous.
//
// ⛔ NO RANDOMNESS. `dart:math` is not imported, so there is no Random to
// construct — the permutation is a REVERSAL, not a shuffle. Same structural bar
// pg3_pack.dart and pg3_manifest.dart hold, and it keeps the sample exactly
// reproducible from the arguments alone.
//
// ── ⛔ LISTED PACKS ONLY, NOT EVERY PACK ON DISK ───────────────────────────
//
// The manifest is a SELECTION, not an inventory: 187 packs listed against 388
// on disk, the remainder held as reserve. Check 8 validates WHAT SHIPS, so this
// probe standing in for it samples the listed set alone. Reserve packs are out
// of scope here and are covered by PG4's pool-wide Dart-only tier.
//
// ── THE JOIN, AND WHY IT IS EXACT ─────────────────────────────────────────
//
// A pack record carries no phase-A candidate id, so record and grade row are
// joined ON CONTENT: the grade row's puzzle is re-encoded through Kpz1 and its
// base64 compared to the record's `p`. Because the encoder SORTS cages, a byte
// match is exact identity and is itself immune to the very ordering under test.
// No crypto is needed and none is imported.
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts tool/pg4_order_probe.dart [--pool-out ../pool/out]
//     [--packs-per-bucket 4] [--records-per-pack 10]
//
// Exit 0 = invariant across the sample. Exit 1 = a disagreement, or zero
// order-differing coverage. Either way the prediction doc is NOT written yet.
// ═══════════════════════════════════════════════════════════════════════════

const Kpz1 _kpz1 = Kpz1();

/// One sampled record, joined to the phase-C row that graded it.
class _Probe {
  _Probe({
    required this.recordId,
    required this.bucket,
    required this.storedR,
    required this.phaseCRung,
    required this.constructionOrder,
    required this.canonicalOrder,
  });

  final String recordId;
  final String bucket;

  /// The pack record's `r`, as shipped.
  final int storedR;

  /// `hardestRung` as phase C recorded it, from the grades file.
  final int phaseCRung;

  /// The puzzle as phase C saw it — cages in partitioner construction order.
  final KillerPuzzle constructionOrder;

  /// The puzzle as the artifact decodes — cages in canonical order.
  final KillerPuzzle canonicalOrder;

  /// True when the two cage orders genuinely differ. ⛔ When false, axis 2 is
  /// VACUOUS on this record and must not be counted as coverage.
  bool get orderDiffers =>
      !_sameOrder(constructionOrder.cages, canonicalOrder.cages);
}

/// Compares two cage lists positionally, by each cage's first cell and sum.
///
/// Positional by design: this asks whether the LISTS are in the same order, not
/// whether they hold the same cages. Two lists holding identical cages in
/// different positions must compare UNEQUAL — that is the whole quantity.
bool _sameOrder(List<Cage> a, List<Cage> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].sum != b[i].sum) return false;
    final (ar, ac) = a[i].cells.first;
    final (br, bc) = b[i].cells.first;
    if (ar != br || ac != bc) return false;
  }
  return true;
}

/// Grades [puzzle] and returns its hardest rung, or null when it did not solve.
///
/// A non-`Solved` outcome on a record that phase C graded solved is itself a
/// disagreement — reported as such rather than silently skipped.
int? _rungOf(KillerPuzzle puzzle) {
  final result = Grader().grade(puzzle);
  return switch (result) {
    Solved(hardestRung: final rung) => rung,
    _ => null,
  };
}

/// The same puzzle with its cage list reversed. Content-identical, order-flipped.
KillerPuzzle _reversed(KillerPuzzle puzzle) => KillerPuzzle(
      config: puzzle.config,
      cages: puzzle.cages.reversed.toList(),
      board: puzzle.board.copy(),
    );

/// Reads a JSONL file into decoded objects, skipping blank lines.
List<Map<String, dynamic>> _readJsonl(File file) {
  final out = <Map<String, dynamic>>[];
  for (final line in file.readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final decoded = jsonDecode(line);
    if (decoded is Map<String, dynamic>) out.add(decoded);
  }
  return out;
}

/// The shard directory holding the run that produced pack [genSeed].
///
/// Located by suffix rather than by arm name: the three arms use different
/// directory prefixes (`9x9-mh-`, `9x9-easy-`, `6x6-all-`) and the pack knows
/// only its seed.
Directory? _shardDirFor(String poolOut, String genSeed) {
  final runs = Directory('$poolOut/runs');
  if (!runs.existsSync()) return null;
  for (final entry in runs.listSync()) {
    if (entry is Directory && entry.path.endsWith('-s$genSeed')) return entry;
  }
  return null;
}

/// Indexes a shard's SOLVED phase-C rows by the base64 KPZ1 of their puzzle.
///
/// Keyed on re-encoded content, so the join cannot be disturbed by the cage
/// ordering this probe exists to test.
Map<String, Map<String, dynamic>> _indexGradesByContent(Directory shard) {
  final index = <String, Map<String, dynamic>>{};
  for (final entry in shard.listSync()) {
    if (entry is! File) continue;
    final name = entry.path.split('/').last;
    if (!name.startsWith('grades_') || !name.endsWith('.jsonl')) continue;
    for (final row in _readJsonl(entry)) {
      if (row['kind'] != 'grade') continue;
      if (row['graded'] != true) continue;
      if (row['outcome'] != 'solved') continue;
      final payload = row['puzzle'];
      if (payload is! Map<String, dynamic>) continue;
      final puzzle = KillerPuzzle.fromJson(payload);
      index[base64.encode(_kpz1.encode(puzzle))] = row;
    }
  }
  return index;
}

/// The manifest's LISTED packs — the shipped selection, not the disk inventory.
///
/// Each entry carries `packId`, `tier`, `boxRows`, `boxCols`, `count`, `file`
/// and `fileHash`, exactly as `pg3_manifest.dart` wrote them. ⛔ Geometry is
/// read from `boxRows`/`boxCols`; the `9x9` inside `packId` is a LABEL and is
/// never parsed for it (CLAUDE.md invariant #4).
List<Map<String, dynamic>> _loadListedPacks(String poolOut) {
  final manifestFile = File('$poolOut/manifest.json');
  if (!manifestFile.existsSync()) {
    stdout.writeln('  ⛔ no manifest at ${manifestFile.path}');
    stdout.writeln('     Run phase E (--finalize) before probing: without a');
    stdout.writeln('     selection there is no "what ships" to sample from.');
    exit(2);
  }
  final decoded = jsonDecode(manifestFile.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    stdout.writeln('  ⛔ ${manifestFile.path} is not a JSON object');
    exit(2);
  }
  final packs = decoded['packs'];
  if (packs is! List) {
    stdout.writeln('  ⛔ manifest has no "packs" list');
    exit(2);
  }
  final listed = <Map<String, dynamic>>[];
  for (final entry in packs) {
    if (entry is! Map<String, dynamic>) {
      stdout.writeln('  ⛔ a manifest packs[] entry is not a JSON object');
      exit(2);
    }
    for (final key in const ['packId', 'tier', 'boxRows', 'boxCols', 'file']) {
      if (!entry.containsKey(key)) {
        stdout.writeln('  ⛔ manifest entry ${entry['packId']} has no "$key"');
        exit(2);
      }
    }
    listed.add(entry);
  }
  if (listed.isEmpty) {
    stdout.writeln('  ⛔ the manifest lists ZERO packs. Nothing to probe.');
    exit(2);
  }
  return listed;
}

void main(List<String> argv) {
  var poolOut = '../pool/out';
  var packsPerBucket = 4;
  var recordsPerPack = 10;

  for (int i = 0; i < argv.length; i += 2) {
    if (i + 1 >= argv.length) {
      stdout.writeln('  ARGUMENT ERROR: ${argv[i]} needs a value');
      exit(2);
    }
    final value = argv[i + 1];
    switch (argv[i]) {
      case '--pool-out':
        poolOut = value;
      case '--packs-per-bucket':
        packsPerBucket = int.parse(value);
      case '--records-per-pack':
        recordsPerPack = int.parse(value);
      default:
        stdout.writeln('  ARGUMENT ERROR: unknown option ${argv[i]}');
        exit(2);
    }
  }

  stdout.writeln('══ PG4 CAGE-ORDER INVARIANCE PROBE ═════════════════════════');
  stdout.writeln('⚠️ A THROWAWAY INSTRUMENT CHECK, NOT A SCORED PG4 BAR.');
  stdout.writeln('   It decides whether check 8 may carry a ZERO bar. It');
  stdout.writeln('   validates no pool and discharges no PG4 check.');
  stdout.writeln('');
  stdout.writeln('[probe] pool out          $poolOut');
  stdout.writeln('[probe] packs per bucket  $packsPerBucket');
  stdout.writeln('[probe] records per pack  $recordsPerPack');

  final listed = _loadListedPacks(poolOut);
  final packsDir = Directory('$poolOut/packs');
  final onDisk = packsDir.existsSync()
      ? packsDir.listSync().whereType<File>().length
      : -1;
  stdout.writeln('[probe] packs LISTED      ${listed.length}'
      '   (of $onDisk on disk; the rest are reserve and OUT OF SCOPE here)');
  stdout.writeln('');

  // ⛔ SIX BUCKETS — (gridSize, tier) — NEVER SIX TIERS. A tier-keyed grouping
  // would sample 9x9 and 6x6 Hard as one population.
  final byBucket = <String, List<Map<String, dynamic>>>{};
  for (final pack in listed) {
    final size = (pack['boxRows'] as int) * (pack['boxCols'] as int);
    final bucket = '${size}x$size-${pack['tier']}';
    byBucket.putIfAbsent(bucket, () => []).add(pack);
  }
  // Deterministic: packId order within each bucket, bucket name order across.
  for (final packs in byBucket.values) {
    packs.sort(
        (a, b) => (a['packId'] as String).compareTo(b['packId'] as String));
  }
  final bucketNames = byBucket.keys.toList()..sort();

  final probes = <_Probe>[];
  final skipped = <String, int>{};

  for (final bucket in bucketNames) {
    final packs = byBucket[bucket]!;
    for (final pack in packs.take(packsPerBucket)) {
      final packId = pack['packId'] as String;
      final genSeed = packId.split('-s').last;

      final shard = _shardDirFor(poolOut, genSeed);
      if (shard == null) {
        skipped['no shard dir for $packId'] =
            (skipped['no shard dir for $packId'] ?? 0) + 1;
        continue;
      }
      final graded = _indexGradesByContent(shard);

      final packFile = File('$poolOut/${pack['file']}');
      if (!packFile.existsSync()) {
        skipped['no pack file for $packId'] =
            (skipped['no pack file for $packId'] ?? 0) + 1;
        continue;
      }
      final packJson =
          jsonDecode(packFile.readAsStringSync()) as Map<String, dynamic>;
      final records = (packJson['puzzles'] as List).cast<Map<String, dynamic>>();

      // Even stride across the pack, so the sample is not clustered at index 0
      // where a fresh-pack artefact would be over-represented. Integer maths
      // only — deterministic, and no dart:math.
      final stride = records.length <= recordsPerPack
          ? 1
          : records.length ~/ recordsPerPack;

      var taken = 0;
      for (int k = 0; k < records.length && taken < recordsPerPack; k += stride) {
        final record = records[k];
        final p = record['p'] as String;
        final row = graded[p];
        if (row == null) {
          skipped['no grade row joined'] =
              (skipped['no grade row joined'] ?? 0) + 1;
          continue;
        }

        // ── THE TWO ORDERS, EACH BUILT THROUGH ITS OWN REAL PATH ──────────
        // Construction order via fromJson, exactly as phase C built it;
        // canonical order via the codec, exactly as the shipped artifact
        // decodes. Neither is synthesized from the other.
        final construction =
            KillerPuzzle.fromJson(row['puzzle'] as Map<String, dynamic>);
        final canonical = _kpz1.decode(base64.decode(p));

        probes.add(_Probe(
          recordId: record['id'] as String,
          bucket: bucket,
          storedR: record['r'] as int,
          phaseCRung: row['hardestRung'] as int,
          constructionOrder: construction,
          canonicalOrder: canonical,
        ));
        taken++;
      }
    }
  }

  if (probes.isEmpty) {
    stdout.writeln('  ⛔ NOTHING WAS PROBED. Nothing is proven.');
    for (final entry in skipped.entries) {
      stdout.writeln('     skipped: ${entry.key} x${entry.value}');
    }
    exit(1);
  }

  // ── GRADE EVERY SAMPLE THREE WAYS ────────────────────────────────────────
  final axis1 = <String>[]; // determinism: phase C vs fresh construction-order
  final axis2 = <String>[]; // exact boundary: construction vs canonical
  final axis3 = <String>[]; // permutation stress: canonical vs reversed
  final axisR = <String>[]; // stored r vs phase C's recorded rung
  var orderDifferingCoverage = 0;

  for (final probe in probes) {
    if (probe.orderDiffers) orderDifferingCoverage++;

    final fresh = _rungOf(probe.constructionOrder);
    final decoded = _rungOf(probe.canonicalOrder);
    final flipped = _rungOf(_reversed(probe.canonicalOrder));

    if (probe.storedR != probe.phaseCRung) {
      axisR.add('${probe.recordId}: stored r=${probe.storedR} but phase C '
          'recorded ${probe.phaseCRung}');
    }
    if (fresh != probe.phaseCRung) {
      axis1.add('${probe.recordId}: phase C recorded ${probe.phaseCRung}, '
          'fresh construction-order re-grade gave $fresh');
    }
    if (decoded != fresh) {
      axis2.add('${probe.recordId}: construction order gave $fresh, canonical '
          'order gave $decoded'
          '${probe.orderDiffers ? '' : '  (orders IDENTICAL — a real defect)'}');
    }
    if (flipped != decoded) {
      axis3.add('${probe.recordId}: canonical order gave $decoded, reversed '
          'order gave $flipped');
    }
  }

  // ── REPORT ───────────────────────────────────────────────────────────────
  final perBucket = <String, int>{};
  final perBucketDiffering = <String, int>{};
  for (final probe in probes) {
    perBucket[probe.bucket] = (perBucket[probe.bucket] ?? 0) + 1;
    if (probe.orderDiffers) {
      perBucketDiffering[probe.bucket] =
          (perBucketDiffering[probe.bucket] ?? 0) + 1;
    }
  }

  stdout.writeln('── sample ──────────────────────────────────────────────────');
  for (final bucket in bucketNames) {
    final n = perBucket[bucket] ?? 0;
    final d = perBucketDiffering[bucket] ?? 0;
    stdout.writeln('  ${bucket.padRight(12)} probed ${n.toString().padLeft(4)}'
        '   order-differing ${d.toString().padLeft(4)}');
  }
  stdout.writeln('  ${'TOTAL'.padRight(12)} probed '
      '${probes.length.toString().padLeft(4)}'
      '   order-differing ${orderDifferingCoverage.toString().padLeft(4)}');
  for (final entry in skipped.entries) {
    stdout.writeln('  skipped: ${entry.key} x${entry.value}');
  }

  stdout.writeln('');
  stdout.writeln('── axis 1  DETERMINISM (phase C recorded vs fresh re-grade, '
      'same order) ──');
  stdout.writeln('  disagreements  ${axis1.length}');
  stdout.writeln('── axis 2  ORDER, EXACT (construction vs canonical) — THE '
      'CHECK-8 BOUNDARY ──');
  stdout.writeln('  disagreements  ${axis2.length}');
  stdout.writeln('── axis 3  ORDER, STRESS (canonical vs reversed) ───────────');
  stdout.writeln('  disagreements  ${axis3.length}');
  stdout.writeln('── stored r vs phase C recorded rung ───────────────────────');
  stdout.writeln('  disagreements  ${axisR.length}');

  for (final entry in [
    ('axis 1 DETERMINISM', axis1),
    ('axis 2 ORDER-EXACT', axis2),
    ('axis 3 ORDER-STRESS', axis3),
    ('stored r', axisR),
  ]) {
    final (label, failures) = entry;
    if (failures.isEmpty) continue;
    stdout.writeln('');
    stdout.writeln('  $label — ${failures.length} disagreement(s):');
    for (final failure in failures.take(20)) {
      stdout.writeln('    $failure');
    }
    if (failures.length > 20) {
      stdout.writeln('    ... and ${failures.length - 20} more');
    }
  }

  stdout.writeln('');
  final anyFailure = axis1.isNotEmpty ||
      axis2.isNotEmpty ||
      axis3.isNotEmpty ||
      axisR.isNotEmpty;

  // ⛔ ZERO ORDER-DIFFERING COVERAGE IS NOT A PASS. Axis 2 would have compared
  // every puzzle with itself. Reported as a failure TO TEST, never as a green
  // result — the same reason run_hard_yield.py exits non-zero on a gate with
  // zero coverage.
  if (orderDifferingCoverage == 0) {
    stdout.writeln('  ⛔ AXIS 2 HAD ZERO COVERAGE. Every sampled record had');
    stdout.writeln('     construction order == canonical order, so the exact');
    stdout.writeln('     check-8 boundary was NEVER CROSSED and nothing about');
    stdout.writeln('     it is proven. This is a failure to TEST, not a pass.');
    stdout.writeln('     Axis 3 still covered permutation; axis 2 did not.');
    stdout.writeln('════════════════════════════════════════════════════════════');
    exit(1);
  }

  if (anyFailure) {
    stdout.writeln('  ⛔ NOT INVARIANT. Check 8\'s zero bar must NOT be locked');
    stdout.writeln('     on this result. The stored r is order-sensitive (or the');
    stdout.writeln('     grader is not deterministic) — a finding in itself.');
    stdout.writeln('════════════════════════════════════════════════════════════');
    exit(1);
  }

  stdout.writeln('  ✅ INVARIANT ACROSS THE SAMPLE, on all three axes, with');
  stdout.writeln('     $orderDifferingCoverage of ${probes.length} records '
      'genuinely crossing the');
  stdout.writeln('     construction-vs-canonical boundary check 8 depends on.');
  stdout.writeln('');
  stdout.writeln('  ⚠️ A SAMPLE, NOT A PROOF. It licenses writing check 8\'s zero');
  stdout.writeln('     bar; it does not establish order-invariance in general.');
  stdout.writeln('════════════════════════════════════════════════════════════');
}
