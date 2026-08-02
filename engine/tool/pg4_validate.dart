import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:killer_engine/engine.dart';

// ⭐ ONE DEFINITION OF THE DIGEST. `contentHash` is imported rather than
// reimplemented: a second sha256-128 would be a second definition of the one
// algorithm whose entire value is that it never moves.
import 'pg3_pack.dart' show contentHash;

// ═══════════════════════════════════════════════════════════════════════════
// PG4 — TIER 1 VALIDATOR. Checks 1, 2, 5 and `h`, over the WHOLE POOL.
//
//   dart run --enable-asserts tool/pg4_validate.dart --pool-out ../pool/out
//
// ── SCOPE — EVERY PACK ON DISK, LISTED AND RESERVE ────────────────────────
//
// ⛔ THE OPPOSITE RULE FROM pack_dump's, AND DELIBERATELY SO. `pack_dump`
// samples the 187 LISTED packs because check 3 asks about what SHIPS. This
// tool walks all 388 because a defect sitting in a RESERVE pack is LATENT: it
// surfaces at a future top-up, far from the context needed to diagnose it. The
// checks cost microseconds, so sampling would trade information for nothing.
// Same reasoning phase E already applies to id uniqueness.
//
// ── ⛔ WHAT THIS TOOL DOES NOT OWN ────────────────────────────────────────
//
//   * CHECKS 6 AND 7 (global id uniqueness, duplicate content) are
//     `tool/pg3_manifest.dart`'s, RE-RUN rather than reimplemented — PG1's
//     one-definition-one-parser discipline. Verify by absence: there is no
//     cross-pack id set and no duplicate-`h` map anywhere in this file.
//   * CHECK 3 (uniqueness) is CP-SAT's, via `tool/pack_dump.dart`. Nothing
//     here adjudicates anything, and `KillerSolver` is never constructed.
//   * CHECK 4 (drift tripwire) is SHARD REPLAY. ⛔ Recomputing `h` from the
//     stored `p`, which this tool DOES do, proves only that the hash is
//     self-consistent with bytes already on disk. It says NOTHING about
//     whether the pipeline still produces those bytes. The two must never be
//     collapsed, which is why `h` is reported under its own name and never as
//     check 4.
//
// ── ⭐ THE ROUND TRIP HERE IS THE REAL CHECK 1 ────────────────────────────
//
// `pack_dump` runs a dump-local round-trip self-check over its ~600 sampled
// records and is explicitly NOT check 1. THIS is check 1: every record in the
// pool, and it additionally asserts the puzzle CONSTRUCTS and that
// `isCompletePartition` holds. A green run here discharges check 1; a green
// pack_dump does not.
//
// ── ⛔ COLLECT, NEVER FIRST-ABORT ─────────────────────────────────────────
//
// The whole point of a whole-pool validator is the failure SET. Stopping at
// the first bad record reports one defect and hides the rest — which turns one
// re-fill into several, since the second defect is only discovered after the
// first is fixed and the pool rebuilt. So every check runs on every record,
// failures accumulate, and the report is grouped by check with counts first.
//
// ⚠️ COLLECTING IS NOT TOLERATING. Any failure at all exits non-zero.
//
// ⚠️ AND A RECORD IS NOT A CHECK. When `p` does not decode, checks 2 and 5
// CANNOT run against that record — they are reported NOT RUN for it, never as
// having passed. Silence there would read as a pass, the same rule that makes
// zero coverage a failure rather than a green.
//
// ── ⛔ NO RANDOMNESS ──────────────────────────────────────────────────────
//
// `dart:math` is not imported. Validation is a total walk in a deterministic
// order; there is nothing to sample and nothing to seed.
// ═══════════════════════════════════════════════════════════════════════════

/// The four check labels. Exactly four, because PG1 defines exactly these here
/// — record-schema defects fold into check 1's "well-formed" umbrella rather
/// than inventing a fifth category the guard does not name.
const String kCheck1 = 'check 1 (well-formed)';
const String kCheck2 = 'check 2 (solution consistency)';
const String kCheck5 = 'check 5 (checked redundancies)';
const String kCheckH = 'h (hash self-consistency — NOT check 4)';

const List<String> kAllChecks = [kCheck1, kCheck2, kCheck5, kCheckH];

const Kpz1 _kpz1 = Kpz1();
const TierTable _tierTable = TierTable();

/// One failed assertion, attributed to the record it fired on.
class Failure {
  Failure({
    required this.packId,
    required this.recordId,
    required this.check,
    required this.detail,
  });

  final String packId;
  final String recordId;
  final String check;
  final String detail;

  @override
  String toString() => '$packId / $recordId — $detail';
}

/// How many records each check ACTUALLY RAN ON.
///
/// ⭐ Tracked per check rather than as one total, because the totals differ and
/// a single number would overstate the weakest one. A check whose count is zero
/// is reported as FAILED TO TEST, never as green.
class Coverage {
  int packsWalked = 0;
  int recordsRead = 0;

  final Map<String, int> ran = {for (final check in kAllChecks) check: 0};

  /// Records where check 2's GIVENS clause had anything to compare.
  ///
  /// ⚠️ REPORTED SEPARATELY BECAUSE IT IS MUCH SMALLER. `givens` is 0 outside
  /// 9x9 Easy, so on every other pack the clause is vacuously satisfied.
  /// Folding it into check 2's count would claim ~84,581 records of given-mask
  /// coverage when the real figure is the 9x9 Easy population.
  int givensClauseRan = 0;

  void ranOn(String check) => ran[check] = (ran[check] ?? 0) + 1;
}

/// A pack's own metadata, read once and applied to every record in it.
class PackContext {
  PackContext({
    required this.packId,
    required this.config,
    required this.tier,
    required this.givens,
  });

  final String packId;
  final GridConfig config;
  final String tier;

  /// -1 when the pack's `givens` field is absent or not an integer, which is
  /// itself reported as a check-5 failure. A sentinel rather than a default,
  /// so every record then fails the nibble-count comparison loudly instead of
  /// silently matching a fabricated 0.
  final int givens;
}

// ── PER-RECORD VALIDATION ──────────────────────────────────────────────────

/// Runs checks 1, 2, 5 and `h` against one record, appending every failure.
///
/// ⛔ RETURNS RATHER THAN THROWS. Every early return below is a case where a
/// LATER check has nothing to run against, and each one leaves that check's
/// coverage counter un-incremented so the report can say NOT RUN rather than
/// imply a pass.
void validateRecord({
  required PackContext pack,
  required Map<String, dynamic> record,
  required Coverage coverage,
  required List<Failure> failures,
}) {
  final recordId = record['id'] is String ? record['id'] as String : '<no id>';

  void fail(String check, String detail) => failures.add(Failure(
        packId: pack.packId,
        recordId: recordId,
        check: check,
        detail: detail,
      ));

  // ── RECORD SCHEMA — folded into check 1's well-formed umbrella ──────────
  coverage.ranOn(kCheck1);
  if (record['id'] is! String) {
    fail(kCheck1, 'record has no string "id"');
  }
  final rawP = record['p'];
  if (rawP is! String) {
    fail(kCheck1, 'record has no string "p" — checks 2/5/h NOT RUN');
    return;
  }

  final Uint8List canonical;
  try {
    canonical = base64.decode(rawP);
  } on FormatException catch (bad) {
    fail(kCheck1, '"p" is not valid base64 ($bad) — checks 2/5/h NOT RUN');
    return;
  }

  // ── h — runs on the BYTES, so it survives a decode failure ──────────────
  coverage.ranOn(kCheckH);
  final storedHash = record['h'];
  if (storedHash is! String) {
    fail(kCheckH, 'record has no string "h"');
  } else {
    final recomputed = contentHash(canonical);
    if (recomputed != storedHash) {
      fail(
          kCheckH,
          'stored h "$storedHash" but the bytes hash to "$recomputed" — the '
          'stored hash was taken over different bytes than the ones shipped');
    }
  }

  // ── CHECK 1 — decode, construct, tile, round-trip ───────────────────────
  final KillerPuzzle puzzle;
  try {
    puzzle = _kpz1.decode(canonical);
  } on FormatException catch (bad) {
    fail(kCheck1, '"p" did not decode ($bad) — checks 2/5 NOT RUN');
    return;
  }

  if (!puzzle.isCompletePartition) {
    fail(
        kCheck1,
        'the cages do not tile the grid '
        '(coversAllCells=${puzzle.coversAllCells}, '
        'sumTotal=${puzzle.totalCageSum}, '
        'expected ${puzzle.config.size * puzzle.config.regionSum})');
  }

  // ⭐ THE REAL CHECK 1 ROUND TRIP — whole pool, not pack_dump's sample.
  final reEncoded = base64.encode(_kpz1.encode(puzzle));
  if (reEncoded != rawP) {
    fail(
        kCheck1,
        'ROUND TRIP FAILED — re-encoding the decoded puzzle did not reproduce '
        '"p". The stored content hash was taken over bytes that do not '
        'round-trip, most likely because the cages are not in canonical order');
  }

  // ── CHECK 5 — the checked redundancies ──────────────────────────────────
  coverage.ranOn(kCheck5);
  final i = record['i'];
  if (i is! int) {
    fail(kCheck5, 'record has no integer "i"');
  } else {
    // ⛔ `i` is the COORDINATE INDEX read from the record. It is never inferred
    // from the record's position in the puzzles array — gaps in `i` are legal.
    final expected = formatPuzzleId(pack.packId, i);
    if (recordId != expected) {
      fail(kCheck5, 'id "$recordId" but (packId, i=$i) formats to "$expected"');
    }
  }

  if (puzzle.config != pack.config) {
    fail(
        kCheck5,
        'record geometry ${puzzle.config} disagrees with pack geometry '
        '${pack.config}');
  }

  final nibbles = countGivenNibbles(canonical, puzzle.config);
  if (nibbles != pack.givens) {
    fail(kCheck5,
        'record encodes $nibbles givens but the pack declares ${pack.givens}');
  }

  final r = record['r'];
  if (r is! int) {
    fail(kCheck5, 'record has no integer "r"');
  } else {
    final derived = _tierTable.tierFor(r, puzzle.config);
    if (derived.name != pack.tier) {
      fail(
          kCheck5,
          'r=$r re-derives tier "${derived.name}" but the pack is '
          '"${pack.tier}"');
    }
  }

  // ── CHECK 2 — solution consistency, element-wise ─────────────────────────
  final rawS = record['s'];
  if (rawS is! String) {
    fail(kCheck2, 'record has no string "s" — check 2 NOT RUN');
    return;
  }
  final Board solution;
  try {
    solution = _kpz1.unpackCells(
      base64.decode(rawS),
      puzzle.config,
      allowEmpty: false,
    );
  } on FormatException catch (bad) {
    fail(kCheck2, '"s" did not unpack ($bad)');
    return;
  }
  coverage.ranOn(kCheck2);

  if (!solution.isComplete) {
    fail(kCheck2, 'the stored solution has empty cells');
  }
  if (!solution.isSolved) {
    fail(kCheck2,
        'the stored solution violates classic row/column/box constraints');
  }

  // ⭐ THE CAGE CLAUSE — what classic validation structurally cannot see. Both
  // halves are checked: a repeated digit inside a cage is illegal EVEN IF the
  // total is right, so a sum-only check would pass a broken solution.
  for (int k = 0; k < puzzle.cages.length; k++) {
    final cage = puzzle.cages[k];
    var total = 0;
    final seen = <int>{};
    var repeated = false;
    for (final (row, col) in cage.cells) {
      final v = solution.valueAt(row, col);
      total += v;
      if (!seen.add(v)) repeated = true;
    }
    if (total != cage.sum) {
      fail(kCheck2, 'cage $k sums to $total in the solution, target ${cage.sum}');
    }
    if (repeated) {
      fail(kCheck2, 'cage $k repeats a digit in the solution');
    }
  }

  // Givens agreement. Counted separately: outside 9x9 Easy there are no givens,
  // so this clause is vacuous and must not inflate check 2's coverage.
  if (pack.givens > 0) coverage.givensClauseRan++;
  for (int row = 0; row < puzzle.config.size; row++) {
    for (int col = 0; col < puzzle.config.size; col++) {
      final given = puzzle.board.valueAt(row, col);
      if (given == 0) continue;
      final actual = solution.valueAt(row, col);
      if (given != actual) {
        fail(kCheck2,
            'given ($row,$col)=$given but the solution holds $actual there');
      }
    }
  }
}

/// Non-zero `givenGrid` nibbles in an encoded blob.
///
/// Read off the ENCODED BYTES rather than off the board, because it is the
/// encoding that check 5 compares against `pack.givens`.
int countGivenNibbles(List<int> canonical, GridConfig config) {
  final n = config.totalCells;
  final offset = canonical.length - ((n + 1) ~/ 2);
  var count = 0;
  for (int i = 0; i < n; i++) {
    final b = canonical[offset + (i >> 1)];
    final v = i.isEven ? (b >> 4) & 0x0F : b & 0x0F;
    if (v != 0) count++;
  }
  return count;
}

// ── PER-PACK VALIDATION ────────────────────────────────────────────────────

/// Validates one whole pack, appending every failure it finds.
void validatePack({
  required Map<String, dynamic> packJson,
  required Coverage coverage,
  required List<Failure> failures,
}) {
  final packId = '${packJson['packId']}';
  final boxRows = packJson['boxRows'];
  final boxCols = packJson['boxCols'];
  final records = packJson['puzzles'];

  if (boxRows is! int || boxCols is! int) {
    failures.add(Failure(
        packId: packId,
        recordId: '<pack>',
        check: kCheck5,
        detail: 'pack boxRows/boxCols are not integers — pack NOT VALIDATED'));
    return;
  }
  if (records is! List) {
    failures.add(Failure(
        packId: packId,
        recordId: '<pack>',
        check: kCheck1,
        detail: 'pack "puzzles" is not a list — pack NOT VALIDATED'));
    return;
  }

  final declaredCount = packJson['count'];
  if (declaredCount is! int || declaredCount != records.length) {
    failures.add(Failure(
        packId: packId,
        recordId: '<pack>',
        check: kCheck5,
        detail: 'pack declares count=$declaredCount but holds '
            '${records.length} records'));
  }

  final givens = packJson['givens'];
  final pack = PackContext(
    packId: packId,
    config: GridConfig(boxRows, boxCols),
    tier: '${packJson['tier']}',
    givens: givens is int ? givens : -1,
  );
  if (givens is! int) {
    failures.add(Failure(
        packId: packId,
        recordId: '<pack>',
        check: kCheck5,
        detail: 'pack "givens" is not an integer'));
  }

  coverage.packsWalked++;
  for (final raw in records) {
    if (raw is! Map<String, dynamic>) {
      failures.add(Failure(
          packId: packId,
          recordId: '<malformed>',
          check: kCheck1,
          detail: 'a puzzles[] entry is not a JSON object'));
      continue;
    }
    coverage.recordsRead++;
    validateRecord(
      pack: pack,
      record: raw,
      coverage: coverage,
      failures: failures,
    );
  }
}

/// Check 5's MANIFEST clause: `min`/`maxPackFormatVersion` are DERIVED, so they
/// must match the packs actually listed.
///
/// ⛔ Only the version summary. Id uniqueness and duplicate content are
/// `pg3_manifest.dart`'s and are deliberately absent from this file.
List<Failure> validateManifestVersions({
  required Map<String, dynamic> manifest,
  required List<int> listedPackFormatVersions,
}) {
  final failures = <Failure>[];
  if (listedPackFormatVersions.isEmpty) return failures;

  var lo = listedPackFormatVersions.first;
  var hi = listedPackFormatVersions.first;
  for (final v in listedPackFormatVersions) {
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }

  void check(String field, int actual) {
    final declared = manifest[field];
    if (declared != actual) {
      failures.add(Failure(
          packId: '<manifest>',
          recordId: '<manifest>',
          check: kCheck5,
          detail: '$field is $declared but the listed packs span $lo..$hi'));
    }
  }

  check('minPackFormatVersion', lo);
  check('maxPackFormatVersion', hi);
  return failures;
}

// ── REPORT ─────────────────────────────────────────────────────────────────

/// Groups failures by check and prints counts first, then a bounded sample.
///
/// ⚠️ BOUNDED ON PURPose: a pool-wide defect would otherwise print 84,581
/// lines and bury the summary that matters. The COUNT is complete; the listing
/// is a sample, and says so.
int report(Coverage coverage, List<Failure> failures, {int sampleSize = 20}) {
  stdout.writeln('');
  stdout.writeln('── coverage — what actually ran ────────────────────────────');
  stdout.writeln('  packs walked    ${coverage.packsWalked}');
  stdout.writeln('  records read    ${coverage.recordsRead}');
  for (final check in kAllChecks) {
    stdout.writeln('  ran ${check.padRight(44)} ${coverage.ran[check]}');
  }
  stdout.writeln('  of which, records with a non-empty given mask '
      '(check 2 givens clause): ${coverage.givensClauseRan}');

  // ⛔ A CHECK THAT NEVER RAN IS A FAILURE TO TEST, NOT A PASS.
  final neverRan = [
    for (final check in kAllChecks)
      if ((coverage.ran[check] ?? 0) == 0) check,
  ];

  final byCheck = <String, List<Failure>>{
    for (final check in kAllChecks) check: [],
  };
  for (final failure in failures) {
    byCheck.putIfAbsent(failure.check, () => []).add(failure);
  }

  stdout.writeln('');
  stdout.writeln('── failures by check ───────────────────────────────────────');
  for (final check in byCheck.keys) {
    final found = byCheck[check]!;
    stdout.writeln('  ${check.padRight(44)} ${found.length}');
  }

  for (final check in byCheck.keys) {
    final found = byCheck[check]!;
    if (found.isEmpty) continue;
    stdout.writeln('');
    stdout.writeln('  $check — ${found.length} failure(s):');
    for (final failure in found.take(sampleSize)) {
      stdout.writeln('    $failure');
    }
    if (found.length > sampleSize) {
      stdout.writeln('    ... and ${found.length - sampleSize} more '
          '(the COUNT above is complete; this listing is a sample)');
    }
  }

  stdout.writeln('');
  if (neverRan.isNotEmpty) {
    stdout.writeln('  ⛔ FAILED TO TEST — these checks ran on ZERO records:');
    for (final check in neverRan) {
      stdout.writeln('     $check');
    }
    stdout.writeln('     A check that never ran is not a check that passed.');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    return 1;
  }

  if (failures.isNotEmpty) {
    stdout.writeln('  ⛔ ${failures.length} FAILURE(S). The pool is NOT '
        'validated.');
    stdout.writeln('     Every record was checked — this is the FULL failure '
        'set, not the first');
    stdout.writeln('     defect found. Fix them together; one re-fill, not '
        'several.');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    return 1;
  }

  stdout.writeln('  ✅ CHECKS 1, 2, 5 AND h PASS across '
      '${coverage.recordsRead} records in ${coverage.packsWalked} packs.');
  stdout.writeln('');
  stdout.writeln('  ⚠️ THIS DISCHARGES CHECK 1, 2, 5 AND h ONLY.');
  stdout.writeln('     Check 3 (uniqueness) is CP-SAT\'s, via pack_dump.');
  stdout.writeln('     Check 4 (drift) is SHARD REPLAY — recomputing h here '
      'proves only that the');
  stdout.writeln('     hash matches bytes ALREADY ON DISK, never that the '
      'pipeline still makes them.');
  stdout.writeln('     Checks 6 and 7 are pg3_manifest.dart\'s.');
  stdout.writeln('════════════════════════════════════════════════════════════');
  return 0;
}

// ── CLI ────────────────────────────────────────────────────────────────────

const String _usageText = '''
usage: dart run --enable-asserts tool/pg4_validate.dart --pool-out <path>

Walks EVERY pack on disk (listed AND reserve) and runs PG4 checks 1, 2, 5
and h over every record. Collects the full failure set; exits non-zero if
any check failed or if any check ran on zero records.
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
    values[key] = argv[++i];
  }
  for (final key in values.keys) {
    if (key != 'pool-out') _usage('unknown option --$key');
  }
  final poolOut = values['pool-out'];
  if (poolOut == null) _usage('--pool-out is required');

  stdout.writeln('══ PG4 TIER 1 — checks 1, 2, 5, h over the WHOLE POOL ══════');
  stdout.writeln('⛔ EVERY pack on disk, listed AND reserve: a defect in a');
  stdout.writeln('   reserve pack is latent until a top-up surfaces it far');
  stdout.writeln('   from its cause.');
  stdout.writeln('');

  final packsDir = Directory('$poolOut/packs');
  if (!packsDir.existsSync()) {
    stdout.writeln('  no packs directory at ${packsDir.path}');
    exit(2);
  }

  final packFiles = packsDir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    // Deterministic order, so two runs report in the same sequence.
    ..sort((a, b) => a.path.compareTo(b.path));

  final coverage = Coverage();
  final failures = <Failure>[];
  final listedVersions = <int>[];

  for (final file in packFiles) {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map<String, dynamic>) {
      failures.add(Failure(
          packId: file.path.split('/').last,
          recordId: '<pack>',
          check: kCheck1,
          detail: 'pack file is not a JSON object — pack NOT VALIDATED'));
      continue;
    }
    if (decoded['formatVersion'] is int) {
      listedVersions.add(decoded['formatVersion'] as int);
    }
    validatePack(
      packJson: decoded,
      coverage: coverage,
      failures: failures,
    );
  }

  final manifestFile = File('$poolOut/manifest.json');
  if (manifestFile.existsSync()) {
    final manifest = jsonDecode(manifestFile.readAsStringSync());
    if (manifest is Map<String, dynamic>) {
      failures.addAll(validateManifestVersions(
        manifest: manifest,
        listedPackFormatVersions: listedVersions,
      ));
    }
  }

  exit(report(coverage, failures));
}
