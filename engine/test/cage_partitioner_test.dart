import 'dart:math';

import 'package:killer_engine/engine.dart';
// SolvedGridBuilder is not exported (the classic-solver containment seam) —
// Q's tests need real solved grids to partition, so they name src/ the same
// way the generator will.
import 'package:killer_engine/src/solved_grid_builder.dart';
import 'package:test/test.dart';

const _builder = SolvedGridBuilder();
const _partitioner = CagePartitioner();

/// Every difficulty the partitioner is expected to serve. Expert is excluded
/// deliberately: it needs rung 6, which does not exist, and the generator
/// rejects it structurally (Commit R's unsatisfiable-tier pre-check). A cage
/// PARTITION for Expert is meaningless until there is a grader that can
/// certify one.
const _tiers = [
  Difficulty.beginner,
  Difficulty.easy,
  Difficulty.medium,
  Difficulty.hard,
];

Board _solutionFor(GridConfig cfg, int seed) =>
    _builder.build(cfg, Random(seed));

/// The solved-grid digits a cage covers, in the cage's canonical cell order.
List<int> _digitsOf(Cage cage, Board solution) =>
    [for (final (r, c) in cage.cells) solution.valueAt(r, c)];

int _sumOf(Cage cage, Board solution) =>
    _digitsOf(cage, solution).fold(0, (a, b) => a + b);

int _singletonCount(List<Cage> cages) =>
    cages.where((c) => c.size == 1).length;

/// A stable string for the whole partition, for equality comparisons. Cage
/// creation order is part of the identity — two partitions holding the same
/// cages in a different order are NOT the same draw.
String _canonical(List<Cage> cages) =>
    cages.map((c) => '${c.sum}:${c.cells.join()}').join('|');

/// Whether a cage's cells form one orthogonally connected blob.
///
/// Load-bearing: a Killer cage must be contiguous to be drawable as a single
/// dashed polygon (invariant #7). The grow algorithm gives this for free, but
/// the singleton-ABSORB post-pass could break it by merging a cell into a
/// cage it only touches diagonally — so it is asserted, not assumed.
bool _isConnected(Cage cage) {
  final remaining = cage.cells.toSet();
  final start = cage.cells.first;
  remaining.remove(start);
  final queue = <(int, int)>[start];
  while (queue.isNotEmpty) {
    final (r, c) = queue.removeLast();
    for (final (nr, nc) in [(r - 1, c), (r + 1, c), (r, c - 1), (r, c + 1)]) {
      if (remaining.remove((nr, nc))) queue.add((nr, nc));
    }
  }
  return remaining.isEmpty;
}

// ═══════════════════════════════════════════════════════════════════════════
// A — CageSizeProfile
// ═══════════════════════════════════════════════════════════════════════════

void profileGroup() {
  group('CageSizeProfile', () {
    test('weights are well formed for every tier and size', () {
      for (final cfg in [GridConfig.six(), GridConfig.classic9()]) {
        for (final tier in _tiers) {
          final p = CageSizeProfile.forDifficulty(tier, cfg);
          expect(p.weights, isNotEmpty, reason: '$tier ${cfg.size}');
          expect(p.weights.every((w) => w >= 0), isTrue);
          expect(p.weights.any((w) => w > 0), isTrue,
              reason: 'at least one size must be drawable');
          expect(p.weights.length, p.maxSize);
          expect(p.maxSingletons, greaterThanOrEqualTo(0));
        }
      }
    });

    test('maxSize never exceeds 5, nor the digit count', () {
      // Size 1–5 is the spec's range; a cage also cannot exceed config.size
      // digits without repeating one, which Cage's constructor forbids.
      for (final cfg in [GridConfig.six(), GridConfig.classic9()]) {
        for (final tier in _tiers) {
          final p = CageSizeProfile.forDifficulty(tier, cfg);
          expect(p.maxSize, lessThanOrEqualTo(5));
          expect(p.maxSize, lessThanOrEqualTo(cfg.size));
          expect(p.maxSize, greaterThanOrEqualTo(1));
        }
      }
    });

    test('drawSize stays within 1..maxSize', () {
      final cfg = GridConfig.classic9();
      for (final tier in _tiers) {
        final p = CageSizeProfile.forDifficulty(tier, cfg);
        final rng = Random(4);
        for (var i = 0; i < 500; i++) {
          final size = p.drawSize(rng);
          expect(size, inInclusiveRange(1, p.maxSize));
        }
      }
    });

    test('drawSize never returns a zero-weight size', () {
      // The sharpest distribution assertion available without statistics: a
      // size the profile excluded must NEVER appear, however many draws.
      final cfg = GridConfig.classic9();
      for (final tier in _tiers) {
        final p = CageSizeProfile.forDifficulty(tier, cfg);
        final excluded = {
          for (var i = 0; i < p.weights.length; i++)
            if (p.weights[i] == 0) i + 1,
        };
        final rng = Random(5);
        for (var i = 0; i < 2000; i++) {
          expect(excluded.contains(p.drawSize(rng)), isFalse,
              reason: '$tier drew an excluded size');
        }
      }
    });

    test('drawSize reaches every positive-weight size', () {
      final cfg = GridConfig.classic9();
      for (final tier in _tiers) {
        final p = CageSizeProfile.forDifficulty(tier, cfg);
        final rng = Random(6);
        final seen = <int>{};
        for (var i = 0; i < 5000; i++) {
          seen.add(p.drawSize(rng));
        }
        for (var i = 0; i < p.weights.length; i++) {
          if (p.weights[i] > 0) {
            expect(seen.contains(i + 1), isTrue,
                reason: '$tier never drew size ${i + 1}');
          }
        }
      }
    });

    test('drawSize is deterministic for a seed', () {
      final p = CageSizeProfile.forDifficulty(
          Difficulty.medium, GridConfig.classic9());
      List<int> draws() {
        final rng = Random(21);
        return [for (var i = 0; i < 50; i++) p.drawSize(rng)];
      }

      expect(draws(), draws());
    });

    test('harder tiers skew larger, and Hard forbids singletons', () {
      // The profile only BIASES; the grader decides the tier. But the bias
      // must exist and point the right way: bigger cages weaken rung 1's
      // grip, which is what forces the Rule of 45.
      final cfg = GridConfig.classic9();
      double mean(Difficulty d) {
        final p = CageSizeProfile.forDifficulty(d, cfg);
        final rng = Random(7);
        var total = 0;
        for (var i = 0; i < 5000; i++) {
          total += p.drawSize(rng);
        }
        return total / 5000;
      }

      expect(mean(Difficulty.hard), greaterThan(mean(Difficulty.beginner)));
      expect(
          CageSizeProfile.forDifficulty(Difficulty.hard, cfg).maxSingletons, 0);
    });

    test('6x6 and 9x9 profiles DIFFER — they are re-derived, not scaled', () {
      // The anti-transfer assertion. See the 6x6 arithmetic group below for
      // WHY the two sizes need different weights; this pins that they do.
      for (final tier in _tiers) {
        final six = CageSizeProfile.forDifficulty(tier, GridConfig.six());
        final nine = CageSizeProfile.forDifficulty(tier, GridConfig.classic9());
        expect(six.weights, isNot(nine.weights), reason: '$tier');
      }
    });

    // ═══════════════════════════════════════════════════════════════════════
    // EXPERT — 9x9 only, and it must EXIST even though rung 6 does not.
    //
    // Why this row is here: the generator's unsatisfiable-tier pre-check is
    // DERIVED, so the moment a rung-6 ladder entry exists, 9x9 Expert stops
    // being unsatisfiable and the loop proceeds to look up a cage-size
    // profile. Without an Expert row that lookup threw ArgumentError — which
    // made the fenced claim "it unlocks itself when rung 6 lands, no
    // special-case edit" simply FALSE. Cage-size bias is independent of
    // whether a technique rung is built, so the profile belongs here now.
    //
    // 6x6 Expert stays ABSENT on purpose: tierFor clamps every 6x6 rung to at
    // most Hard, so no 6x6 puzzle can ever grade Expert and a profile for it
    // would describe a partition that can never be accepted.
    // ═══════════════════════════════════════════════════════════════════════
    test('9x9 Expert has a profile — the rung-6 unlock depends on it', () {
      final p = CageSizeProfile.forDifficulty(
          Difficulty.expert, GridConfig.classic9());
      expect(p.weights, isNotEmpty);
      expect(p.weights.any((w) => w > 0), isTrue);
      expect(p.weights.last, greaterThan(0), reason: 'no trailing zero');
      expect(p.maxSize, inInclusiveRange(1, 5));
      expect(p.maxSingletons, 0, reason: 'Expert tolerates no singletons');
    });

    test('9x9 Expert skews at least as large as Hard', () {
      // Direction-of-bias check, not a magic number: bigger cages admit more
      // combinations, starve rung 1, and push the solve deeper — which is
      // what the hardest tier needs. Expert must not be SOFTER than Hard.
      final cfg = GridConfig.classic9();
      double mean(Difficulty d) {
        final p = CageSizeProfile.forDifficulty(d, cfg);
        var weighted = 0;
        var total = 0;
        for (var i = 0; i < p.weights.length; i++) {
          weighted += (i + 1) * p.weights[i];
          total += p.weights[i];
        }
        return weighted / total;
      }

      expect(mean(Difficulty.expert),
          greaterThanOrEqualTo(mean(Difficulty.hard)));
    });

    test('6x6 Expert still THROWS — no 6x6 puzzle can grade Expert', () {
      // The asymmetry is deliberate. The generator's pre-check rejects 6x6
      // Expert before the profile is ever consulted, so this throw is a
      // backstop rather than a path anything reaches — but it must not
      // silently hand back a Hard profile, which would be a downgrade.
      expect(
          () => CageSizeProfile.forDifficulty(
              Difficulty.expert, GridConfig.six()),
          throwsA(isA<ArgumentError>()));
    });

    test('6x6 caps cage size at 4', () {
      // DERIVED, not transferred. On 6x6 the digits are 1..6, so a 5-cell
      // cage covers 5 of 6 digits: its digit set is the full range minus one
      // digit, which rung 1 pins almost immediately. The same 5-cell cage on
      // 9x9 covers 5 of 9 and stays genuinely ambiguous. Large cages
      // therefore do the OPPOSITE job on 6x6 than on 9x9, and the cap is the
      // consequence.
      for (final tier in _tiers) {
        expect(CageSizeProfile.forDifficulty(tier, GridConfig.six()).maxSize,
            lessThanOrEqualTo(4),
            reason: '$tier');
      }
    });
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// B — partition structural invariants, run against BOTH sizes
// ═══════════════════════════════════════════════════════════════════════════

void partitionGroup(String label, GridConfig Function() make) {
  group('CagePartitioner — invariants ($label)', () {
    late GridConfig cfg;
    setUp(() => cfg = make());

    /// Every (tier, seed) pair the invariant tests sweep. Ten seeds per tier
    /// so a passing result is not one lucky draw.
    void forEachPartition(
        void Function(List<Cage>, Board, CageSizeProfile) check) {
      for (final tier in _tiers) {
        final profile = CageSizeProfile.forDifficulty(tier, cfg);
        for (var seed = 0; seed < 10; seed++) {
          final solution = _solutionFor(cfg, seed);
          final cages =
              _partitioner.partition(cfg, solution, profile, Random(seed));
          if (cages == null) continue; // cheap failure; Commit R retries
          check(cages, solution, profile);
        }
      }
    }

    test('covers every cell exactly once', () {
      forEachPartition((cages, solution, _) {
        final seen = <(int, int)>{};
        var total = 0;
        for (final cage in cages) {
          for (final cell in cage.cells) {
            expect(seen.add(cell), isTrue, reason: 'cell $cell claimed twice');
            total++;
          }
        }
        expect(total, cfg.totalCells);
        expect(seen.length, cfg.totalCells);
      });
    });

    test('is a complete partition by KillerPuzzle\'s own gate', () {
      // Not a restatement of the test above: this runs the generator's real
      // acceptance predicate, which also checks the SUM total.
      forEachPartition((cages, solution, _) {
        final puzzle = KillerPuzzle(
          config: cfg,
          cages: cages,
          board: Board.empty(cfg),
          solution: solution,
        );
        expect(puzzle.coversAllCells, isTrue);
        expect(puzzle.hasConsistentSumTotal, isTrue);
        expect(puzzle.isCompletePartition, isTrue);
      });
    });

    test('total cage sum equals size * regionSum', () {
      // DERIVED per size: 9 x 45 = 405 on 9x9, 6 x 21 = 126 on 6x6.
      forEachPartition((cages, solution, _) {
        final total = cages.fold(0, (a, c) => a + c.sum);
        expect(total, cfg.size * cfg.regionSum);
      });
    });

    test('NO DUPLICATE DIGIT within any cage (vs the solved grid)', () {
      // The invariant the annexation rule exists to guarantee. Enforced at
      // join time, so this can only fail if the growth rule or the absorb
      // post-pass is wrong.
      forEachPartition((cages, solution, _) {
        for (final cage in cages) {
          final digits = _digitsOf(cage, solution);
          expect(digits.toSet().length, digits.length,
              reason: 'cage $cage repeats a digit: $digits');
        }
      });
    });

    test('every cage sum is the sum of its solved-grid digits', () {
      forEachPartition((cages, solution, _) {
        for (final cage in cages) {
          expect(cage.sum, _sumOf(cage, solution), reason: '$cage');
        }
      });
    });

    test('every cage size lies within 1..profile.maxSize', () {
      forEachPartition((cages, _, profile) {
        for (final cage in cages) {
          expect(cage.size, inInclusiveRange(1, profile.maxSize),
              reason: '$cage');
        }
      });
    });

    test('every cage is orthogonally connected', () {
      forEachPartition((cages, _, _) {
        for (final cage in cages) {
          expect(_isConnected(cage), isTrue, reason: 'disjoint cage: $cage');
        }
      });
    });

    test('every cage sum lies within the bounds derived from config.digits',
        () {
      // Cage's constructor would throw otherwise. Because no-dup is enforced
      // AT ANNEXATION, a cage's digits are distinct by construction and this
      // can never be violated — the assertion pins that reasoning.
      forEachPartition((cages, _, _) {
        for (final cage in cages) {
          expect(
              cage.sum,
              inInclusiveRange(Cage.minSumFor(cfg, cage.size),
                  Cage.maxSumFor(cfg, cage.size)),
              reason: '$cage');
        }
      });
    });

    test('singleton count never exceeds profile.maxSingletons', () {
      forEachPartition((cages, _, profile) {
        expect(
            _singletonCount(cages), lessThanOrEqualTo(profile.maxSingletons));
      });
    });

    test('succeeds for most seeds — the algorithm is not uselessly failing',
        () {
      // A canary, not a contract. partition() may return null (Commit R
      // retries), but a partitioner that almost always failed would burn the
      // whole attempt budget while still passing every invariant above.
      for (final tier in _tiers) {
        final profile = CageSizeProfile.forDifficulty(tier, cfg);
        var ok = 0;
        for (var seed = 0; seed < 20; seed++) {
          final solution = _solutionFor(cfg, seed);
          if (_partitioner.partition(cfg, solution, profile, Random(seed)) !=
              null) {
            ok++;
          }
        }
        expect(ok, greaterThan(10), reason: '$tier succeeded only $ok/20');
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // C — determinism (invariant #6)
  // ═════════════════════════════════════════════════════════════════════════

  group('CagePartitioner — determinism ($label)', () {
    late GridConfig cfg;
    setUp(() => cfg = make());

    test('same seed produces the identical partition', () {
      final profile = CageSizeProfile.forDifficulty(Difficulty.medium, cfg);
      final solution = _solutionFor(cfg, 3);
      final a = _partitioner.partition(cfg, solution, profile, Random(99));
      final b = _partitioner.partition(cfg, solution, profile, Random(99));
      expect(a, isNotNull);
      expect(_canonical(a!), _canonical(b!));
    });

    test('CONSUMES the rng stream rather than re-seeding it', () {
      // Commit R re-partitions on the SAME Random object. If partition()
      // re-seeded internally, every attempt would produce the identical
      // partition and the retry loop would spin to exhaustion on one input.
      final profile = CageSizeProfile.forDifficulty(Difficulty.medium, cfg);
      final solution = _solutionFor(cfg, 3);
      final rng = Random(99);
      final first = _partitioner.partition(cfg, solution, profile, rng);
      final second = _partitioner.partition(cfg, solution, profile, rng);
      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(_canonical(first!), isNot(_canonical(second!)));
    });

    test('the whole re-partition SEQUENCE is reproducible', () {
      // This is the property that makes "attempt N is reproducible" true in
      // Commit R: not just the first draw, but the stream through repeated
      // rejected attempts.
      final profile = CageSizeProfile.forDifficulty(Difficulty.medium, cfg);
      final solution = _solutionFor(cfg, 3);
      List<String> fiveAttempts() {
        final rng = Random(99);
        return [
          for (var i = 0; i < 5; i++)
            _canonical(
                _partitioner.partition(cfg, solution, profile, rng) ?? []),
        ];
      }

      expect(fiveAttempts(), fiveAttempts());
    });

    test('different seeds produce different partitions', () {
      final profile = CageSizeProfile.forDifficulty(Difficulty.medium, cfg);
      final solution = _solutionFor(cfg, 3);
      final seen = <String>{};
      for (var seed = 0; seed < 8; seed++) {
        final cages =
            _partitioner.partition(cfg, solution, profile, Random(seed));
        if (cages != null) seen.add(_canonical(cages));
      }
      expect(seen.length, greaterThan(1));
    });
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// D — seed policy is a live PARAMETER, not decoration
// ═══════════════════════════════════════════════════════════════════════════

void seedPolicyGroup() {
  group('SeedPolicy', () {
    final cfg = GridConfig.classic9();
    final profile = CageSizeProfile.forDifficulty(Difficulty.medium, cfg);

    test('readingOrder seeds its first cage at (0,0)', () {
      // The policy's defining behaviour, and the cheapest possible proof the
      // parameter is actually consulted.
      const reading = CagePartitioner(seedPolicy: SeedPolicy.readingOrder);
      final cages =
          reading.partition(cfg, _solutionFor(cfg, 1), profile, Random(1));
      expect(cages, isNotNull);
      expect(cages!.first.contains(0, 0), isTrue);
    });

    test('mostConstrained seeds its first cage at a corner', () {
      // On an empty grid the cells with the fewest unassigned orthogonal
      // neighbours are exactly the four corners (2 each; edges have 3,
      // interiors 4). Ties break randomly, so the assertion is "a corner",
      // not a specific one.
      final last = cfg.size - 1;
      final corners = {(0, 0), (0, last), (last, 0), (last, last)};
      final cages =
          _partitioner.partition(cfg, _solutionFor(cfg, 1), profile, Random(1));
      expect(cages, isNotNull);
      expect(cages!.first.cells.any(corners.contains), isTrue,
          reason: 'first cage ${cages.first} holds no corner');
    });

    test('the two policies produce different partitions', () {
      // Guards against a partitioner that accepts the parameter and ignores
      // it. Asserted across seeds rather than on one, so it cannot go flaky
      // on a coincidental match.
      const reading = CagePartitioner(seedPolicy: SeedPolicy.readingOrder);
      var differing = 0;
      for (var seed = 0; seed < 5; seed++) {
        final solution = _solutionFor(cfg, seed);
        final a = _partitioner.partition(cfg, solution, profile, Random(seed));
        final b = reading.partition(cfg, solution, profile, Random(seed));
        if (a != null && b != null && _canonical(a) != _canonical(b)) {
          differing++;
        }
      }
      expect(differing, greaterThan(0));
    });

    test('each policy is independently deterministic', () {
      for (final policy in SeedPolicy.values) {
        final p = CagePartitioner(seedPolicy: policy);
        final solution = _solutionFor(cfg, 2);
        final a = p.partition(cfg, solution, profile, Random(8));
        final b = p.partition(cfg, solution, profile, Random(8));
        expect(_canonical(a ?? []), _canonical(b ?? []), reason: '$policy');
      }
    });

    test('mostConstrained is the default', () {
      // Recorded as a test so a silent default flip fails loudly.
      expect(const CagePartitioner().seedPolicy, SeedPolicy.mostConstrained);
    });
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// E — the singleton policy: absorb, then cap-and-reject
// ═══════════════════════════════════════════════════════════════════════════

void singletonGroup() {
  group('singleton policy', () {
    test('maxSingletons: 0 is honoured absolutely, never approximately', () {
      // The contract: with a zero allowance, partition() either returns a
      // partition with NO singletons or returns null. It must never return a
      // partition that quietly contains one — that is the "silent weaker
      // result" failure mode the whole generator design forbids.
      for (final cfg in [GridConfig.six(), GridConfig.classic9()]) {
        final strict = CageSizeProfile.forDifficulty(Difficulty.hard, cfg);
        expect(strict.maxSingletons, 0, reason: 'fixture assumption');
        for (var seed = 0; seed < 25; seed++) {
          final cages = _partitioner.partition(
              cfg, _solutionFor(cfg, seed), strict, Random(seed));
          if (cages == null) continue;
          expect(_singletonCount(cages), 0,
              reason: '${cfg.size}x${cfg.size} seed $seed leaked a singleton');
        }
      }
    });

    test('a rejected partition returns null — it does not throw', () {
      // Cheap failure is the contract Commit R's retry loop is built on. A
      // throw would abort the whole generation request instead of costing
      // one attempt.
      final cfg = GridConfig.classic9();
      final strict = CageSizeProfile.forDifficulty(Difficulty.hard, cfg);
      for (var seed = 0; seed < 25; seed++) {
        expect(
            () => _partitioner.partition(
                cfg, _solutionFor(cfg, seed), strict, Random(seed)),
            returnsNormally);
      }
    });

    test('absorbed cells keep their cage connected and duplicate-free', () {
      // The absorb post-pass is the one place a singleton is merged into a
      // NEIGHBOURING cage, and it is the only step that can retroactively
      // break either invariant. Swept over every tier and both sizes.
      for (final cfg in [GridConfig.six(), GridConfig.classic9()]) {
        for (final tier in _tiers) {
          final profile = CageSizeProfile.forDifficulty(tier, cfg);
          for (var seed = 0; seed < 8; seed++) {
            final solution = _solutionFor(cfg, seed);
            final cages =
                _partitioner.partition(cfg, solution, profile, Random(seed));
            if (cages == null) continue;
            for (final cage in cages) {
              expect(_isConnected(cage), isTrue, reason: '$tier $cage');
              final digits = _digitsOf(cage, solution);
              expect(digits.toSet().length, digits.length,
                  reason: '$tier $cage');
              expect(cage.size, lessThanOrEqualTo(profile.maxSize),
                  reason: 'absorb pushed $cage past maxSize');
            }
          }
        }
      }
    });
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// F — 6x6 arithmetic, RE-DERIVED from config.digits (the Commit L trap)
// ═══════════════════════════════════════════════════════════════════════════

void sixBySixArithmeticGroup() {
  group('6x6 arithmetic — re-derived, never transferred from 9x9', () {
    final six = GridConfig.six();
    final nine = GridConfig.classic9();

    test('the grid totals differ: 6 x 21 = 126 vs 9 x 45 = 405', () {
      expect(six.regionSum, 21); // 1+2+3+4+5+6
      expect(nine.regionSum, 45); // 1+...+9
      expect(six.size * six.regionSum, 126);
      expect(nine.size * nine.regionSum, 405);
    });

    test('2-cell cage sum bounds: 3..11 on 6x6, 3..17 on 9x9', () {
      // 6x6: min 1+2 = 3, max 5+6 = 11.
      // 9x9: min 1+2 = 3, max 8+9 = 17.
      // The minima coincide, which is exactly why transferring a fixture
      // between sizes LOOKS safe and is not.
      expect(Cage.minSumFor(six, 2), 3);
      expect(Cage.maxSumFor(six, 2), 11);
      expect(Cage.minSumFor(nine, 2), 3);
      expect(Cage.maxSumFor(nine, 2), 17);
    });

    test('3- and 4-cell bounds are likewise size-specific', () {
      expect(Cage.minSumFor(six, 3), 6); // 1+2+3
      expect(Cage.maxSumFor(six, 3), 15); // 4+5+6
      expect(Cage.minSumFor(six, 4), 10); // 1+2+3+4
      expect(Cage.maxSumFor(six, 4), 18); // 3+4+5+6

      expect(Cage.minSumFor(nine, 3), 6); // 1+2+3
      expect(Cage.maxSumFor(nine, 3), 24); // 7+8+9
      expect(Cage.minSumFor(nine, 4), 10); // 1+2+3+4
      expect(Cage.maxSumFor(nine, 4), 30); // 6+7+8+9
      expect(Cage.minSumFor(nine, 5), 15); // 1+2+3+4+5
      expect(Cage.maxSumFor(nine, 5), 35); // 5+6+7+8+9
    });

    test('THE TRAP: 2-cell sum 7 locks nothing on 6x6', () {
      // On 6x6, sum 7 admits 1+6, 2+5 and 3+4 — three pairs covering every
      // digit 1..6, so the cage mask is the full range and rung 1 gains
      // nothing. The "same" cage on 9x9 (sum 9) excludes digit 9, because
      // 9's partner would have to be 0. This asymmetry is what cost a red
      // test in Commit L, and it is why the 6x6 size weights are their own
      // table rather than a scaled 9x9 one.
      int pairsSummingTo(GridConfig cfg, int target) {
        var count = 0;
        for (final a in cfg.digits) {
          for (final b in cfg.digits) {
            if (a < b && a + b == target) count++;
          }
        }
        return count;
      }

      Set<int> digitsCovered(GridConfig cfg, int target) {
        final covered = <int>{};
        for (final a in cfg.digits) {
          for (final b in cfg.digits) {
            if (a < b && a + b == target) covered.addAll([a, b]);
          }
        }
        return covered;
      }

      // COMPUTED, not memorized: every digit on 6x6 sits in some pair
      // summing to 7, so the mask covers everything and narrows nothing.
      expect(pairsSummingTo(six, 7), 3);
      expect(digitsCovered(six, 7), six.digits.toSet(),
          reason: 'sum 7 narrows nothing on 6x6');

      // The 9x9 analogue DOES narrow: no pair summing to 9 uses digit 9.
      expect(digitsCovered(nine, 9).contains(9), isFalse,
          reason: 'digit 9 has no partner for a 2-cell sum of 9');
    });

    test('6x6 cages never exceed the digit count', () {
      // A cage cannot hold more cells than there are digits without
      // repeating one. On 6x6 that ceiling is 6, below 9x9's 9 — and below
      // it sits the profile cap of 4.
      final profile = CageSizeProfile.forDifficulty(Difficulty.hard, six);
      final cages =
          _partitioner.partition(six, _solutionFor(six, 1), profile, Random(1));
      if (cages != null) {
        for (final cage in cages) {
          expect(cage.size, lessThanOrEqualTo(six.size));
        }
      }
    });
  });
}

void main() {
  profileGroup();
  partitionGroup('6x6', GridConfig.six);
  partitionGroup('9x9', GridConfig.classic9);
  seedPolicyGroup();
  singletonGroup();
  sixBySixArithmeticGroup();
}
