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
/// ⭐ ALL SIX BUCKETS ARE SETTLED AT 4,000 — Easy/Medium/Hard x {6x6, 9x9},
/// 24,000 puzzles (Rohan's call, recorded in CLAUDE.md's pool scope). The
/// positional-as-given caveat this comment used to carry is DISCHARGED, not
/// pending: no tier is unconfirmed and nothing here needs verifying before
/// PG3's run. Easy read 1500 while it was a toppable hedge on a tier that
/// might not have been buildable at all; the givens sweep proved it buildable
/// at ~1:1 (N=12 givens) and it was raised.
///
/// ⚠️ THE MAP IS FLAT — KEYED BY TIER ONLY, NOT GRID-SIZE AWARE — AND THAT IS
/// CORRECT ONLY BECAUSE ALL SIX BUCKETS CARRY THE SAME NUMBER. PG3 runs both
/// geometries through this tool. A future scope in which 6x6 and 9x9 differ
/// per tier needs a SECOND KEY here, not a re-tuned value.
///
/// ⚠️ Expert is absent deliberately — omitted from v1 on both grid sizes.
const Map<String, int> kPoolTargets = {
  'easy': 4000,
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

/// What the instrumented ladder re-run observed on one puzzle.
///
/// ⚠️ WHY A RE-RUN EXISTS AT ALL: `Grader.grade` returns `const Stalled()` — a
/// class with NO fields. A stall carries no rung, no progress count, nothing.
/// So the only way to learn anything about a stall is to drive the same ladder
/// again with instrumentation. This is CONSUME-ONLY: it uses the grader's own
/// public `ladder`, the public `Technique.apply`, and the exported
/// `CandidateGrid`. Nothing in `engine/lib` is touched or needs to be.
class _RungProbe {
  _RungProbe({
    required this.outcome,
    required this.hardestReached,
    required this.unsolvedCells,
  });

  /// 'solved' | 'stalled' | 'contradiction' — must AGREE with `grade()`.
  final String outcome;

  /// The running max rung that FIRED before the loop ended. For a solved
  /// puzzle this is the hardest rung REQUIRED and must equal `grade()`'s
  /// `hardestRung`. For a stalled puzzle it is how far up the ladder the solve
  /// got before everything stopped firing.
  final int hardestReached;

  /// Cells still empty when the loop ended. 0 when solved.
  final int unsolvedCells;
}

/// Re-runs the grader's ladder with instrumentation.
///
/// ⚠️ THIS IS A DELIBERATE REPLICA OF `Grader.grade`'s fixpoint, and a replica
/// can DRIFT from the original. That is why every call is cross-checked
/// against the real `grade()` result — outcome always, and `hardestReached`
/// against `hardestRung` whenever the puzzle solved. A disagreement is a LOUD
/// failure, not a flag: it would mean this probe is measuring something other
/// than what the grader did, and every number below it would be fiction.
///
/// It reads `_grader.ladder` rather than `Grader.defaultLadder` so that if the
/// grader is ever constructed with a custom ladder, the probe follows it
/// instead of silently measuring a different one.
_RungProbe _probeRungs(KillerPuzzle puzzle) {
  final grid = CandidateGrid(puzzle);
  var hardest = 0;

  while (true) {
    if (grid.hasContradiction) {
      return _RungProbe(
        outcome: 'contradiction',
        hardestReached: hardest,
        unsolvedCells: grid.unsolvedCells.length,
      );
    }
    if (grid.isSolved) {
      return _RungProbe(
        outcome: 'solved',
        hardestReached: hardest,
        unsolvedCells: 0,
      );
    }

    var fired = false;
    for (final (rung, technique) in _grader.ladder) {
      if (technique.apply(grid)) {
        if (rung > hardest) hardest = rung;
        fired = true;
        break;
      }
    }

    if (!fired) {
      // ⛔ THE STALL. Note what is NOT knowable here: EVERY rung in the ladder
      // was just attempted and EVERY one failed, so there is no distinguished
      // "rung being attempted". The lowest rung that might unblock this is by
      // definition ABOVE the ladder's top — and which one it is cannot be
      // determined without an implementation of it to test. See the rung
      // histogram's unattributable line.
      return _RungProbe(
        outcome: 'stalled',
        hardestReached: hardest,
        unsolvedCells: grid.unsolvedCells.length,
      );
    }
  }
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
    required this.rungReached,
    required this.unsolvedCells,
  });

  /// 'solved' | 'stalled' | 'contradiction'.
  final String outcome;

  /// Null unless [outcome] is 'solved'.
  final String? tier;

  /// Null when not comparable (no stored solution). Coverage, not a pass.
  final bool? boardMatches;

  /// HY6. Hardest rung that fired: the rung REQUIRED when solved, the rung
  /// REACHED before everything stopped firing when stalled.
  final int rungReached;

  /// HY6. Cells still empty when grading ended. 0 when solved.
  final int unsolvedCells;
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
  final probeMsStats = <double>[];
  final failures = <String>[];

  // HY6. Read from the puzzles themselves rather than hardcoded — the grid is
  // 9x9 for this run, but invariant #4 says geometry comes from the config,
  // never a literal. Stays null if nothing was graded.
  int? totalCells;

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
    totalCells ??= puzzle.config.totalCells;

    final gradeWatch = Stopwatch()..start();
    final graded = _grader.grade(puzzle);
    gradeWatch.stop();
    final gradeMs = gradeWatch.elapsedMicroseconds / 1000.0;

    // HY6. Timed SEPARATELY from gradeMs: this is ADDED instrumentation, a
    // second full pass over the same puzzle, and folding it into the grade
    // figure would silently double the reported cost of grading.
    final probeWatch = Stopwatch()..start();
    final probe = _probeRungs(puzzle);
    probeWatch.stop();
    final probeMs = probeWatch.elapsedMicroseconds / 1000.0;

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

    // ── HY6 AGREEMENT CHECKS. A replica that has drifted measures fiction. ──
    if (probe.outcome != outcome) {
      failures.add('$id: RUNG PROBE DISAGREES WITH THE GRADER — grade() said '
          '"$outcome", the instrumented re-run said "${probe.outcome}". The '
          'probe is not a faithful replica of Grader.grade, so every rung '
          'number in this run is unsound.');
    } else if (outcome == 'solved' && probe.hardestReached != rung) {
      failures.add('$id: RUNG PROBE DISAGREES ON THE HARDEST RUNG — grade() '
          'reported $rung, the instrumented re-run reached '
          '${probe.hardestReached} on the same puzzle.');
    }

    rows.add(_Row(
      outcome: outcome,
      tier: tier,
      boardMatches: boardMatches,
      rungReached: probe.hardestReached,
      unsolvedCells: probe.unsolvedCells,
    ));
    parseMsStats.add(parseMs);
    gradeMsStats.add(gradeMs);
    probeMsStats.add(probeMs);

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
            // HY6. rungReached is the rung REQUIRED when solved and the rung
            // REACHED before the ladder stopped firing when stalled.
            // stallRung is deliberately absent: at a stall every rung was
            // attempted and every one failed, so no rung is attributable.
            'rungReached': probe.hardestReached,
            'unsolvedCells': probe.unsolvedCells,
            'stallRungAttributable': false,
            'warmup': warmup,
            'cageCount': cageCount,
            'gridSeed': gridSeed,
            'parseMs': parseMs,
            'gradeMs': gradeMs,
            'probeMs': probeMs,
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

  // ── HY6: THE RUNG HISTOGRAM ─────────────────────────────────────────────
  //
  // ADDED INSTRUMENTATION ON THE SAME GRADE. No tier is reassigned here and
  // none could be — the tier histogram above is computed from grade()'s own
  // verdict and is untouched by anything below (invariant #3).
  final solvedByRung = <int, int>{};
  final stalledByRung = <int, int>{};
  final stallUnsolved = <double>[];
  for (final r in rows) {
    switch (r.outcome) {
      case 'solved':
        solvedByRung[r.rungReached] = (solvedByRung[r.rungReached] ?? 0) + 1;
      case 'stalled':
        stalledByRung[r.rungReached] = (stalledByRung[r.rungReached] ?? 0) + 1;
        stallUnsolved.add(r.unsolvedCells.toDouble());
    }
  }
  final ladderTop = _grader.ladder
      .map((e) => e.$1)
      .fold(0, (a, b) => a > b ? a : b);

  stdout.writeln('');
  stdout.writeln('── RUNG HISTOGRAM among the uniques (HY6) ──');
  stdout.writeln('[hyc] SOLVED — hardest rung REQUIRED:');
  if (solvedByRung.isEmpty) {
    stdout.writeln('[hyc]   (none)');
  } else {
    for (final rung in solvedByRung.keys.toList()..sort()) {
      stdout.writeln('[hyc]   rung ${rung.toString().padLeft(2)}   '
          '${solvedByRung[rung].toString().padLeft(5)}');
    }
  }

  stdout.writeln('[hyc] STALLED — hardest rung REACHED before the ladder '
      'stopped firing:');
  if (stalledByRung.isEmpty) {
    stdout.writeln('[hyc]   (none)');
  } else {
    for (final rung in stalledByRung.keys.toList()..sort()) {
      final n = stalledByRung[rung]!;
      final note = rung == ladderTop
          ? '   ← reached the TOP of the ladder, then stopped'
          : '   ← stopped BELOW the ladder top (rung $ladderTop)';
      stdout.writeln('[hyc]   rung ${rung.toString().padLeft(2)}   '
          '${n.toString().padLeft(5)}$note');
    }
    stallUnsolved.sort();
    stdout.writeln('[hyc]   cells still empty at the stall: '
        'median ${_median(stallUnsolved).toStringAsFixed(0)}  '
        'min ${stallUnsolved.first.toStringAsFixed(0)}  '
        'max ${stallUnsolved.last.toStringAsFixed(0)}   of '
        '${totalCells ?? '?'}');
  }

  // ⛔ THE QUESTION THIS SECTION CANNOT ANSWER, STATED RATHER THAN FUDGED.
  final stalledTotal = stalledByRung.values.fold(0, (a, b) => a + b);
  stdout.writeln('[hyc] STALL RUNG — attributable: 0 of $stalledTotal');
  stdout.writeln('[hyc]   ⛔ NOT A GAP TO BE FILLED — it is not attributable BY');
  stdout.writeln('[hyc]      CONSTRUCTION. At a stall EVERY rung in the ladder');
  stdout.writeln('[hyc]      was attempted and EVERY one failed, so no rung was');
  stdout.writeln('[hyc]      "being attempted". The rung that would unblock these');
  stdout.writeln('[hyc]      is above rung $ladderTop, and WHICH one cannot be known');
  stdout.writeln('[hyc]      without an implementation of it to test against.');
  stdout.writeln('[hyc]      Re-grading the same data can never answer it; only');
  stdout.writeln('[hyc]      building rung 6 and re-running can.');
  stdout.writeln('[hyc]   ⚠️ The rung-reached split and the cells-remaining figures');
  stdout.writeln('[hyc]      above are PROXY SIGNALS, not proof rung 6 suffices:');
  stdout.writeln('[hyc]      stalls at the ladder top with few cells left are');
  stdout.writeln('[hyc]      CONSISTENT with "the next rung would finish it", and');
  stdout.writeln('[hyc]      consistent is not the same as demonstrated.');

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
      'small sample linearly.');
  stdout.writeln('[hyc]    The TARGETS are settled — all six buckets at 4,000 '
      '— so the uncertainty');
  stdout.writeln('[hyc]    in this block is entirely in the YIELD, never in '
      'the volumes.');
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
  stdout.writeln('[hyc] probe ms   median ${_ms(_median(probeMsStats))}'
      '  p99 ${_ms(_percentile(probeMsStats, 99))}   ← HY6 instrumentation, a '
      'SECOND ladder pass');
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
    // HY6. Keyed by rung as a STRING because JSON object keys are strings.
    'solvedByRung': {
      for (final e in solvedByRung.entries) '${e.key}': e.value,
    },
    'stalledByRungReached': {
      for (final e in stalledByRung.entries) '${e.key}': e.value,
    },
    'ladderTopRung': ladderTop,
    'stallRungAttributable': 0,
    'stallRungNote':
        'not attributable BY CONSTRUCTION — at a stall every rung was '
            'attempted and every one failed, so no rung was "being attempted". '
            'The unblocking rung is above $ladderTop and cannot be identified '
            'without an implementation of it to test against.',
    'boardComparable': comparable.length,
    'gateFailures': failures,
    'gatePassed': failures.isEmpty,
    'gradeMsMedian': _median(gradeMsStats),
    'gradeMsP99': _percentile(gradeMsStats, 99),
    'probeMsMedian': _median(probeMsStats),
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
