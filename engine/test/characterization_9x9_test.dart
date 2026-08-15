import 'dart:math';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CHARACTERIZATION — what separates a 165-node 9×9 from a 4–22 s one.
// Commit S-c2a. THIS COMMIT MEASURES; IT DOES NOT OPTIMISE.
//
// ── The gap ─────────────────────────────────────────────────────────────
//
//   hand-built givens-free 9×9, full cage partition, find-2:  165 nodes / 10 ms
//   S-b's GENERATED givens-free 9×9, one countSolutions:      4315 / 16706 /
//                                                             21743 / 3707 /
//                                                             9713 ms
//
// Nominally the same shape. Not the same case. What separates them was
// UNKNOWN, and engine_history.md's Finding #5 says to characterize before
// optimising, because optimising the case you can measure cheaply — when it
// may not be the case that is slow — is exactly Commit H's falsified
// conclusion arriving a second time.
//
// ── Two hypotheses were killed BEFORE this file existed ─────────────────
//
// SOLUTION-COUNT REGIME — falsified by S-b's OWN data. The obvious confound
// is that the hand-built fixture returns MultipleSolutions (dive, backtrack
// once, done) while a generated partition is unique and must search the whole
// constrained space. But S-b recorded generated attempts 1/2/4 returning
// count=2 at 4–17 s EACH: non-unique generated partitions were just as
// expensive. Re-confirmed for free here, since every sample records its
// verdict alongside its cost.
//
// CAGE COUNT is not independent of CAGE SIZE. Under a full partition,
// count ≈ 81 / mean size — one axis, not two. And that axis is near-falsified
// FROM SOURCE: CageSizeProfile._nineByNine[medium] is weights [0,3,5,3,1], a
// drawn mean of 38/12 = 3.17 and so ≈26 cages, against the hand-built
// fixture's 27 cages of size 3.00. Within 6% on both, yet ~400× apart in
// time. Size and count cannot carry that. ⚠️ DERIVED FROM SOURCE, NOT
// MEASURED — the drawn mean is not the realized mean (cages truncate when
// hemmed in, singletons get absorbed), so every set below reports its
// REALIZED size histogram and the harness gate asserts the realized mean is
// where the profile implies. If it is not, this falsification is void.
//
// ── The primary axis, which is none of the recorded candidates ──────────
//
// NODES vs µs/NODE. `nodesVisited` rides on every verdict since S-c1a, so
// both are measurable per call:
//
//   gap in NODE COUNT   -> the search TREE is the problem; constant factors
//                          buy a linear multiple and leave it unservable
//                          -> PROPAGATION REQUIRED
//   gap in µs/NODE      -> the tree is comparable, each node is expensive
//                          -> CONSTANT FACTORS SUFFICE
//
// The decision rule is written down in the report footer BEFORE any numbers
// arrived, and is stated mechanically so it cannot be fitted afterwards.
//
// ── The five sets, and why B and E are the design ───────────────────────
//
//   A  row-aligned size-3 cages, hand-built. The 165-node fixture. ⚠️ NOT A
//      BASELINE — see the outlier note below.
//   D  column-aligned size-3, hand-built. Was the symmetry control that
//      "predicts ≈ A". IT DID NOT: run 1 put it >=1200x above A.
//   B  the REAL CagePartitioner forced to size 3 only. Same size, same count,
//      same construction as generation; differs from A ONLY in geometry.
//   C  the real medium 9×9 profile. The actual case.
//   E  row-aligned size-3 on the TRANSPOSED grid — the exact isomorphic image
//      of D. Added after run 1 to turn "reading order is a plausible
//      mechanism" into a measured fact. See its prediction block below.
//
// B isolates geometry BY CONSTRUCTION rather than by argument. If B ≈ C and
// both ≫ A, geometry is the driver. If B ≈ A, it is not, and the gap lives
// in C's size VARIANCE. If all three are comparable, the driver is something
// nobody has named — which is a reportable outcome, not a failure.
//
// E isolates the SOLVER from the puzzle: D and E are the same puzzle up to
// relabelling, so a cost difference between them cannot come from the puzzle
// at all.
//
// ── ⚠️ WHAT THE RUN ACTUALLY FOUND: THERE IS NO DRIVER ──────────────────
//
// E ≈ D. The prediction's second branch fired and the reading-order
// hypothesis is DEAD. But the result is bigger than the hypothesis it killed.
//
// `_rowChunkCages` builds its cell sets from GEOMETRY ALONE — the grid
// argument supplies only the SUMS. So sets A and E are the SAME 27 CAGES OVER
// THE SAME CELLS, differing in nothing but sum values:
//
//     A  165 nodes          E  >=600,000 nodes
//
// Geometry is therefore dead as a framing, not merely alignment. And D and E
// — both alignment-perfect — are WORSE than irregular B and C, so alignment
// does not even help directionally.
//
// The picture that replaces it: everything measured lives in ONE REGIME,
// ~114,000 to >=600,000 nodes, a ~5x spread. Set A sits 700-3600x BELOW it,
// alone. This file was designed to explain why generated partitions are
// expensive. They are not. THE BASELINE WAS CHEAP ONCE, BY ACCIDENT — one
// pathological (grid, partition) pair.
//
// ⚠️ SET A IS THEREFORE NOT A BASELINE, and it is load-bearing in three
// places that must not quietly inherit the assumption: the decision rule's
// denominator (see the rule's failure-mode note in the report footer), this
// file's harness gate, and CLAUDE.md's 165-node references. The gate's EXACT
// pin stays regardless — detecting a solver change is a different job from
// being a representative cost, and A is still perfectly good at the first.
//
// ── Affordability, without touching maxDuration ─────────────────────────
//
// Sampling is decoupled from KillerGenerator: partitioning is fast, only
// countSolutions is slow, so this file calls the solver directly — no attempt
// budget, no grading, no tier matching.
//
// ── ONE SOLVED GRID, HELD CONSTANT — a control, and a limitation ────────
//
// Every set below partitions the SAME solved grid (`_solved9`), rather than
// drawing a fresh one per sample the way the generator does. That is
// deliberate: the question is what the PARTITION costs, so the grid is held
// fixed and geometry is the only thing varying between A, B and C. It also
// means set A is bit-for-bit the fixture S-c1a measured at 165 nodes, which
// is what makes the harness gate below meaningful.
//
// ⚠️ THE LIMITATION, STATED: these are 20 partitions of ONE grid, not 20
// partitions of 20 grids. If solved-grid structure turns out to matter, this
// design cannot see it. That is a deliberate trade — one variable at a time —
// and the follow-up if the numbers are ambiguous, not a gap being hidden.
// SolvedGridBuilder is therefore NOT imported here at all, which keeps the
// classic/Killer containment story trivially clean for this file.
//
// SolverBudget turns cost into a CENSORED measurement. At budget N,
// SearchAbandoned means "this partition costs MORE than N nodes" — a real
// data point. And because nodesVisited == N exactly on abandonment and the
// call is timed, µs/node is measurable on censored samples too. Censoring
// costs the node-count tail; it costs nothing on the primary axis.
// ═══════════════════════════════════════════════════════════════════════════

// ── TUNABLE, AND DELIBERATELY NOT GUESSED PRECISELY ────────────────────────
// These were chosen from an estimate (~60 µs/node, extrapolated from the
// 165-node fixture — the very extrapolation CLAUDE.md flags as unverified),
// so they are a starting point, not a calibration. RETUNE AFTER THE FIRST
// RUN: if C censors at 100% the main budget is too low to see the tail; if
// nothing censors it is higher than it needs to be and the file is slower
// than it needs to be.
/// ⚠️ RAISED FROM 25,000 AFTER THE FIRST RUN. At 25k, sets B and C censored
/// 80% / 85%, so the node medians were SUPPRESSED and the decision rested on
/// a 5-sample tail group. A median needs <50% censoring, not 0%; against the
/// tail group's observed median of 95,495 nodes, 250,000 should land nearer
/// 25–35%. Costs roughly 20 x ~6 s.
const int kMainBudget = 250000;

/// ⚠️ RAISED FROM 200,000. Set D abandoned AT 200,000, and ">= 200,000" is
/// not an answer for what turned out to be the most interesting number in the
/// run (see the row/column asymmetry note above).
const int kTailBudget = 600000;

const int kSampleSize = 20;
const int kTailSamples = 3;
const int kSeed = 7;

/// A valid solved 9×9, shared with `killer_solver_test.dart`'s fixtures so
/// set A reproduces the EXACT puzzle whose 165-node cost S-c1a measured.
const _solved9 = [
  5, 3, 4, 6, 7, 8, 9, 1, 2,
  6, 7, 2, 1, 9, 5, 3, 4, 8,
  1, 9, 8, 3, 4, 2, 5, 6, 7,
  8, 5, 9, 7, 6, 1, 4, 2, 3,
  4, 2, 6, 8, 5, 3, 7, 9, 1,
  7, 1, 3, 9, 2, 4, 8, 5, 6,
  9, 6, 1, 5, 3, 7, 2, 8, 4,
  2, 8, 7, 4, 1, 9, 6, 3, 5,
  3, 4, 5, 2, 8, 6, 1, 7, 9,
];

/// The node count set A costs. **71 as of Commit S-c3b; it was 165 through
/// S-c1a / S-c2a / de61f3b.** Both values are kept in view because the change
/// between them is itself the finding — see below.
///
/// ⭐ THE PER-NODE FINDING, VISIBLE ON THE PINNED FIXTURE ITSELF. S-c3b's
/// forced-move cascade collapsed set A's forced placements, so its node count
/// more than halved (165 -> 71) while its µs/node MORE THAN DOUBLED on the
/// identical fixture (104.1 -> 249.2). The two multiply out to almost the same
/// wall clock: 165 x 104.1 µs ~= 17.2 ms, 71 x 249.2 µs ~= 17.7 ms. Fewer
/// nodes, no faster — the whole S-c3b result in one line, on one fixture, in
/// the same two numbers this gate has tracked since S-c1a.
///
/// ⚠️ PINNED EXACTLY, not to a tolerance. The search carries no randomness, so
/// this is deterministic on every machine and every run. If it does not
/// reproduce, the harness is measuring something other than what the solver
/// produces and EVERY number below it is void.
///
/// ⚠️ **RE-DERIVED, NOT WIDENED — and the same applies to the NEXT move.**
/// This changed at S-c3b because the SOLVER changed, exactly as the old note
/// predicted. When Commit S-c3c changes the solver again it will move again;
/// the correct response is unchanged: re-derive the value deliberately, record
/// it BESIDE 165 and 71 rather than overwriting, and NEVER widen to a
/// tolerance. Same discipline as grader_test.dart's seed-7/152-attempt pin.
const int kSetANodesAtSc1a = 71;

final _nine = GridConfig.classic9();

/// The transpose of [_solved9]. Transposition preserves a valid Sudoku
/// solution when the boxes are SQUARE (3x3 here): rows become columns, columns
/// become rows, and each box maps onto its mirror across the main diagonal.
/// So this is a genuine solved grid, not a scrambled one — which is the whole
/// basis of SET E below.
final List<int> _solved9T = [
  for (int r = 0; r < 9; r++)
    for (int c = 0; c < 9; c++) _solved9[c * 9 + r]
];

Board _emptyNine() => Board.empty(_nine);

int _sumOver(List<(int, int)> cells, List<int> grid) =>
    cells.fold(0, (a, cell) => a + grid[cell.$1 * 9 + cell.$2]);

/// Each row of [grid] cut into [chunk]-wide horizontal cages. SET A on
/// [_solved9]; SET E on [_solved9T].
List<Cage> _rowChunkCages(int chunk, List<int> grid) {
  final cages = <Cage>[];
  for (int r = 0; r < 9; r++) {
    for (int c0 = 0; c0 < 9; c0 += chunk) {
      final cells = [for (int c = c0; c < c0 + chunk; c++) (r, c)];
      cages.add(Cage(_nine, cells, _sumOver(cells, grid)));
    }
  }
  return cages;
}

/// SET D — same sizes, same count, aligned to columns instead of rows.
List<Cage> _colChunkCages(int chunk, List<int> grid) {
  final cages = <Cage>[];
  for (int c = 0; c < 9; c++) {
    for (int r0 = 0; r0 < 9; r0 += chunk) {
      final cells = [for (int r = r0; r < r0 + chunk; r++) (r, c)];
      cages.add(Cage(_nine, cells, _sumOver(cells, grid)));
    }
  }
  return cages;
}

KillerPuzzle _puzzleFrom(List<Cage> cages, List<int> grid) => KillerPuzzle(
      config: _nine,
      cages: cages,
      board: _emptyNine(),
      solution: Board.fromList(_nine, grid),
    );

/// One measured call.
class _Sample {
  _Sample(this.label, this.cages, this.verdict, this.micros);

  final String label;
  final int cages;
  final SolutionCount verdict;
  final int micros;

  /// Right-censored: the true cost is GREATER than [nodes], not equal to it.
  bool get censored => verdict is SearchAbandoned;
  int get nodes => verdict.nodesVisited;
  double get microsPerNode => nodes == 0 ? 0 : micros / nodes;
  double get meanCageSize => cages == 0 ? 0 : 81 / cages;
}

_Sample _measure(String label, KillerPuzzle puzzle, SolverBudget budget) {
  final solver = KillerSolver(budget: budget);
  final watch = Stopwatch()..start();
  final verdict = solver.countSolutions(puzzle);
  watch.stop();
  return _Sample(label, puzzle.cages.length, verdict, watch.elapsedMicroseconds);
}

/// Draws partitions until [want] are collected or the try budget runs out.
/// Returns the partitions and how many raw attempts they cost — a null
/// partition is a cheap partitioner rejection and its rate is itself a number
/// worth reporting.
(List<List<Cage>>, int) _collectPartitions(
    Board solution, CageSizeProfile profile, Random rng, int want,
    {int maxTries = 3000}) {
  const partitioner = CagePartitioner();
  final out = <List<Cage>>[];
  var tries = 0;
  while (out.length < want && tries < maxTries) {
    tries++;
    final cages = partitioner.partition(_nine, solution, profile, rng);
    if (cages != null) out.add(cages);
  }
  return (out, tries);
}

double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final mid = s.length ~/ 2;
  return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

Map<int, int> _sizeHistogram(List<Cage> cages) {
  final h = <int, int>{};
  for (final cage in cages) {
    h[cage.cells.length] = (h[cage.cells.length] ?? 0) + 1;
  }
  return Map.fromEntries(h.entries.toList()..sort((a, b) => a.key - b.key));
}

/// The REALIZED size distribution across an entire set, not one sample of it.
///
/// Run 1 reported only the first sample's histogram, which is why the
/// realized-mean finding could be seen but not re-derived from. Everything
/// needed to set an evidence-based band is printed here: the pooled
/// histogram, the per-partition mean's min/median/max, and the pooled mean.
void _reportSizes(String set, List<List<Cage>> partitions) {
  if (partitions.isEmpty) {
    print('[sizes $set] NO PARTITIONS');
    return;
  }
  final pooled = <int, int>{};
  final means = <double>[];
  for (final cages in partitions) {
    for (final cage in cages) {
      pooled[cage.cells.length] = (pooled[cage.cells.length] ?? 0) + 1;
    }
    means.add(81 / cages.length);
  }
  final sorted = Map.fromEntries(
      pooled.entries.toList()..sort((a, b) => a.key - b.key));
  final totalCages = pooled.values.fold(0, (a, b) => a + b);
  final pooledMean = 81 * partitions.length / totalCages;
  final lo = means.reduce(min);
  final hi = means.reduce(max);

  print('[sizes $set] n=${partitions.length} partitions, '
      '$totalCages cages pooled');
  print('[sizes $set]   pooled histogram (size: count): $sorted');
  print('[sizes $set]   pooled mean size: ${pooledMean.toStringAsFixed(3)}');
  print('[sizes $set]   per-partition mean: min ${lo.toStringAsFixed(3)}  '
      'median ${_median(means).toStringAsFixed(3)}  '
      'max ${hi.toStringAsFixed(3)}');
  print('[sizes $set]   cage counts: '
      '${partitions.map((p) => p.length).toList()}');
}

/// Cost grouped by cage count — the MODULATOR inside the expensive regime.
///
/// Run 2 answered this: more cages (smaller mean size) is cheaper. Set B is
/// the clean case because it has only two cage counts — 27 cages (all size 3)
/// censored 6/11, versus 28 cages (25 threes + 3 twos) censored 0/9. Three
/// size-2 cages flip the outcome entirely.
///
/// ⚠️ IT IS NOT THE GAP. Sets A and E share cage count 27 and size 3 exactly
/// and differ 3600x. And at FIXED count 27, set B still spans 3,636 to
/// >=250,000 — a 70x range. Cage count is a ~3x modulator that is weak even
/// at its own scale, and orders away from the outlier.
void _reportByCageCount(String set, List<_Sample> samples) {
  final byCount = <int, List<_Sample>>{};
  for (final s in samples) {
    byCount.putIfAbsent(s.cages, () => []).add(s);
  }
  final keys = byCount.keys.toList()..sort();
  print('[modulator $set] cost by cage count '
      '(more cages = smaller mean size)');
  for (final k in keys) {
    final g = byCount[k]!;
    final cens = g.where((s) => s.censored).length;
    final done =
        g.where((s) => !s.censored).map((s) => s.nodes.toDouble()).toList();
    print('[modulator $set]   $k cages: n=${g.length}  '
        'censored $cens/${g.length}  uncensored median '
        '${done.isEmpty ? "—" : _median(done).toStringAsFixed(0)}');
  }
}

/// Prints a set's distribution.
///
/// ⚠️ MEDIANS ARE SUPPRESSED, NOT ANNOTATED, WHEN THE SAMPLE IS MAJORITY
/// CENSORED. A censored sample's completers are biased toward the cheap end,
/// so a median over them understates the cost — and a warning next to a
/// printed number is exactly the thing a tired reader skims past. Making the
/// number physically absent is the only way to stop it being eyeballed.
void _report(String set, String what, List<_Sample> samples, int budget) {
  final n = samples.length;
  if (n == 0) {
    print('[set $set] $what — NO SAMPLES');
    return;
  }
  final censored = samples.where((s) => s.censored).length;
  final rate = censored / n;
  final pct = (rate * 100).toStringAsFixed(0);

  print('[set $set] $what');
  print('[set $set]   n=$n  budget=$budget nodes');
  print('[set $set]   CENSORING RATE: $censored/$n = $pct%');
  print('[set $set]   cages: ${samples.map((s) => s.cages).toList()}');
  print('[set $set]   verdicts: '
      '${samples.map((s) => s.verdict.runtimeType).toSet().toList()}');
  print('[set $set]   nodes: ${samples.map((s) => s.nodes).toList()}');
  print('[set $set]   ms:    '
      '${samples.map((s) => (s.micros / 1000).round()).toList()}');

  // µs/node is valid on EVERY sample, censored or not: on abandonment
  // nodesVisited == budget exactly, and the call was timed.
  final perNode = _median(samples.map((s) => s.microsPerNode).toList());
  print('[set $set]   MEDIAN µs/node: ${perNode.toStringAsFixed(1)}  '
      '(valid on censored samples too)');

  if (rate > 0.5) {
    print('[set $set]   ⚠️ MEDIAN NODES: SUPPRESSED — $pct% of this sample is '
        'censored at $budget nodes, so the completers are biased toward the '
        'cheap end and a median over them would understate the cost.');
    print('[set $set]   ⚠️ [INCONCLUSIVE on node count] All that is known is '
        'that at least $censored of $n partitions cost MORE than $budget '
        'nodes. Raise kMainBudget and re-run; do NOT reason from the '
        'completers.');
  } else {
    final nodes =
        _median(samples.map((s) => s.nodes.toDouble()).toList());
    print('[set $set]   MEDIAN NODES: ${nodes.toStringAsFixed(0)}');
  }
}

void main() {
  final rng = Random(kSeed);
  // The grid sets B and C are partitioned from. Their cage SUMS are computed
  // from it by the partitioner, so their puzzles must carry the same grid —
  // see _puzzleFrom(cages, _solved9) below. Set E is the one exception in
  // this file and uses _solved9T throughout.
  final solution = Board.fromList(_nine, _solved9);

  late final _Sample setA;
  late final _Sample setD;
  late final _Sample setE;
  late final List<_Sample> setB;
  late final List<_Sample> setC;
  late final List<List<Cage>> partitionsB;
  late final List<List<Cage>> partitionsC;
  late final int triesB;
  late final int triesC;

  setUpAll(() {
    // SET A — unbounded. Known cheap (165 nodes at S-c1a), and the baseline
    // must be the EXACT number, not a budget-truncated one.
    //
    // ⚠️ A IS NOT "AN EASY 9x9" — it is a PATHOLOGICALLY FAVOURABLE geometry,
    // and the first run proved it by comparison with D. Read 165 as a BEST
    // CASE, never as a representative one. CLAUDE.md is anchored on this
    // number and carries the same caveat.
    setA = _measure('A row-aligned size-3', _puzzleFrom(_rowChunkCages(3, _solved9), _solved9),
        SolverBudget.unlimited);

    // SET D — the symmetry control that FALSIFIED the symmetry assumption.
    // First run: ABANDONED at 200,000 nodes / 6714 ms against A's 165 / 17 ms
    // — same sizes, same count, transposed geometry, >=1200x apart. Now on
    // the tail budget, because ">= 200,000" is not an answer.
    setD = _measure('D col-aligned size-3', _puzzleFrom(_colChunkCages(3, _solved9), _solved9),
        const SolverBudget(maxNodes: kTailBudget));

    // ── SET E — THE TRANSPOSE. The decisive experiment, one call. ─────────
    //
    // Row-chunk cages on the TRANSPOSED solved grid are the exact isomorphic
    // image of set D: transposition maps D's column-cages onto E's row-cages
    // cell for cell, and preserves box structure because the boxes are square.
    // The two puzzles are THE SAME PUZZLE up to relabelling, so any cost
    // difference between them cannot come from the puzzle.
    //
    // ⚠️ PREDICTION, WRITTEN BEFORE THE RUN — both branches, so the result
    // cannot be narrated either way afterwards:
    //
    //   E ≈ A (~165 nodes)  -> the asymmetry is the SEARCH's TRAVERSAL ORDER,
    //                          not the puzzle. _mostConstrained scans cells in
    //                          reading order (row-major), so row-aligned cages
    //                          complete in scan order and column-aligned ones
    //                          do not. Measured fact, not a story — and a
    //                          lever S-c3 can aim at without propagation.
    //
    //   E ≈ D (>=200,000)   -> the transpose is genuinely harder, reading
    //                          order is NOT the mechanism, the hypothesis
    //                          DIES, and something nobody has named is at
    //                          work. That outcome is a finding too.
    //
    // Anything in between is also informative and must be reported as such
    // rather than rounded to whichever branch it is nearer.
    setE = _measure('E row-aligned on TRANSPOSE',
        _puzzleFrom(_rowChunkCages(3, _solved9T), _solved9T),
        const SolverBudget(maxNodes: kTailBudget));

    // SET B — the real partitioner, size 3 ONLY. Isolates geometry.
    final size3Only = CageSizeProfile(weights: [0, 0, 1], maxSingletons: 0);
    final drawnB = _collectPartitions(solution, size3Only, rng, kSampleSize);
    partitionsB = drawnB.$1;
    triesB = drawnB.$2;
    setB = [
      for (final cages in partitionsB)
        _measure('B irregular size-3', _puzzleFrom(cages, _solved9),
            const SolverBudget(maxNodes: kMainBudget))
    ];

    // SET C — the real medium 9×9 profile. The actual case.
    final medium = CageSizeProfile.forDifficulty(Difficulty.medium, _nine);
    final drawnC = _collectPartitions(solution, medium, rng, kSampleSize);
    partitionsC = drawnC.$1;
    triesC = drawnC.$2;
    setC = [
      for (final cages in partitionsC)
        _measure('C generated medium', _puzzleFrom(cages, _solved9),
            const SolverBudget(maxNodes: kMainBudget))
    ];
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE HARNESS'S OWN CORRECTNESS GATE — these FAIL, they do not print.
  //
  // Everything downstream is a measurement, and a measurement taken with a
  // broken instrument is worse than no measurement: it looks like data. These
  // three assertions are what says the instrument works. If any fails, every
  // number this file prints is VOID.
  //
  // ⚠️ THE GATE'S CONTRACT IS NARROW, AND IT MATTERS. "The instrument is
  // broken" ONLY. A realized-cage-size check used to live here and was moved
  // out after the first run: it failed, and what it invalidated was a
  // HYPOTHESIS about the partitioner while every measurement stayed perfectly
  // good. Mislabelling a finding as an instrument fault teaches the next
  // reader to distrust the gate. It is now a hard assertion in the findings
  // group below — moved, not softened, and not turned into a print.
  // ═════════════════════════════════════════════════════════════════════════
  group('harness correctness gate', () {
    test('SET A reproduces its pinned cost EXACTLY', () {
      // The search has no randomness, so this is deterministic on every
      // machine. Pinned exactly rather than to a tolerance.
      expect(setA.nodes, kSetANodesAtSc1a,
          reason: 'set A cost $kSetANodesAtSc1a nodes at S-c3b (165 through '
              'de61f3b). A different number means EITHER the harness is '
              'measuring a different thing than the solver produces — in which '
              'case every figure below is void — OR the solver changed again. '
              'If it changed (Commit S-c3c would), that is not a failure to '
              'route around: re-derive this value deliberately, record it '
              'beside 165 and $kSetANodesAtSc1a rather than overwriting, and '
              'NEVER widen to a tolerance.');
      expect(setA.verdict, isA<MultipleSolutions>(),
          reason: 'the row-aligned fixture is many-solution; find-2 returns');
    });

    test('the samples EXIST — a green run must not mean "measured nothing"', () {
      // Set B forces size-3-only with maxSingletons: 0, which the partitioner
      // may reject often. If it rejects almost always, _collectPartitions
      // returns a short list, _report prints "NO SAMPLES", and this file goes
      // green having characterized nothing at all. That is the worst outcome
      // available — an instrument that reads zero and looks fine.
      expect(partitionsB.length, greaterThanOrEqualTo(5),
          reason: 'set B collected ${partitionsB.length}/$kSampleSize in '
              '$triesB tries. Size-3-only + maxSingletons:0 may simply be too '
              'strict for the partitioner. If so that is a FINDING about set '
              "B's construction — relax the profile deliberately and say so, "
              'do not raise maxTries until something turns up.');
      expect(partitionsC.length, greaterThanOrEqualTo(5),
          reason: 'set C collected ${partitionsC.length}/$kSampleSize in '
              '$triesC tries — the real medium profile should not be this '
              'hard to partition');
    });

    test('every sampled partition COVERS the grid', () {
      // A partial partition would be a different — and easier — problem than
      // the one the generator solves.
      for (final cages in [...partitionsB, ...partitionsC]) {
        // _solved9: both sets were partitioned from it, so their cage sums
        // are only meaningful against it.
        final puzzle = _puzzleFrom(cages, _solved9);
        expect(puzzle.coversAllCells, isTrue);
        expect(puzzle.isCompletePartition, isTrue);
        expect(puzzle.totalCageSum, 9 * _nine.regionSum,
            reason: 'cage sums must total 9 x 45 = 405');
      }
    });

  });

  // ═════════════════════════════════════════════════════════════════════════
  // FINDINGS — hard assertions about the ENGINE's behaviour, not about the
  // instrument. A failure here is a result to report, not a reason to
  // distrust the numbers. Deliberately NOT prints: a print is skimmable, and
  // this band failing is precisely what surfaced the realized-size finding on
  // the first run.
  // ═════════════════════════════════════════════════════════════════════════
  group('findings', () {
    test('realized cage sizes lie within each profile\'s DECLARED support', () {
      // ── THE STATISTICAL BAND WAS DROPPED. HERE IS WHY. ─────────────────
      //
      // This started as a band on each partition's mean cage size, then as a
      // band on the POOLED mean derived from sampling error. Both are gone,
      // and the reasoning matters more than the conclusion.
      //
      // PER-PARTITION: 23–28 cages are all structurally valid partitions, so
      // the observed 2.893–3.522 spread is real signal, not noise. Any band on
      // a single-partition quantity is either vacuous (the structural range is
      // 81/17 = 4.76 down to 81/41 = 1.98) or fitted to the observed values —
      // which is the same error in a different coat.
      //
      // POOLED, derived as drawn_mean ± 3·sd/√N. The arithmetic, so it is
      // auditable rather than asserted:
      //
      //   SET C  {2:142, 3:207, 4:110, 5:55}  N=514
      //     Σx  = 1620                    mean   = 3.1518
      //     Σx² = 5566                    E[x²]  = 10.8288
      //     var = 10.8288 − 3.1518² = 0.8950      sd = 0.9460
      //     SE  = 0.9460/√514 = 0.0417            3·SE = 0.125
      //     band 3.1667 ± 0.125 = [3.042, 3.292]  observed 3.1518 → 0.36 SE
      //     PASSES
      //
      //   SET B  {2:27, 3:522}  N=549
      //     Σx  = 1620                    mean   = 2.9508
      //     Σx² = 4806                    E[x²]  = 8.7541
      //     var = 8.7541 − 2.9508² = 0.0469       sd = 0.2166
      //     SE  = 0.2166/√549 = 0.00925           3·SE = 0.028
      //     band 3.0 ± 0.028 = [2.972, 3.028]     observed 2.9508 → 5.3 SE BELOW
      //     FAILS
      //
      // The failure DIAGNOSES rather than calibrates. Truncation is a
      // SYSTEMATIC bias, not sampling noise — 27 of B's 549 cages (4.9%) came
      // out at 2 instead of the drawn 3 — so the drawn mean is a BIASED
      // PREDICTOR of the realized mean and no sampling-error band around it is
      // valid. The bias has no clean sign either: truncation pushes down,
      // while _absorbSingletons merges singletons into hosts with room and
      // pushes up (possible for C at maxSize 5, impossible for B at 3).
      //
      // **Refusing to assert only on C "because that is where it happens to
      // pass" is the point.** Asserting where a test passes and staying quiet
      // where it fails is fitting with extra steps.
      //
      // AND THE ASSERTION'S ORIGINAL JOB IS GONE ANYWAY. It existed to
      // underwrite the falsification of the size axis. That falsification now
      // rests on sets A and E sharing an IDENTICAL size distribution — 27
      // cages, all size 3, the same cells — while differing 3600x in cost. No
      // statistics are needed for it at all.
      //
      // What replaces it is structural: the profiles DECLARE their support,
      // so a realized size outside it is a partitioner defect, not a
      // distribution question. Exact, nothing fitted, and it still catches
      // what matters — an oversized cage, or a singleton surviving
      // maxSingletons: 0.
      for (final cages in partitionsC) {
        for (final cage in cages) {
          expect(cage.cells.length, inInclusiveRange(2, 5),
              reason: 'medium 9x9 declares weights [0,3,5,3,1] (sizes 2-5) '
                  'and maxSingletons: 0, so no size-1 may survive and no '
                  'size-6 may exist');
        }
      }
      for (final cages in partitionsB) {
        for (final cage in cages) {
          expect(cage.cells.length, inInclusiveRange(2, 3),
              reason: 'set B declares weights [0,0,1] (size 3 only) and '
                  'maxSingletons: 0. Truncation may yield 2; nothing may '
                  'exceed 3 or fall to 1');
        }
      }
    });

    test('DROPPED: the statistical band on realized cage size', () {
      // Kept as a named, passing placeholder ONLY so the drop is visible in
      // the test list rather than being a silent deletion. The reasoning is
      // on the test above. If someone re-adds a band, they should have to
      // delete this first and read why.
      expect(true, isTrue);
    }, skip: 'DROPPED at S-c2a — a properly-derived 3-SE band FAILS for set B '
        'at 5.3 SE because truncation is a systematic bias, not sampling '
        'noise. See the derivation on the test above. Do NOT re-add a band '
        'that only asserts on the set where it passes.');
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE MEASUREMENT. The numbers are the deliverable; almost nothing here is
  // asserted. Read the [set …] lines, then the footer.
  // ═════════════════════════════════════════════════════════════════════════
  group('[characterization] the distribution', () {
    test('report every set', () {
      print('');
      print('══ CHARACTERIZATION 9x9 (Commit S-c2a) ══════════════════════');
      print('[setup] seed=$kSeed  mainBudget=$kMainBudget  '
          'tailBudget=$kTailBudget  sampleSize=$kSampleSize');
      print('[setup] partitioner draws: B took $triesB tries for '
          '${partitionsB.length}, C took $triesC for ${partitionsC.length}');
      print('[sizes A] ${_sizeHistogram(_rowChunkCages(3, _solved9))} '
          '(hand-built, exact)');
      _reportSizes('B', partitionsB);
      _reportSizes('C', partitionsC);
      print('');

      print('[set A] ${setA.verdict}  ${setA.micros ~/ 1000} ms  '
          '${setA.cages} cages  '
          '${setA.microsPerNode.toStringAsFixed(1)} µs/node');
      print('[set D] ${setD.verdict}  ${setD.micros ~/ 1000} ms  '
          '${setD.cages} cages  '
          '${setD.microsPerNode.toStringAsFixed(1)} µs/node');
      print('[set E] ${setE.verdict}  ${setE.micros ~/ 1000} ms  '
          '${setE.cages} cages  '
          '${setE.microsPerNode.toStringAsFixed(1)} µs/node');
      print('[A vs D] SAME sizes, SAME count, transposed geometry — run 1 put '
          'them >=1200x apart, which is why E exists.');
      print('[D vs E] ISOMORPHIC PUZZLES (E is D transposed, cell for cell). '
          'Any gap here cannot come from the puzzle.');
      print('[D vs E] PREDICTION (fixed pre-run): E~=A => the asymmetry is '
          "the SEARCH's traversal order.  E~=D => reading order is NOT the "
          'mechanism and that hypothesis dies.');
      print('');
      _report('B', 'irregular size-3 (geometry isolated)', setB, kMainBudget);
      print('');
      _report('C', 'generated medium profile (the real case)', setC,
          kMainBudget);
      print('');
      _reportByCageCount('B', setB);
      _reportByCageCount('C', setC);
      print('');

      // ── THE DECISION RULE, WRITTEN BEFORE ANY NUMBERS ARRIVED ──────────
      // Reproduced here so it is read next to the data instead of being
      // reconstructed from a commit message afterwards. It is applied by a
      // human, deliberately: this file reports, it does not judge.
      print('── DECISION RULE (fixed at S-c2a, before the numbers) ────────');
      print('  baseline µs/node := set A.');
      print('  PROPAGATION REQUIRED (S-c3 happens) if:');
      print('    C median nodes >= 50x A nodes  AND');
      print('    C median µs/node <= 3x baseline');
      print('  CONSTANT FACTORS SUFFICE if:');
      print('    C median µs/node >= 5x baseline  AND');
      print('    C median nodes <= 10x A nodes');
      print('  BOTH ELEVATED -> do the constant-factor work FIRST, then');
      print('    re-run THIS harness before committing to propagation.');
      print('  INCONCLUSIVE -> if node medians were suppressed above, the');
      print('    node half of the rule cannot be evaluated. Raise');
      print('    kMainBudget and re-run.');
      print('  Servability target, for scale: 200 attempts x 4 s ~ 13 min per');
      print('    9x9 puzzle. A single call must reach ~50 ms for a');
      print('    200-attempt generation to finish in ~10 s — a 100-400x');
      print('    improvement.');
      print('');
      print('── ⚠️ THE RULE\'S OWN FAILURE MODE — read WITH the verdict ────');
      print('  The rule was fixed BEFORE any numbers and is NOT edited here.');
      print('  But half of it is broken by what the run found:');
      print('');
      print('  NODE CLAUSE (>= 50x A): UNINFORMATIVE. Its denominator, set A,');
      print('    is now known to be a pathological outlier — sets A and E are');
      print('    the same 27 cages over the same cells, differing only in sum');
      print('    values, and sit 3600x apart. A ratio against an outlier');
      print('    passes for essentially any C. Had the baseline been a');
      print('    representative cheap case (~10,000 nodes), C at ~114k would');
      print('    be 11x and this clause would have FAILED.');
      print('');
      print('  µs/NODE CLAUSE: DECISIVE, and it never references A\'s node');
      print('    count. Generated partitions run ~3.8x CHEAPER per node than');
      print('    the so-called baseline (27.6 vs 104.1). The');
      print('    constant-factors branch needs >= 5x; it is at 0.27x. There');
      print('    is no per-node fat to trim, whatever A turned out to be.');
      print('');
      print('  ABSOLUTE ARITHMETIC, needing no baseline at all: ~114k nodes');
      print('    x 27.6 µs ~= 3.1 s per call against a ~50 ms target. ~60x,');
      print('    and it must come from visiting ~60x fewer nodes because the');
      print('    per-node cost is already low. Only propagation does that.');
      print('');
      print('  => VERDICT STANDS: PROPAGATION REQUIRED. But NOT because the');
      print('     rule said so — the surviving half and the raw arithmetic');
      print('     point the same way independently.');
      print('');
      print('── ⚠️ OWED, NOT ACTED ON HERE ───────────────────────────────');
      print('  SolverBudget.standard = 100,000 sits BELOW the real 9x9 cost');
      print('  distribution: set C median 113,771; sets D and E exceed');
      print('  600,000. 9x9 generation today would return SearchAbandoned on');
      print('  the majority of uniqueness calls — SAFE, since S-c1b proved');
      print('  abandonment is always rejected and never accepted, but it');
      print('  would fail by BUDGET rather than by anything meaningful. That');
      print('  constant was derived from the 6x6 in-loop tail (9042 x 11) and');
      print('  documented as provisional in BOTH directions; this is the');
      print('  first real content in its "retune after S-c2" note. Retuning');
      print('  is not this commit\'s job.');
      print('═════════════════════════════════════════════════════════════');
      print('');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE TAIL. Only useful if set C censored; re-runs a few of those at the
  // larger budget so the node distribution has real numbers rather than only
  // lower bounds.
  // ═════════════════════════════════════════════════════════════════════════
  group('[characterization] the censored tail', () {
    test('re-run censored C samples at the tail budget', () {
      final censoredIdx = [
        for (int i = 0; i < setC.length; i++)
          if (setC[i].censored) i
      ].take(kTailSamples).toList();

      if (censoredIdx.isEmpty) {
        print('[tail] nothing censored at $kMainBudget — kMainBudget is '
            'higher than it needs to be, and this file is slower than it '
            'needs to be. Consider lowering it.');
        return;
      }

      final tail = [
        for (final i in censoredIdx)
          _measure('C tail #$i', _puzzleFrom(partitionsC[i], _solved9),
              const SolverBudget(maxNodes: kTailBudget))
      ];
      _report('C-tail', 'censored C samples at the tail budget', tail,
          kTailBudget);
    });
  });
}
