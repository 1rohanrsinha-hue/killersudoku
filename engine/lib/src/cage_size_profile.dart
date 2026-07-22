import 'dart:math';

import 'grid_config.dart';
import 'tier_table.dart';

/// How large the cages of a puzzle should tend to be, per difficulty.
///
/// ## The profile BIASES; the grader DECIDES
///
/// Nothing here determines a puzzle's tier. Difficulty is the hardest
/// technique the solution REQUIRES, measured by `Grader` (invariant #3), and
/// the generator accepts a puzzle only when that measured tier matches the
/// request. This profile exists solely to make the requested tier *likely*
/// enough that the generate→verify→grade loop terminates in a sane number of
/// attempts. Reading it as "big cages mean Hard" inverts the design.
///
/// The bias that does exist points one way: **small cages feed rung 1.** A
/// 2-cell cage with an extreme sum locks its digits outright, which is the
/// only deduction available on a givens-free board. Large cages admit many
/// combinations, starve rung 1, and force the solver up to the Rule of 45 —
/// which is what a Hard puzzle needs.
///
/// ## Two separately derived tables, never one scaled
///
/// [_nineByNine] and [_sixBySix] are independent. See each table's own
/// derivation comment; the short version is that cage size means something
/// different when there are 6 digits than when there are 9, so a 9x9 weight
/// row transferred to 6x6 is simply wrong (CLAUDE.md's 6x6 gotcha, which
/// already cost a red test in Commit L).
class CageSizeProfile {
  /// Relative weight per cage size: `weights[i]` is the weight of size
  /// `i + 1`. A weight of 0 means that size is never DRAWN — though a
  /// singleton may still be FORCED by geometry, which is what
  /// [maxSingletons] governs.
  final List<int> weights;

  /// How many size-1 cages a finished partition may contain. Forced
  /// singletons are absorbed into a neighbour where possible; this is the
  /// ceiling on the ones that survive. 0 means a partition holding any
  /// singleton is rejected outright.
  final int maxSingletons;

  final int _totalWeight;

  /// Creates a profile.
  ///
  /// Throws [ArgumentError] if the weights are unusable — empty, negative,
  /// all-zero, or trailing in a zero (which would make [maxSize] claim a size
  /// that can never be drawn).
  CageSizeProfile({required List<int> weights, required this.maxSingletons})
      : weights = List.unmodifiable(weights),
        _totalWeight = weights.fold(0, (a, b) => a + b) {
    if (weights.isEmpty) {
      throw ArgumentError.value(weights, 'weights', 'must not be empty');
    }
    if (weights.any((w) => w < 0)) {
      throw ArgumentError.value(weights, 'weights', 'must be non-negative');
    }
    if (_totalWeight == 0) {
      throw ArgumentError.value(weights, 'weights', 'at least one must be > 0');
    }
    if (weights.last == 0) {
      throw ArgumentError.value(
          weights, 'weights', 'trailing zero: maxSize would be undrawable');
    }
    if (maxSingletons < 0) {
      throw ArgumentError.value(maxSingletons, 'maxSingletons', 'must be >= 0');
    }
  }

  /// The largest cage this profile can draw. Equal to `weights.length`,
  /// because a trailing zero weight is rejected above.
  int get maxSize => weights.length;

  /// Draws a target cage size in `1..maxSize`, weighted.
  ///
  /// DETERMINISM: the single `nextInt` indexes a cumulative walk over
  /// [weights], a `List` in fixed index order. No set is iterated here.
  int drawSize(Random rng) {
    final roll = rng.nextInt(_totalWeight);
    var cumulative = 0;
    for (int i = 0; i < weights.length; i++) {
      cumulative += weights[i];
      if (roll < cumulative) return i + 1;
    }
    // Unreachable: roll < _totalWeight, which is the final cumulative value.
    return weights.length;
  }

  /// The profile for [difficulty] at [config]'s grid size.
  ///
  /// Expert is absent by design: it needs rung 6, which does not exist, and
  /// the generator refuses that request structurally rather than partitioning
  /// for a tier it cannot certify. Asking for it here throws rather than
  /// quietly returning a Hard profile — the generator must never downgrade.
  factory CageSizeProfile.forDifficulty(
      Difficulty difficulty, GridConfig config) {
    final table = config.size <= 6 ? _sixBySix : _nineByNine;
    final profile = table[difficulty];
    if (profile == null) {
      throw ArgumentError.value(
        difficulty,
        'difficulty',
        'no cage-size profile for ${config.size}x${config.size}',
      );
    }
    return profile;
  }

  // ── 9x9 — digits 1..9 ────────────────────────────────────────────────────
  //
  // DERIVATION. A 2-cell cage spans sums 3..17 (1+2 .. 8+9), fifteen values,
  // of which exactly four lock a unique pair: 3 (1+2), 4 (1+3), 16 (7+9) and
  // 17 (8+9). So roughly a quarter of 2-cell cages hand rung 1 an outright
  // answer and most of the rest still narrow. A 5-cell cage covers 5 of 9
  // digits and stays genuinely ambiguous, which is what starves rung 1.
  //
  // Hence: Beginner leans on 2s and stops at 3; Hard reaches 4-5 and never
  // draws a singleton.
  static final Map<Difficulty, CageSizeProfile> _nineByNine = {
    // Sizes 1-3. Mean 2.2. Heavy on pairs — maximum rung-1 traction.
    Difficulty.beginner:
        CageSizeProfile(weights: [1, 6, 3], maxSingletons: 2),
    // Sizes 1-4, still pair-led but with real triples to chain through.
    Difficulty.easy: CageSizeProfile(weights: [1, 5, 4, 1], maxSingletons: 1),
    // Sizes 2-5, centred on 3. Singletons never drawn (weight 0) and never
    // tolerated if forced.
    Difficulty.medium:
        CageSizeProfile(weights: [0, 3, 5, 3, 1], maxSingletons: 0),
    // Sizes 2-5, centred on 4. Mean ~3.8: few locked cages, so the solve has
    // to reach the Rule of 45.
    Difficulty.hard: CageSizeProfile(weights: [0, 1, 4, 5, 3], maxSingletons: 0),
    // Sizes 2-5, mean ~3.9 — deliberately JUST above Hard, not dramatically
    // larger. Expert's difficulty comes from rung 6 (chains) reasoning, not
    // from cage geometry; skewing much bigger here would encode "Expert =
    // huge cages", which is the profile-DECIDES inversion this class exists
    // to avoid.
    //
    // ⚠️ PRESENT BUT NOT YET EXERCISED BY REAL GENERATION. 9x9 Expert stays
    // unsatisfiable until rung 6 is built, so this row is currently proven
    // only by the profile-shape tests and the rung-6-injection path — never
    // by a generated Expert puzzle. It is groundwork for that unlock, not
    // dead code: without it the generator's pre-check would pass the moment
    // rung 6 landed and then crash on a missing profile.
    Difficulty.expert:
        CageSizeProfile(weights: [0, 1, 3, 5, 4], maxSingletons: 0),
  };

  // ── 6x6 — digits 1..6 — RE-DERIVED, not scaled from the table above ──────
  //
  // DERIVATION, from config.digits = 1..6 rather than by analogy:
  //
  // * A 2-cell cage spans sums 3..11 (1+2 .. 5+6), nine values, of which four
  //   lock a unique pair: 3 (1+2), 4 (1+3), 10 (4+6), 11 (5+6). The COUNT of
  //   locking sums matches 9x9's four, but the denominator is 9 instead of
  //   15 — pairs lock proportionally MORE often here.
  // * The middle sums are correspondingly weaker. Sum 7 admits 1+6, 2+5 and
  //   3+4 — three pairs covering every digit 1..6, so the cage mask is the
  //   whole range and rung 1 learns NOTHING. The 9x9 analogue (sum 9) still
  //   excludes digit 9, since 9's partner would have to be 0. This exact
  //   asymmetry is the Commit L trap.
  // * THE CAP IS 4. A 5-cell cage on 6x6 covers 5 of 6 digits, so its digit
  //   set is the full range minus one and rung 1 pins it almost immediately.
  //   Large cages therefore do the OPPOSITE job here than on 9x9, where a
  //   5-cell cage (5 of 9 digits) is the ambiguous one. Sizes 5-6 are
  //   excluded outright rather than down-weighted.
  //
  // Net effect: every row skews one size smaller than its 9x9 counterpart,
  // and no row reaches 5.
  static final Map<Difficulty, CageSizeProfile> _sixBySix = {
    // Sizes 1-3, mean ~2.1.
    Difficulty.beginner:
        CageSizeProfile(weights: [1, 5, 2], maxSingletons: 2),
    Difficulty.easy: CageSizeProfile(weights: [1, 4, 3, 1], maxSingletons: 1),
    Difficulty.medium:
        CageSizeProfile(weights: [0, 3, 4, 2], maxSingletons: 0),
    // Sizes 2-4, centred on 3-4. The 6x6 ceiling, and the closest analogue
    // to 9x9 Hard that the smaller digit set permits.
    Difficulty.hard: CageSizeProfile(weights: [0, 1, 4, 4], maxSingletons: 0),
  };

  @override
  String toString() =>
      'CageSizeProfile(weights: $weights, maxSingletons: $maxSingletons)';
}
