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

  /// The hardest tier a grid size can reach. 6×6 implements Beginner→Hard only,
  /// so rungs 5–6 clamp to Hard there; 9×9 is uncapped. This is the 6×6 Expert
  /// cap as a table entry rather than a special case in the grader.
  Difficulty _capFor(GridConfig config) =>
      config.size == 6 ? Difficulty.hard : Difficulty.expert;
}
