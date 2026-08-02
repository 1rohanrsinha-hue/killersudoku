import 'dart:convert';
import 'dart:io';

// ═══════════════════════════════════════════════════════════════════════════
// PG4 — CHECK 8: RUNG CORRECTNESS. The comparator, and nothing else.
//
//   dart run --enable-asserts tool/pg4_check8.dart \
//     --pool-out ../pool/out --grades <scratch>/grades.jsonl
//
// Phase C (`hard_yield_grade.dart`, UNCHANGED) re-grades the sampled records as
// decoded from shipped bytes. This tool joins its output back to each record's
// stored `r` and compares. It runs no grader of its own.
//
// ── WHY CHECK 8 EXISTS ────────────────────────────────────────────────────
//
// Check 5 verifies `tierFor(r) == pack.tier` — THE TABLE LOOKUP ONLY. It never
// verifies that `r` itself was graded correctly. `r` is the one pack field no
// other check independently confirms, and it decides tier, and tier is baked
// into the coordinate id — so a wrong `r` is a wrong id, and a wrong id is the
// LRS-corruption path.
//
// ── ⭐ WHY THE ZERO BAR RESTS ON THE PROBE, NOT ON THIS TOOL ──────────────
//
// Re-grading from the artifact CROSSES A CAGE-ORDER BOUNDARY: stored `r` was
// graded on cages in partitioner CONSTRUCTION order (phase A, via `fromJson`),
// while a decode returns them in CANONICAL minimum-cell-index order (because
// `Kpz1.encode` sorts). Cage order reaches the ladder at four sites. There is a
// soundness-and-monotonicity ARGUMENT that `hardestRung` is order-invariant
// regardless — and an argument is not a measurement.
//
// ⛔ THIS TOOL STRUCTURALLY CANNOT MEASURE ORDER-DIFFERING COVERAGE, AND THAT
// IS PRECISELY WHY THE PROBE HAD TO EXIST SEPARATELY. Construction order is NOT
// RECOVERABLE FROM SHIPPED BYTES — KPZ1 stores canonical order only. The probe
// (`pg4_order_probe.dart`, throwaway, unscored, 2026-08-02) could count coverage
// because it ran over the ORIGINAL BUILD's grades files, which carried
// `puzzle.toJson()` in construction order. It measured 188 of 188 records
// genuinely crossing the boundary, with 0 disagreements on every axis.
//
// So the probe is not a precursor this tool supersedes: it measured an axis the
// standing check can never re-measure, and the zero bar is written against THAT
// measurement. ⛔ THE PROBE IS NOT CHECK 8, AND CHECK 8 IS NOT THE PROBE.
//
// ── ⛔ COVERAGE AND PER-BUCKET COUNTS ARE DIAGNOSTICS, NEVER A NINTH BAR ──
//
// `docs/pg4_prediction.md` is a LOCKED blind prediction and its eight bars are
// fixed. Everything this tool prints beyond the disagreement count is labelled
// DIAGNOSTIC in the output itself. A bar cannot be added after the numbers are
// seen any more than it can be moved.
//
// ── ⛔ THE BAR ────────────────────────────────────────────────────────────
//
// ZERO disagreements. RED RUN, NOT A RABBIT HOLE: a nonzero result is kicked to
// a separate grader/T investigation as its own work with its own review. PG4
// REFUSES; IT DOES NOT DIAGNOSE. This tool deliberately does not explain a
// disagreement, classify it, or continue past it.
//
// ── ⛔ ABORT IS NOT DISAGREEMENT ──────────────────────────────────────────
//
// A malformed input is CHAIN CORRUPTION and must never be counted as a rung
// failure: an incomplete phase-C stream, or an id in the grades that no listed
// pack contains, ABORTS. Merging those into the disagreement count would let a
// broken input read as a grader alarm.
//
// ── ⛔ WHAT THIS TOOL WRITES: NOTHING ─────────────────────────────────────
//
// It READS `pool/out` and the grades file, and prints. There is no scratch
// out-root here because there is no output artifact — unlike check 4, which
// writes a replay, and checks 6/7, which regenerate a manifest. Stated so
// nobody adds precautions this tool does not need, or assumes it is safe for
// the same reason those are.
// ═══════════════════════════════════════════════════════════════════════════

/// The nominal full sample: `pack_dump`'s default 100 per bucket across six
/// buckets.
///
/// ⚠️ A REPORTING REFERENCE, NEVER A BAR. A short population means check 3
/// already failed; this tool states the reduced N and its reason and scores on
/// what actually reached phase C. It never silently scores against 600.
const int kNominalSampleSize = 600;

/// Raised when the check cannot proceed. Nothing is compared.
class Check8Abort implements Exception {
  Check8Abort(this.message);

  final String message;

  @override
  String toString() => 'Check8Abort: $message';
}

Never _abort(String message) => throw Check8Abort(message);

// ── THE STORED SIDE: {id -> r}, BY SCANNING RECORDS ────────────────────────

/// Every listed pack's records, keyed by id.
///
/// ⛔ BUILT BY SCANNING, NEVER BY PARSING AN ID. `id` does encode the pack id
/// and index, but decomposing it would be a second definition of the id —
/// `pack_format.dart` ships `formatPuzzleId` as the one definition and no
/// parser, deliberately. A scan needs neither.
class StoredRungs {
  StoredRungs(this.rungById, this.bucketById);

  final Map<String, int> rungById;

  /// `{size}x{size}-{tier}`, derived from each pack's OWN `boxRows`/`boxCols`
  /// and `tier` — never from the label inside a packId (invariant #4).
  final Map<String, String> bucketById;

  int get recordCount => rungById.length;
}

/// Collects `{id -> r}` from already-parsed pack JSON objects.
StoredRungs collectStoredRungs(Iterable<Map<String, dynamic>> packs) {
  final rungById = <String, int>{};
  final bucketById = <String, String>{};

  for (final pack in packs) {
    final boxRows = pack['boxRows'];
    final boxCols = pack['boxCols'];
    final tier = pack['tier'];
    if (boxRows is! int || boxCols is! int || tier is! String) {
      _abort('a pack is missing boxRows/boxCols/tier — it cannot be bucketed '
          'without them, and the bucket is a DIAGNOSTIC this tool reports.');
    }
    final size = boxRows * boxCols;
    final bucket = '${size}x$size-$tier';

    final records = pack['puzzles'];
    if (records is! List) {
      _abort('pack "${pack['packId']}" has no `puzzles` list.');
    }

    for (final raw in records) {
      if (raw is! Map<String, dynamic>) {
        _abort('pack "${pack['packId']}" holds a record that is not an object.');
      }
      final id = raw['id'];
      final r = raw['r'];
      if (id is! String) {
        _abort('pack "${pack['packId']}" holds a record whose `id` is not a '
            'string.');
      }
      if (r is! int) {
        _abort('record "$id" has `r = ${raw['r']}`, which is not an integer. '
            '`r` is the field this check exists to verify; it cannot be '
            'missing.');
      }
      if (rungById.containsKey(id)) {
        _abort('duplicate puzzle id across the pool: "$id". Global id '
            'uniqueness is check 6\'s bar; this check cannot join on an '
            'ambiguous key.');
      }
      rungById[id] = r;
      bucketById[id] = bucket;
    }
  }

  return StoredRungs(rungById, bucketById);
}

// ── THE RE-GRADED SIDE: phase C's own output ──────────────────────────────

/// One phase-C grade row, reduced to what this check reads.
class GradeRow {
  const GradeRow({
    required this.id,
    required this.graded,
    required this.outcome,
    required this.hardestRung,
  });

  final String id;

  /// False when phase B did not return `UniqueSolution` — phase C never graded
  /// it. EXCLUDED from the comparison population; see [GradeStream.notGraded].
  final bool graded;

  /// `solved` | `stalled` | `contradiction` | null when not graded.
  final String? outcome;

  /// ⛔ NULL ON A GRADED ROW IS NOT AN EXCLUSION. Phase C sets `hardestRung`
  /// ONLY when `outcome == 'solved'`. A shipped record carries a stored `r`, so
  /// it graded to a rung at build time; a re-grade that produces NO rung at all
  /// is the alarm this check exists for, not a row to skip.
  final int? hardestRung;
}

/// A parsed phase-C stream.
class GradeStream {
  GradeStream(this.rows, this.notGraded);

  /// Rows phase C actually graded — the comparison population.
  final List<GradeRow> rows;

  /// Rows phase B never adjudicated unique. Reported, never compared.
  final List<GradeRow> notGraded;

  int get totalRows => rows.length + notGraded.length;
}

/// Parses a phase-C JSONL stream, refusing anything incomplete.
///
/// ⛔ COMPLETENESS IS CHECKED BEFORE ANYTHING IS COMPARED. A truncated stream
/// would silently shrink the population, and a shrunken population that nobody
/// noticed is exactly how a red run reads green.
GradeStream parseGradeStream(List<String> lines) {
  final records = <Map<String, dynamic>>[];
  for (int i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException catch (e) {
      _abort('grades line ${i + 1} is not valid JSON: ${e.message}');
    }
    if (decoded is! Map<String, dynamic>) {
      _abort('grades line ${i + 1} is not a JSON object.');
    }
    records.add(decoded);
  }

  if (records.isEmpty) _abort('the grades stream is empty.');
  if (records.first['kind'] != 'envelope') {
    _abort('the grades stream does not start with kind=envelope (found '
        '"${records.first['kind']}"). It is not a complete phase-C stream.');
  }
  if (records.last['kind'] != 'trailer') {
    _abort('the grades stream does not end with kind=trailer (found '
        '"${records.last['kind']}"). It is TRUNCATED, and a truncated stream '
        'would silently shrink the population.');
  }
  if (records.last['complete'] != true) {
    _abort('the grades trailer reports complete=${records.last['complete']}. '
        'Phase C did not finish, so its population is not the sample.');
  }

  final rows = <GradeRow>[];
  final notGraded = <GradeRow>[];
  for (int i = 1; i < records.length - 1; i++) {
    final record = records[i];
    if (record['kind'] != 'grade') continue;

    final id = record['id'];
    if (id is! String) {
      _abort('grades line ${i + 1} has no string `id`. The join key cannot be '
          'missing.');
    }
    final graded = record['graded'];
    if (graded is! bool) {
      _abort('grade row "$id" has `graded = ${record['graded']}`, not a bool.');
    }
    final rung = record['hardestRung'];
    if (rung != null && rung is! int) {
      _abort('grade row "$id" has `hardestRung = $rung`, which is neither an '
          'integer nor null.');
    }
    final outcome = record['outcome'];

    final row = GradeRow(
      id: id,
      graded: graded,
      outcome: outcome is String ? outcome : null,
      hardestRung: rung is int ? rung : null,
    );
    (graded ? rows : notGraded).add(row);
  }

  if (rows.isEmpty && notGraded.isEmpty) {
    _abort('the grades stream carries no kind=grade rows.');
  }
  return GradeStream(rows, notGraded);
}

// ── THE COMPARISON ────────────────────────────────────────────────────────

/// One record whose re-derived rung does not match its stored `r`.
class Disagreement {
  const Disagreement({
    required this.id,
    required this.bucket,
    required this.stored,
    required this.reDerived,
    required this.outcome,
  });

  final String id;
  final String bucket;
  final int stored;

  /// Null when the re-grade produced no rung at all (the record did not solve
  /// on re-grade). Still a disagreement — see [GradeRow.hardestRung].
  final int? reDerived;
  final String? outcome;

  @override
  String toString() => reDerived == null
      ? '$id [$bucket]: stored r=$stored, re-grade produced NO RUNG '
          '(outcome=${outcome ?? 'unknown'})'
      : '$id [$bucket]: stored r=$stored, re-derived $reDerived';
}

/// The scored outcome.
class Check8Result {
  Check8Result({
    required this.disagreements,
    required this.compared,
    required this.notGraded,
    required this.agreementsByBucket,
    required this.notGradedByBucket,
  });

  final List<Disagreement> disagreements;

  /// The population actually compared — graded rows joined to a stored `r`.
  final int compared;

  /// Rows phase B never adjudicated unique, so phase C never graded them.
  final int notGraded;

  /// ⛔ DIAGNOSTIC, NOT A BAR.
  final Map<String, int> agreementsByBucket;

  /// ⛔ DIAGNOSTIC, NOT A BAR.
  final Map<String, int> notGradedByBucket;

  bool get passed => disagreements.isEmpty;

  /// True when fewer rows reached phase C than the nominal sample.
  bool get reducedPopulation => compared < kNominalSampleSize;
}

/// Joins on id and compares. Aborts on an id no listed pack contains.
Check8Result compareRungs(GradeStream grades, StoredRungs stored) {
  final disagreements = <Disagreement>[];
  final agreementsByBucket = <String, int>{};
  final notGradedByBucket = <String, int>{};

  String bucketOf(String id) {
    final bucket = stored.bucketById[id];
    if (bucket == null) {
      // ⛔ CHAIN CORRUPTION, NOT A DISAGREEMENT. A grades row naming a record
      // no listed pack holds means the grades file and the pool are not the
      // same artifact. Counting it as a rung failure would let a mismatched
      // input read as a grader alarm.
      _abort('grades row "$id" names a record that NO LISTED PACK contains. '
          'The grades file and the pool are not the same artifact — this is '
          'chain corruption, not a rung disagreement.');
    }
    return bucket;
  }

  for (final row in grades.notGraded) {
    final bucket = bucketOf(row.id);
    notGradedByBucket[bucket] = (notGradedByBucket[bucket] ?? 0) + 1;
  }

  var compared = 0;
  for (final row in grades.rows) {
    final bucket = bucketOf(row.id);
    final storedRung = stored.rungById[row.id]!;
    compared++;

    if (row.hardestRung == storedRung) {
      agreementsByBucket[bucket] = (agreementsByBucket[bucket] ?? 0) + 1;
      continue;
    }
    disagreements.add(Disagreement(
      id: row.id,
      bucket: bucket,
      stored: storedRung,
      reDerived: row.hardestRung,
      outcome: row.outcome,
    ));
  }

  return Check8Result(
    disagreements: disagreements,
    compared: compared,
    notGraded: grades.notGraded.length,
    agreementsByBucket: agreementsByBucket,
    notGradedByBucket: notGradedByBucket,
  );
}

/// The report, as lines. Returned rather than printed so it is testable.
List<String> formatReport(Check8Result result) {
  final out = <String>[
    '',
    '════════════════════════════════════════════════════════════',
    'PG4 CHECK 8 — RUNG CORRECTNESS',
    '════════════════════════════════════════════════════════════',
    '',
    '  population compared : ${result.compared}',
    '  disagreements       : ${result.disagreements.length}   ⛔ BAR = 0',
    '',
  ];

  if (result.reducedPopulation) {
    out.addAll([
      '  ⚠️ REDUCED POPULATION — scored on ${result.compared}, not '
          '$kNominalSampleSize.',
      '     ${result.notGraded} sampled rows never reached phase C (phase B did',
      '     not return UniqueSolution). Check 8\'s population IS check 3\'s pass',
      '     set, so a short population means CHECK 3 HAS ALREADY FAILED. This',
      '     check is scored on what actually graded, with N stated — never',
      '     silently against $kNominalSampleSize.',
      '',
    ]);
  }

  out.addAll([
    '  ── DIAGNOSTICS (⛔ NOT BARS — the eight bars are locked in',
    '     docs/pg4_prediction.md and none of them is per-bucket) ──',
    '',
    '     agreements by bucket:',
  ]);
  final buckets = <String>{
    ...result.agreementsByBucket.keys,
    ...result.notGradedByBucket.keys,
  }.toList()
    ..sort();
  for (final bucket in buckets) {
    final agreed = result.agreementsByBucket[bucket] ?? 0;
    final skipped = result.notGradedByBucket[bucket] ?? 0;
    out.add('       ${bucket.padRight(14)} agreed $agreed, not-graded $skipped');
  }
  out.add('');

  if (result.passed) {
    out.addAll([
      '  ✅ CHECK 8 PASSED — 0 disagreements of ${result.compared}.',
      '',
      '     ⚠️ What this does NOT establish: order-invariance in general. This',
      '        check cannot measure order-differing coverage at all — canonical',
      '        order is the only order shipped bytes carry. The zero bar rests',
      '        on the order probe\'s 188/188, not on this run.',
    ]);
  } else {
    out.addAll([
      '  ⛔ CHECK 8 FAILED — ${result.disagreements.length} disagreement(s).',
      '',
      '     RED RUN, NOT A RABBIT HOLE. This is kicked to a grader/T',
      '     investigation as separate work with its own review. PG4 REFUSES;',
      '     IT DOES NOT DIAGNOSE. Do not explore this inside PG4.',
      '',
    ]);
    for (final d in result.disagreements) {
      out.add('       $d');
    }
  }

  out.addAll(['', '════════════════════════════════════════════════════════════']);
  return out;
}

// ── IO LAYER ──────────────────────────────────────────────────────────────

Map<String, dynamic> _readJsonObject(File file, String what) {
  if (!file.existsSync()) _abort('no $what at ${file.path}');
  final Object? decoded;
  try {
    decoded = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    _abort('$what at ${file.path} is not valid JSON: ${e.message}');
  }
  if (decoded is! Map<String, dynamic>) {
    _abort('$what at ${file.path} is not a JSON object');
  }
  return decoded;
}

/// Reads every MANIFEST-LISTED pack.
///
/// ⛔ THE MANIFEST IS THE POOL. 388 pack files sit beside 187 listed ones; the
/// unlisted remainder is PG3 reserve and is never opened.
List<Map<String, dynamic>> readListedPacks(String poolOut) {
  final manifest =
      _readJsonObject(File('$poolOut/manifest.json'), 'the manifest');
  final entries = manifest['packs'];
  if (entries is! List || entries.isEmpty) {
    _abort('the manifest lists no packs.');
  }

  final packs = <Map<String, dynamic>>[];
  for (final raw in entries) {
    if (raw is! Map<String, dynamic>) _abort('a manifest entry is not an object');
    final relative = raw['file'];
    if (relative is! String) _abort('a manifest entry has no string `file`');
    packs.add(_readJsonObject(File('$poolOut/$relative'), 'pack $relative'));
  }
  return packs;
}

Never _usage(String problem) {
  stdout.writeln('');
  stdout.writeln('  ⛔ $problem');
  stdout.writeln('');
  stdout.writeln('  usage:');
  stdout.writeln('    dart run --enable-asserts tool/pg4_check8.dart \\');
  stdout.writeln('      --pool-out <dir> --grades <phase-C grades.jsonl>');
  stdout.writeln('');
  stdout.writeln('  ⛔ BOTH ARE REQUIRED AND NEITHER HAS A DEFAULT. A default '
      'would decouple');
  stdout.writeln('     the comparison from the artifact under test, which is '
      'the exact failure');
  stdout.writeln('     the no-default discipline exists to prevent.');
  stdout.writeln('');
  exit(1);
}

void main(List<String> argv) {
  final values = <String, String>{};
  for (int i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (!token.startsWith('--')) _usage('unexpected positional "$token"');
    // ⚠️ THE ONLY `substring` IN THIS FILE, AND IT IS ON A CLI FLAG, NOT AN ID.
    // Named here because `grep -n "substring" tool/pg4_check8.dart` is how the
    // no-id-parsing claim is audited, and an unexplained hit would either read
    // as a violation or teach the reader to skim past the next one.
    final key = token.substring(2);
    if (i + 1 >= argv.length) _usage('--$key needs a value');
    values[key] = argv[++i];
  }
  for (final key in values.keys) {
    if (!const {'pool-out', 'grades'}.contains(key)) {
      _usage('unknown option --$key');
    }
  }

  final poolOut = values['pool-out'];
  if (poolOut == null) _usage('--pool-out is required');
  final gradesPath = values['grades'];
  if (gradesPath == null) _usage('--grades is required');

  try {
    stdout.writeln('');
    stdout.writeln('  reading stored `r` from : $poolOut/manifest.json');
    stdout.writeln('  reading re-grades from  : $gradesPath');

    final stored = collectStoredRungs(readListedPacks(poolOut));
    stdout.writeln('  stored records scanned  : ${stored.recordCount}');

    final gradesFile = File(gradesPath);
    if (!gradesFile.existsSync()) _abort('no grades file at $gradesPath');
    final grades = parseGradeStream(gradesFile.readAsLinesSync());

    final result = compareRungs(grades, stored);
    formatReport(result).forEach(stdout.writeln);

    // 0 green, 2 red, 1 abort — a RED RUN and a REFUSAL are different events
    // and a caller must be able to tell them apart.
    exit(result.passed ? 0 : 2);
  } on Check8Abort catch (abort) {
    stdout.writeln('');
    stdout.writeln('  ⛔ CHECK 8 ABORTED — nothing was compared.');
    stdout.writeln('     ${abort.message}');
    stdout.writeln('');
    stdout.writeln('     ⚠️ AN ABORT IS NOT A DISAGREEMENT AND NOT A PASS. '
        'Check 8 did not run.');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    exit(1);
  }
}
