import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// TierTable maps the hardest rung a puzzle REQUIRED to a difficulty tier
// (SOLVER_DESIGN.md §5). It is DATA — a map plus a per-grid-size cap — so
// recalibration is editing the map, not the grader. Difficulty is technique-
// based, never clue count (invariant #3): there is no clue count anywhere near
// this type.
//
// The boundary NUMBERS are an uncalibrated first cut (§2). They will be tuned
// against step 7's generated pool. These tests pin the STRUCTURE — the mapping
// is monotonic, the 6×6 Expert cap holds, the rung-6 slot is ready — not the
// specific boundaries, which are expected to move.
// ═══════════════════════════════════════════════════════════════════════════

const _table = TierTable();

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

void main() {
  group('9x9 — all five tiers reachable', () {
    test('rung 1 → beginner', () {
      expect(_table.tierFor(1, _nine), Difficulty.beginner);
    });
    test('rung 2 → easy', () {
      expect(_table.tierFor(2, _nine), Difficulty.easy);
    });
    test('rung 3 → medium', () {
      expect(_table.tierFor(3, _nine), Difficulty.medium);
    });
    test('rung 5 → hard', () {
      expect(_table.tierFor(5, _nine), Difficulty.hard);
    });
    test('rung 6 → expert (the slot is ready for the deferred rung)', () {
      expect(_table.tierFor(6, _nine), Difficulty.expert);
    });
  });

  group('the mapping is monotonic (harder rung is never an easier tier)', () {
    test('9x9: tier index never decreases as the rung rises', () {
      var previous = -1;
      for (int rung = 0; rung <= 6; rung++) {
        final tier = _table.tierFor(rung, _nine).index;
        expect(tier, greaterThanOrEqualTo(previous), reason: 'rung $rung');
        previous = tier;
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE 6×6 EXPERT CAP — a table entry, not special-case logic in the grader.
  // 6×6 never grades Expert; rungs 5-6 clamp to Hard.
  // ═════════════════════════════════════════════════════════════════════════
  group('6x6 Expert cap', () {
    test('rungs 1-4 match 9x9 (the cap does not bite below Hard)', () {
      for (int rung = 1; rung <= 4; rung++) {
        expect(_table.tierFor(rung, _six), _table.tierFor(rung, _nine),
            reason: 'rung $rung');
      }
    });

    test('rung 5 → hard on 6x6 (same as 9x9 here)', () {
      expect(_table.tierFor(5, _six), Difficulty.hard);
    });

    test('rung 6 clamps to hard on 6x6 (never expert)', () {
      expect(_table.tierFor(6, _six), Difficulty.hard,
          reason: '6x6 implements Beginner→Hard only');
      expect(_table.tierFor(6, _nine), Difficulty.expert,
          reason: '9x9 is uncapped');
    });

    test('6x6 never returns Expert for any rung', () {
      for (int rung = 0; rung <= 6; rung++) {
        expect(_table.tierFor(rung, _six), isNot(Difficulty.expert),
            reason: 'rung $rung');
      }
    });
  });

  group('degenerate rung 0 (solved with no technique) → beginner', () {
    test('9x9', () => expect(_table.tierFor(0, _nine), Difficulty.beginner));
    test('6x6', () => expect(_table.tierFor(0, _six), Difficulty.beginner));
  });
}
