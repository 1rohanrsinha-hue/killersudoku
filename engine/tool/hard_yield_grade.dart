import 'dart:convert';
import 'dart:io';

import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// HARD-YIELD RUN — PHASE C: GRADE.
//
// Reads PHASE B's verdict file and grades ONLY what CP-SAT returned
// UniqueSolution, using our own Grader. This is where the tier comes from, and
// it is the only place it could come from.
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts tool/hard_yield_grade.dart <verdicts.jsonl> [out]
//
// ── ⭐ WHY THIS READS PHASE B's FILE AND NOT PHASE A's ──────────────────────
//
// Phase B carries the puzzle payload FORWARD onto every verdict row precisely
// so this phase reads ONE file. Joining a verdict file to a candidate file on
// an id would introduce a mis-pairing failure mode — grade puzzle X against
// verdict Y — that no amount of care downstream can detect, because both rows
// would look perfectly well-formed. One file, no join, no mis-pair.
//
// ── ⭐ TIER IS OURS, AND ONLY OURS (CLAUDE.md invariant #3) ─────────────────
//
// Difficulty is the hardest technique the solve REQUIRED, measured by our rung
// ladder on our CandidateGrid. CP-SAT answered exactly one question — how many
// solutions — and was never asked for a tier, because no external solver can
// supply ours. That division is the whole reason the pipeline splits here.
//
// ⚠️ CP-SAT IS A BUILD-TIME TOOL. It decided uniqueness offline in phase B.
// Nothing ships, `engine/` stays pure Dart, and this file does not import,
// invoke or depend on it in any way — it reads a JSON file phase B wrote.
//
// ── ⭐ UNIQUENESS BEFORE GRADING — A CORRECTNESS ORDERING, PRESERVED ────────
//
// `KillerGenerator` runs GATE 1 (uniqueness) strictly before GATE 2 (grading)
// because Grader's verdict is only DEFINED on inputs pure deduction can
// complete: on a non-unique puzzle no sound technique can place a digit that
// differs between two valid solutions, so grading returns Stalled regardless
// of what the cages say. Splitting the pipeline across three processes does
// NOT relax that — it is why this file grades ONLY UniqueSolution rows and
// merely COUNTS the rest. Grading a MultipleSolutions row would produce a
// meaningless Stalled and silently poison the histogram.
//
// ── ⛔ CONSUME ONLY, w.r.t. engine/lib ──────────────────────────────────────
//
//   * NO KillerGenerator, NO KillerSolver, NO SolvedGridBuilder. This file
//     grades already-adjudicated puzzles and nothing else. Unlike phase A it
//     does not deep-import src/ at all — it needs only the barrel.
//   * NO randomness. `dart:math` is not imported, so there is no `Random` to
//     construct: grading is deterministic and this file is structurally
//     incapable of drawing anything.
//   * The FROZEN pair is not touched, imported or reachable from here. After
//     this lands, this must still print NOTHING:
//       git diff --stat de61f3b -- engine/lib/src/cage_partitioner.dart \
//                                  engine/lib/src/cage_size_profile.dart
//
// ── ⛔ STILL NOT POOL INVENTORY ─────────────────────────────────────────────
//
// A row that reaches the end of this phase is CP-SAT-adjudicated AND
// our-graded. It is still NOT servable: uniqueness was decided by a build-time
// tool, not by our Killer-aware checker, so "verified for SERVING by our
// engine" remains false. And this is NOT the PG1 pack format. Both labels ride
// on the envelope AND on every row.
//
// ── ⚠️ Stalled AND Contradiction ARE NOT THE SAME FINDING ──────────────────
//
// They are handled deliberately differently, and conflating them would hide
// the headline:
//
//   Stalled       EXPECTED, and one of this run's most valuable numbers.
//                 Uniqueness does not imply deducibility by OUR ladder — rung
//                 6 (chains) does not exist, so any puzzle needing it stalls
//                 BY DESIGN, and `KillerGenerator` itself counts stalled as a
//                 routine reject. It is a tier-histogram row, never an error.
//                 It reduces the usable yield, which is exactly why it must be
//                 counted rather than warned about.
//
//   Contradiction A HARD FAILURE. CP-SAT proved at least one solution exists;
//                 a contradiction means our grader left a cell with no
//                 possible digit. A SOUND elimination can never remove the
//                 true solution's digit from a cell, so this means either a
//                 technique is unsound or the two systems are looking at
//                 different puzzles across the JSON seam. Same class as the
//                 board-mismatch gate below.
//
// ── THE LOUD GATE: CROSS-SOLVER AGREEMENT ──────────────────────────────────
//
// For every candidate that grades Solved, the Grader's completed board MUST
// equal the stored solution — the solved grid the cage sums were computed
// from. This is the same check `KillerGenerator` makes with a StateError, and
// it is the strongest correctness signal in the whole pipeline because it
// crosses BOTH seams at once: our grader against our partitioner, over a JSON
// round trip that CP-SAT also read.
//
// ⚠️ Board has NO `operator ==` — comparing two Boards with `==` is identity
// and is false for distinct instances. The comparison is element-wise over
// `toCellList()`, exactly as `KillerGenerator._sameBoard` does. A `==` here
// would fire on every success and look loud while testing nothing.
//
// ⚠️ A GATE THAT NEVER RAN IS NOT A GATE THAT PASSED. If nothing was
// comparable, coverage is zero and that is a failure, not a clean run.
//
// ── NOTHING ABOUT COST IS ASSERTED ─────────────────────────────────────────
//
// PG0's rule. Tier counts, yields and timings are OBSERVED and PRINTED. The
// only non-zero exits are the correctness gates.
//
// Exit codes: 0 clean, 1 any gate failure or unreadable input.
// ═══════════════════════════════════════════════════════════════════════════

/// Rides on the envelope AND on every row.
///
/// ⚠️ IT GAINED A CLAUSE AND KEPT ONE. Phase B's label said
/// "CP-SAT-adjudicated"; this adds "our-graded", because the tier is now real
/// and measured by our ladder. What does NOT change is "not verified for
/// SERVING by our engine" — grading is not uniqueness verification, and no
/// amount of grading discharges that claim.
const String kLabel =
    'CP-SAT-ADJUDICATED (uniqueness, build-time tool) AND OUR-GRADED (tier, '
    'our rung ladder). NOT pool inventory. NOT verified for SERVING by our '
    'engine. NOT the PG1 pack format.';

/// Bumped when this file's row/envelope shape changes.
const int kOutputSchemaVersion = 1;

/// The verdict string phase B writes for a proven-unique candidate. Matches
/// the engine's own sealed `UniqueSolution` name, which is why `model.py`
/// reuses it verbatim — a string comparison here loses nothing in translation.
const String kUniqueVerdict = 'UniqueSolution';

/// v1 pool volumes from CLAUDE.md's pool scope, used ONLY to project how many
/// candidates a target would cost at the measured yield.
///
/// ⚠️ CARRIED WITH CLAUDE.md's OWN CAVEAT, WHICH IS NOT DECORATION: the
/// tier→volume mapping is recorded POSITIONALLY as given (Easy smallest) and
/// is NOT independently confirmed. CLAUDE.md says to verify it before PG3's
/// run, because a mis-mapped volume is discovered only after multiple
/// process-days. Every projection printed below inherits that caveat.
///
/// ⚠️ Expert is absent deliberately — omitted from v1 on both grid sizes.
const Map<String, int> kPoolTargets = {
  'easy': 1500,
  'medium': 4000,
  'hard': 4000,
};

/// ⚠️ NOT `const`: [Grader]'s constructor is generative (`ladder ??
/// defaultLadder`), so a `const Grader()` does not compile. [TierTable]'s does.
final Grader _grader = Grader();
const TierTable _tierTable = TierTable();

/// Nearest-rank percentile, matching phase A's and `run_spike.py`'s.
///
/// Hand-rolled clamping rather than `dart:math` so this file imports no
/// `dart:math` at all — see the consume-only note about randomness.
double _percentile(List<double> values, double pct) {
  if (values.isEmpty) return 0.0;
  final ordered = List<double>.of(values)..sort();
  var rank = (pct / 100.0 * ordered.length).ceil();
  if (rank < 1) rank = 1;
  if (rank > ordered.length) rank = ordered.length;
  return ordered[rank - 1];
}

double _median(List<double> values) => _percentile(values, 50);

String _ms(double v) => v.toStringAsFixed(3);

/// Element-wise board comparison. See the gate note in the header: `Board`
/// has no value equality, so `==` would be identity and always false here.
bool _sameBoard(Board a, Board b) {
  final x = a.toCellList();
  final y = b.toCellList();
  if (x.length != y.length) return false;
  for (int i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// Exactly what the summary consumes from one graded row — no more.
///
/// Deliberately NOT a mirror of the JSON record: the per-row JSON is written
/// from the raw phase-B row plus these values, and duplicating id/seed/timing
/// fields here would be data nothing reads.
class _Row {
  _Row({
    required this.outcome,
    required this.tier,
    required this.boardMatches,
  });

  /// 'solved' | 'stalled' | 'contradiction'.
  final String outcome;

  /// Null unless [outcome] is 'solved'.
  final String? tier;

  /// Null when not comparable (no stored solution). Coverage, not a pass.
  final bool? boardMatches;
}

Never _die(String message) {
  stdout.writeln('');
  stdout.writeln('  REFUSED: $message');
  exit(1);
}

void main(List<String> args) {
  if (args.isEmpty) {
    stdout.writeln('usage: dart run --enable-asserts '
        'tool/hard_yield_grade.dart <verdicts.jsonl> [outFile]');
    exit(2);
  }

  final input = File(args.first);
  if (!input.existsSync()) _die('no such file: ${input.path}');

  stdout.writeln('══ HARD-YIELD PHASE C — GRADE ══════════════════════════════');
  stdout.writeln('[hyc] in:  ${input.path}');
  stdout.writeln('[hyc] Tier is measured HERE, by our rung ladder '
      '(invariant #3).');
  stdout.writeln('[hyc] $kLabel');
  stdout.writeln('');

  // ── READ AND VALIDATE THE PHASE B FILE ──────────────────────────────────
  final lines = input
      .readAsLinesSync()
      .where((l) => l.trim().isNotEmpty)
      .toList();
  if (lines.isEmpty) _die('${input.path} is empty');

  final records = <Map<String, dynamic>>[];
  for (int i = 0; i < lines.length; i++) {
    // Declared with its final type and assigned exactly once, rather than
    // decoding into an Object? and leaning on promotion — same shape as
    // extract_spike_corpus.dart's round-trip reader, which is the committed
    // precedent for parsing our own JSON back in a tool.
    final Map<String, dynamic> record;
    try {
      final decoded = jsonDecode(lines[i]);
      if (decoded is! Map<String, dynamic>) {
        _die('${input.path}:${i + 1}: expected a JSON object, got '
            '${decoded.runtimeType}');
      }
      record = decoded;
    } on FormatException catch (f) {
      _die('${input.path}:${i + 1}: not valid JSON — $f');
    }
    records.add(record);
  }

  if (records.first['kind'] != 'envelope') {
    _die('${input.path}:1: first line is kind=${records.first['kind']}, '
        'expected "envelope"');
  }
  final envelope = records.first;

  // ⛔ NO TRAILER MEANS PHASE B WAS KILLED. Same completeness discipline as
  // phase A: the trailer is the one thing a killed process cannot write, so
  // its absence is a reliable signal rather than a convention.
  if (records.last['kind'] != 'trailer') {
    _die('${input.path}: last line is kind=${records.last['kind']}, expected '
        '"trailer". A file with no trailer is a PARTIAL phase B run — the '
        'process was killed. REFUSING to grade a truncated population.');
  }
  final trailer = records.last;

  // ⭐ PHASE B's OWN GATE IS RESPECTED STRUCTURALLY, NOT BY CONVENTION.
  // Phase B prints "PHASE B IS RED. Do NOT run phase C" and exits non-zero on
  // a gate failure. Reading that instruction out of the file and enforcing it
  // here is what makes it more than advice: a uniqueness verdict we could not
  // corroborate is not a verdict, so there is nothing legitimate to grade.
  if (trailer['gatePassed'] != true) {
    _die('phase B recorded gatePassed=${trailer['gatePassed']} with failures '
        '${trailer['gateFailures']}. Its uniqueness verdicts are not '
        'corroborated, so grading them would produce a tier histogram over '
        'unproven inputs.');
  }

  final verdictRows = <Map<String, dynamic>>[];
  for (int i = 1; i < records.length - 1; i++) {
    final kind = records[i]['kind'];
    if (kind != 'verdict') {
      _die('${input.path}:${i + 1}: kind=$kind between the envelope and the '
          'trailer, expected "verdict"');
    }
    verdictRows.add(records[i]);
  }

  final declared = trailer['verdictsWritten'];
  if (declared is int && declared != verdictRows.length) {
    _die('${input.path}: ${verdictRows.length} verdict rows but the trailer '
        'records verdictsWritten=$declared — the file is truncated or '
        'interleaved.');
  }

  // ⭐ WHICH PROFILE DREW THIS FILE. Read through phase B's envelope to phase
  // A's, which records it. Needed because stage 2 runs THREE profiles as three
  // separate files: without it, an Easy-profile run's zero Hard keepers print
  // as "NOT PROJECTABLE", which reads as a finding about Hard when this run
  // never targeted Hard at all. Null when the chain is missing (a
  // hand-assembled file), and every use below degrades to the old behaviour.
  final sourceEnvelope = envelope['sourceEnvelope'];
  final targetProfile = sourceEnvelope is Map
      ? sourceEnvelope['difficultyProfile'] as String?
      : null;

  stdout.writeln('[hyc] phase B envelope');
  stdout.writeln('[hyc]   run              ${envelope['run']}');
  stdout.writeln('[hyc]   source file      ${envelope['sourceFile']}');
  stdout.writeln('[hyc]   draw profile     ${targetProfile ?? 'UNKNOWN'}'
      '   ← the TARGET tier of this run; other tiers are byproducts');
  stdout.writeln('[hyc]   time limit       ${envelope['timeLimitSeconds']}s');
  stdout.writeln('[hyc]   source complete  ${envelope['sourceComplete']}');
  stdout.writeln('[hyc]   gate passed      ${trailer['gatePassed']}');
  stdout.writeln('[hyc]   verdict counts   ${trailer['verdictCounts']}');
  if (envelope['sourceComplete'] == false) {
    stdout.writeln('[hyc]   ⚠️⚠️ PHASE A stopped SHORT of its target — the '
        'population is smaller than intended.');
  }
  stdout.writeln('');

  // ── GRADE ONLY THE UNIQUES ──────────────────────────────────────────────
  final outPath = args.length > 1
      ? args[1]
      : '${input.parent.path}/grades_${input.uri.pathSegments.last}';
  final out = File(outPath);
  out.writeAsStringSync('${jsonEncode(<String, dynamic>{
        'kind': 'envelope',
        'outputSchemaVersion': kOutputSchemaVersion,
        'run': 'hard-yield phase C (grading)',
        'writtenBy': 'engine/tool/hard_yield_grade.dart',
        'tierDecidedBy': 'Grader — our rung ladder (CLAUDE.md invariant #3)',
        'gradedPopulation':
            'ONLY rows phase B returned $kUniqueVerdict; every other verdict '
                'is counted and skipped, because a grade is only DEFINED on an '
                'input pure deduction can complete',
        'sourceFile': input.uri.pathSegments.last,
        'sourceEnvelope': envelope,
        'sourceTrailer': trailer,
        'label': kLabel,
        'completenessSignal':
            'a finished file ends with {"kind":"trailer","complete":true}; '
                'no trailer means a PARTIAL run',
      })}\n');

  final skipped = <String, int>{};
  final rows = <_Row>[];
  final parseMsStats = <double>[];
  final gradeMsStats = <double>[];
  final failures = <String>[];

  stdout.writeln('── grading ${verdictRows.length} rows '
      '(only $kUniqueVerdict is graded) ──');

  final runWatch = Stopwatch()..start();
  for (int i = 0; i < verdictRows.length; i++) {
    final row = verdictRows[i];
    final id = '${row['id']}';
    final verdict = '${row['verdict']}';

    if (verdict != kUniqueVerdict) {
      // COUNTED, NOT GRADED. See the correctness-ordering note in the header.
      skipped[verdict] = (skipped[verdict] ?? 0) + 1;
      out.writeAsStringSync(
        '${jsonEncode(<String, dynamic>{
              'kind': 'grade',
              'id': id,
              'label': kLabel,
              'graded': false,
              'skippedBecause': verdict,
              'puzzle': row['puzzle'],
            })}\n',
        mode: FileMode.append,
      );
      continue;
    }

    // HARNESS COST, timed separately: the real pipeline would not pay a JSON
    // round trip in this shape, so it must never fold into the grade figure.
    final parseWatch = Stopwatch()..start();
    final KillerPuzzle puzzle;
    try {
      puzzle = KillerPuzzle.fromJson(row['puzzle'] as Map<String, dynamic>);
    } on FormatException catch (f) {
      _die('$id: phase B carried a payload our own fromJson rejects — $f');
    }
    parseWatch.stop();
    final parseMs = parseWatch.elapsedMicroseconds / 1000.0;

    final gradeWatch = Stopwatch()..start();
    final graded = _grader.grade(puzzle);
    gradeWatch.stop();
    final gradeMs = gradeWatch.elapsedMicroseconds / 1000.0;

    final warmup = row['warmup'] == true;
    final cageCount = row['cageCount'] is int ? row['cageCount'] as int : -1;
    final gridSeed = row['gridSeed'] is int ? row['gridSeed'] as int : -1;

    String outcome;
    String? tier;
    int? rung;
    bool? boardMatches;

    switch (graded) {
      case Contradiction():
        // ⛔ HARD FAILURE. CP-SAT proved a solution EXISTS; a contradiction
        // means we eliminated every digit from some cell, which a sound
        // elimination cannot do on a satisfiable puzzle.
        outcome = 'contradiction';
        failures.add('$id: Grader reported Contradiction on a puzzle CP-SAT '
            'proved has exactly one solution — a sound technique cannot empty '
            'a cell on a satisfiable puzzle. Unsound rung, or the two systems '
            'read different puzzles across the JSON seam.');
      case Stalled():
        // EXPECTED, NOT AN ERROR. Rung 6 does not exist, so a puzzle needing
        // chains stalls by design. This is a headline number: it is the share
        // of the unique population our ladder cannot serve.
        outcome = 'stalled';
      case Solved(hardestRung: final hardest, :final board):
        outcome = 'solved';
        rung = hardest;
        tier = _tierTable.tierFor(hardest, puzzle.config).name;
        final solution = puzzle.solution;
        if (solution == null) {
          boardMatches = null; // not comparable — counted as coverage
        } else {
          boardMatches = _sameBoard(board, solution);
          if (!boardMatches) {
            failures.add('$id: CROSS-SOLVER DISAGREEMENT — the Grader solved '
                'to a different grid than the one the cage sums were computed '
                'from. This is an engine bug, not a bad candidate.');
          }
        }
    }

    rows.add(_Row(outcome: outcome, tier: tier, boardMatches: boardMatches));
    parseMsStats.add(parseMs);
    gradeMsStats.add(gradeMs);

    out.writeAsStringSync(
      '${jsonEncode(<String, dynamic>{
            'kind': 'grade',
            'id': id,
            'label': kLabel,
            'graded': true,
            'outcome': outcome,
            'tier': tier,
            'hardestRung': rung,
            'boardMatchesSolution': boardMatches,
            'warmup': warmup,
            'cageCount': cageCount,
            'gridSeed': gridSeed,
            'parseMs': parseMs,
            'gradeMs': gradeMs,
            'puzzle': row['puzzle'],
          })}\n',
      mode: FileMode.append,
    );

    final detail =
        outcome == 'solved' ? 'rung $rung → $tier' : outcome.toUpperCase();
    final mark = boardMatches == null
        ? ''
        : (boardMatches ? '  board ok' : '  BOARD DIFFERS <<<');
    stdout.writeln('[hyc] ${(i + 1).toString().padLeft(5)}'
        '/${verdictRows.length}  ${id.padRight(22)} $detail'
        '  grade=${_ms(gradeMs)}ms parse=${_ms(parseMs)}ms$mark'
        '${warmup ? '  [phase-A warmup]' : ''}');
  }
  runWatch.stop();

  // ── THE HEADLINE: TIER HISTOGRAM AMONG THE UNIQUES ──────────────────────
  final tierCounts = <String, int>{};
  var stalled = 0;
  var contradictions = 0;
  for (final r in rows) {
    switch (r.outcome) {
      case 'solved':
        tierCounts[r.tier!] = (tierCounts[r.tier!] ?? 0) + 1;
      case 'stalled':
        stalled++;
      case 'contradiction':
        contradictions++;
    }
  }

  final totalVerdicts = verdictRows.length;
  final gradedCount = rows.length;

  stdout.writeln('');
  stdout.writeln('══ PHASE C SUMMARY ═════════════════════════════════════════');
  stdout.writeln('[hyc] phase B rows        $totalVerdicts');
  stdout.writeln('[hyc]   graded ($kUniqueVerdict)  $gradedCount');
  for (final entry in skipped.entries) {
    stdout.writeln('[hyc]   skipped ${entry.key.padRight(20)} ${entry.value}'
        '   (counted, never graded)');
  }
  stdout.writeln('');
  stdout.writeln('── TIER HISTOGRAM among the uniques — THE HEADLINE ──');
  for (final tier in Difficulty.values) {
    final n = tierCounts[tier.name] ?? 0;
    if (n == 0 && tier == Difficulty.expert) continue; // omitted from v1
    final share = gradedCount > 0 ? 100.0 * n / gradedCount : 0.0;
    stdout.writeln('[hyc]   ${tier.name.padRight(12)} '
        '${n.toString().padLeft(5)}   ${share.toStringAsFixed(1)}%');
  }
  stdout.writeln('[hyc]   ${'stalled'.padRight(12)} '
      '${stalled.toString().padLeft(5)}   '
      '${gradedCount > 0 ? (100.0 * stalled / gradedCount).toStringAsFixed(1) : '0.0'}%'
      '   ← unique but NOT deducible by our ladder (rung 6 absent)');
  if (contradictions > 0) {
    stdout.writeln('[hyc]   ${'contradiction'.padRight(12)} '
        '${contradictions.toString().padLeft(5)}   ← ENGINE BUG, see failures');
  }

  // ── YIELD AND PROJECTION ────────────────────────────────────────────────
  stdout.writeln('');
  stdout.writeln('── yield, per phase-B row ──');
  for (final tier in ['easy', 'medium', 'hard']) {
    final keepers = tierCounts[tier] ?? 0;
    final perKeeper = keepers > 0
        ? (totalVerdicts / keepers).toStringAsFixed(1)
        : '—';
    // ⚠️ RELATIVE UNCERTAINTY IS ~1/sqrt(keepers) — a COUNT statistic, not a
    // wall-clock one, so CLAUDE.md's ~15% timing noise floor does not apply.
    // Printed beside every yield so a thin number cannot be quoted as firm.
    final band = keepers > 0
        ? '±${(100.0 / _sqrt(keepers.toDouble())).toStringAsFixed(0)}%'
        : 'n/a';
    final mark = targetProfile == null
        ? ''
        : (tier == targetProfile ? '   ← TARGET' : '   (byproduct)');
    stdout.writeln('[hyc]   ${tier.padRight(8)} keepers ${keepers.toString().padLeft(5)}'
        '   rows per keeper $perKeeper   (relative uncertainty $band)$mark');
  }

  stdout.writeln('');
  stdout.writeln('── PROJECTION to the v1 pool targets ──');
  stdout.writeln('[hyc] ⚠️ AN EXTRAPOLATION, NOT A MEASUREMENT. It scales one '
      'small sample linearly,');
  stdout.writeln('[hyc]    and it inherits CLAUDE.md\'s own caveat: the '
      'tier→volume mapping is');
  stdout.writeln('[hyc]    recorded POSITIONALLY as given and is NOT '
      'independently confirmed —');
  stdout.writeln('[hyc]    verify it before PG3\'s run.');
  for (final entry in kPoolTargets.entries) {
    final keepers = tierCounts[entry.key] ?? 0;
    final offTarget = targetProfile != null && entry.key != targetProfile;
    if (keepers == 0) {
      // ⚠️ OFF-TARGET AND NOT-PROJECTABLE ARE DIFFERENT FACTS, and printing
      // one for the other is how a run gets misread. Zero Hard keepers in an
      // EASY-profile run says nothing about Hard — that run never drew for it.
      // Zero keepers in the run's OWN target tier is the real finding.
      final why = offTarget
          ? '→ OFF-TARGET: this run drew the $targetProfile profile, so a zero '
              'here is not a finding about ${entry.key}'
          : '→ NOT PROJECTABLE: zero keepers in this sample'
              '${targetProfile == null ? '' : ' — and this IS the target tier'}';
      stdout.writeln('[hyc]   ${entry.key.padRight(8)} target ${entry.value}'
          '   $why');
      continue;
    }
    final rowsNeeded = (totalVerdicts / keepers) * entry.value;
    final mark = offTarget ? '   (BYPRODUCT of the $targetProfile draw)' : '';
    stdout.writeln('[hyc]   ${entry.key.padRight(8)} target ${entry.value}'
        '   → ~${rowsNeeded.round()} phase-B rows at this yield$mark');
  }

  // ── TIMING, THREE BUCKETS ───────────────────────────────────────────────
  stdout.writeln('');
  stdout.writeln('[hyc] grade ms   median ${_ms(_median(gradeMsStats))}'
      '  p99 ${_ms(_percentile(gradeMsStats, 99))}   ← the engine');
  stdout.writeln('[hyc] parse ms   median ${_ms(_median(parseMsStats))}'
      '  p99 ${_ms(_percentile(parseMsStats, 99))}   ← HARNESS COST, JSON '
      'round trip');
  stdout.writeln('[hyc] total wall ${_ms(runWatch.elapsedMicroseconds / 1000.0)}ms');

  // ── THE LOUD GATE ───────────────────────────────────────────────────────
  final solvedRows = rows.where((r) => r.outcome == 'solved').toList();
  final comparable =
      solvedRows.where((r) => r.boardMatches != null).toList();
  stdout.writeln('');
  stdout.writeln('── cross-solver gate: Grader\'s board vs the stored solution ──');
  stdout.writeln('[hyc]   solved rows        ${solvedRows.length}');
  stdout.writeln('[hyc]   board-comparable   ${comparable.length}');
  if (solvedRows.isNotEmpty && comparable.isEmpty) {
    stdout.writeln('[hyc]   ⚠️⚠️ THE GATE NEVER RAN — no solved row carried a '
        'stored solution.');
    stdout.writeln('[hyc]        That is NOT a pass; a gate with zero coverage '
        'proves nothing.');
    failures.add('cross-solver gate had ZERO coverage: no solved row had a '
        'stored solution to compare against');
  } else if (comparable.isNotEmpty) {
    final ok = comparable.where((r) => r.boardMatches == true).length;
    stdout.writeln('[hyc]   identical          $ok of ${comparable.length}');
  }

  final trailerBody = <String, dynamic>{
    'kind': 'trailer',
    'complete': true,
    'label': kLabel,
    'phaseBRows': totalVerdicts,
    'graded': gradedCount,
    'skipped': skipped,
    'tierCounts': tierCounts,
    'stalled': stalled,
    'contradictions': contradictions,
    'boardComparable': comparable.length,
    'gateFailures': failures,
    'gatePassed': failures.isEmpty,
    'gradeMsMedian': _median(gradeMsStats),
    'gradeMsP99': _percentile(gradeMsStats, 99),
    'parseMsMedian': _median(parseMsStats),
    'totalWallMs': runWatch.elapsedMicroseconds / 1000.0,
  };
  out.writeAsStringSync('${jsonEncode(trailerBody)}\n', mode: FileMode.append);

  stdout.writeln('');
  stdout.writeln('[hyc] out: $outPath');
  stdout.writeln('');
  stdout.writeln('⚠️ NOTHING ABOUT COST IS ASSERTED — observations on one '
      'machine.');
  stdout.writeln('⚠️ $kLabel');

  if (failures.isNotEmpty) {
    stdout.writeln('');
    stdout.writeln('  ${failures.length} GATE FAILURE(S):');
    for (final f in failures) {
      stdout.writeln('    $f');
    }
    stdout.writeln('');
    stdout.writeln('  PHASE C IS RED. Do NOT report a tier histogram: a grade '
        'we cannot corroborate');
    stdout.writeln('  against the grid the cages came from is not a grade.');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    exit(1);
  }

  stdout.writeln('');
  stdout.writeln('  PHASE C IS GREEN.');
  stdout.writeln('════════════════════════════════════════════════════════════');
}

/// Integer-ish square root by Newton's method, to a tolerance far tighter than
/// the one decimal place it is printed to.
///
/// Hand-rolled for one reason: importing `dart:math` for `sqrt` would also put
/// `Random` in scope, and this file's consume-only claim is stronger when the
/// import simply is not there.
double _sqrt(double x) {
  if (x <= 0) return 0;
  var guess = x;
  for (int i = 0; i < 40; i++) {
    guess = 0.5 * (guess + x / guess);
  }
  return guess;
}
