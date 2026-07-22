import 'grid_config.dart';

/// The five difficulty tiers. Ordered easiest → hardest, so `.index` is a
/// meaningful ordinal for the cap clamp below.
enum Difficulty { beginner, easy, medium, hard, expert }

/// Maps the hardest rung a puzzle REQUIRED to a difficulty tier
/// (SOLVER_DESIGN.md §5).
///
/// This is DATA, not logic in the grader: the grader reports a rung, and this
/// table turns rung → tier. Recalibration is editing [_byRung], not touching
/// the grading loop. Difficulty is technique-based — the hardest technique the
/// solution needs — NEVER clue count (invariant #3), and there is no clue count
/// anywhere in this type.
///
/// ⚠️ The boundary numbers are an UNCALIBRATED first cut from SOLVER_DESIGN.md
/// §2. Calibration needs step 7's generated pool — expect these to move,
/// especially rung 4 (§2 calls it "medium/hard"; medium is the conservative
/// first guess). What these encode structurally — the mapping is monotonic and
/// the 6×6 cap holds — is stable; the exact tiers are tunable.
class TierTable {
  const TierTable();

  static const Map<int, Difficulty> _byRung = {
    0: Difficulty.beginner, // solved with no technique (propagation only)
    1: Difficulty.beginner, // cage combination math
    2: Difficulty.easy, // singles
    3: Difficulty.medium, // Rule of 45, single region
    4: Difficulty.medium, // pairs / pointing — the fuzziest boundary (§2)
    5: Difficulty.hard, // multi-region innies/outies
    6: Difficulty.expert, // chains + advanced — DEFERRED; slot ready
  };

  /// The tier for a puzzle whose hardest fired rung was [hardestRung], clamped
  /// to what [config] allows.
  Difficulty tierFor(int hardestRung, GridConfig config) {
    final base = _byRung[hardestRung] ?? Difficulty.hard;
    final cap = _capFor(config);
    return base.index <= cap.index ? base : cap;
  }

  /// Every rung that grades to [difficulty] under [config] — the inverse of
  /// [tierFor].
  ///
  /// Computed by INVERTING [tierFor] rather than by reading the underlying
  /// map: the 6×6 cap lives inside [tierFor], so a second reader of the raw
  /// map would have to re-implement the clamp and could drift from the forward
  /// mapping. Going through [tierFor] means there is exactly one code path and
  /// the two directions cannot disagree.
  ///
  /// The generator's unsatisfiable-tier pre-check intersects this with
  /// `Grader.implementedRungs`: an empty result means no rung the grader can
  /// report would produce the requested tier, so the request must fail fast
  /// rather than loop. That is how 9×9 Expert (needs rung 6, unbuilt) and 6×6
  /// Expert (nothing survives the Hard clamp) both surface, by one mechanism.
  ///
  /// ⚠️ DOMAIN — this is the exact inverse of [tierFor] **over [_byRung]'s key
  /// set**, not over all ints. [tierFor] is TOTAL thanks to its
  /// `?? Difficulty.hard` fallback, so `tierFor(7, ...)` answers `hard`; but
  /// this method can only enumerate keys, so `rungsFor(hard, ...)` will not
  /// contain 7. Harmless where it is used — the grader only ever reports rungs
  /// drawn from its own ladder, all of which are keys — but real, and worth
  /// knowing before relying on a perfect round trip outside 0..6.
  Set<int> rungsFor(Difficulty difficulty, GridConfig config) => {
        for (final rung in _byRung.keys)
          if (tierFor(rung, config) == difficulty) rung,
      };

  /// The hardest tier a grid size can reach. 6×6 implements Beginner→Hard only,
  /// so rungs 5–6 clamp to Hard there; 9×9 is uncapped. This is the 6×6 Expert
  /// cap as a table entry rather than a special case in the grader.
  Difficulty _capFor(GridConfig config) =>
      config.size == 6 ? Difficulty.hard : Difficulty.expert;
}
