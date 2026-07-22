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

  // ═════════════════════════════════════════════════════════════════════════
  // rungsFor — the INVERSE query, added for the generator's unsatisfiable-tier
  // pre-check (Commit R2).
  //
  // It is derived by INVERTING tierFor — keep a rung when
  // tierFor(rung, config) == difficulty — never by reading the underlying map
  // directly. That matters because the 6×6 cap lives inside tierFor: a second
  // reader of the raw map would have to re-implement the clamp and could drift
  // from the forward mapping. The round-trip tests below pin that.
  //
  // ⚠️ DOMAIN — the 0..6 loop bound below is LOAD-BEARING, not arbitrary.
  // rungsFor is the exact inverse of tierFor **over _byRung's key set (0..6)**,
  // NOT over all ints. tierFor is TOTAL because of its `?? Difficulty.hard`
  // fallback — tierFor(7, 9x9) == hard — but rungsFor can only enumerate keys,
  // so rungsFor(hard, 9x9) omits 7. Widening these loops to 0..7 would fail on
  // a TEST bug, not a code bug. Do not "helpfully" widen them.
  // ═════════════════════════════════════════════════════════════════════════
  group('rungsFor is the exact inverse of tierFor (over rungs 0..6)', () {
    for (final (label, cfg) in [('9x9', _nine), ('6x6', _six)]) {
      test('$label: every rung is returned for its own tier', () {
        for (int rung = 0; rung <= 6; rung++) {
          final tier = _table.tierFor(rung, cfg);
          expect(_table.rungsFor(tier, cfg), contains(rung),
              reason: 'rung $rung grades $tier but is missing from that set');
        }
      });

      test('$label: every returned rung really maps back to that tier', () {
        for (final tier in Difficulty.values) {
          for (final rung in _table.rungsFor(tier, cfg)) {
            expect(_table.tierFor(rung, cfg), tier,
                reason: 'rung $rung was listed under $tier');
          }
        }
      });

      test('$label: the tiers partition the rungs — disjoint, no overlap', () {
        final seen = <int>{};
        for (final tier in Difficulty.values) {
          for (final rung in _table.rungsFor(tier, cfg)) {
            expect(seen.add(rung), isTrue,
                reason: 'rung $rung appears under two tiers');
          }
        }
      });
    }

    test('the domain asymmetry is real and deliberate', () {
      // Pins the edge described above so it is a KNOWN property rather than a
      // latent surprise: tierFor answers for an out-of-table rung, rungsFor
      // does not enumerate one. Harmless for the pre-check, because the grader
      // only ever reports rungs drawn from its own ladder.
      expect(_table.tierFor(7, _nine), Difficulty.hard,
          reason: 'tierFor is total via its ?? fallback');
      expect(_table.rungsFor(Difficulty.hard, _nine), isNot(contains(7)),
          reason: 'rungsFor enumerates _byRung keys only');
    });
  });

  group('rungsFor — worked cases', () {
    test('9x9 tiers', () {
      expect(_table.rungsFor(Difficulty.beginner, _nine), {0, 1});
      expect(_table.rungsFor(Difficulty.easy, _nine), {2});
      expect(_table.rungsFor(Difficulty.medium, _nine), {3, 4});
      expect(_table.rungsFor(Difficulty.hard, _nine), {5});
      expect(_table.rungsFor(Difficulty.expert, _nine), {6},
          reason: 'Expert needs rung 6 and nothing else');
    });

    test('6x6 Hard is {5,6} and Expert is {} — ONE clamp, two angles', () {
      // Not two independent facts. Rung 6's base tier is Expert (index 4),
      // which exceeds the 6×6 cap of Hard (index 3), so tierFor clamps rung 6
      // DOWN to Hard. That single clamp simultaneously puts 6 into Hard's set
      // and empties Expert's — machine-confirmed against the real _byRung
      // before these numbers were written, not transferred from the 9×9 row.
      expect(_table.rungsFor(Difficulty.hard, _six), {5, 6});
      expect(_table.rungsFor(Difficulty.hard, _nine), {5});
      expect(_table.rungsFor(Difficulty.expert, _six), isEmpty);
    });

    test('6x6 tiers below the cap match 9x9', () {
      for (final tier in [
        Difficulty.beginner,
        Difficulty.easy,
        Difficulty.medium
      ]) {
        expect(_table.rungsFor(tier, _six), _table.rungsFor(tier, _nine),
            reason: '$tier');
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // The pre-check R2 will run: rungsFor(difficulty, config) intersected with
  // Grader.implementedRungs. Empty means the tier cannot be produced by the
  // ladder that exists, and the generator must throw rather than loop.
  //
  // Pinned here as well as in R2 so the two halves of the derivation are
  // proven to line up BEFORE the loop consumes them.
  // ═════════════════════════════════════════════════════════════════════════
  group('unsatisfiable-tier pre-check inputs', () {
    final implemented = Grader().implementedRungs;

    test('both Expert cases intersect to EMPTY — the throw condition', () {
      expect(
          _table.rungsFor(Difficulty.expert, _nine).intersection(implemented),
          isEmpty,
          reason: '9x9 Expert needs rung 6, which the ladder lacks');
      expect(_table.rungsFor(Difficulty.expert, _six).intersection(implemented),
          isEmpty,
          reason: '6x6 Expert has no rungs at all after the clamp');
    });

    test('every other tier is satisfiable on both sizes', () {
      for (final cfg in [_nine, _six]) {
        for (final tier in [
          Difficulty.beginner,
          Difficulty.easy,
          Difficulty.medium,
          Difficulty.hard
        ]) {
          expect(_table.rungsFor(tier, cfg).intersection(implemented),
              isNotEmpty,
              reason: '$tier on ${cfg.size}x${cfg.size} must be generatable');
        }
      }
    });

    test('9x9 Expert becomes satisfiable the moment rung 6 exists', () {
      // No special case has to be edited when rung 6 lands: the intersection
      // simply stops being empty. Simulated with a ladder carrying a rung-6
      // entry, using an existing technique as a stand-in for the unbuilt one.
      final withRung6 = Grader(ladder: [
        ...Grader.defaultLadder,
        (6, const NakedSingle()),
      ]);
      expect(
          _table
              .rungsFor(Difficulty.expert, _nine)
              .intersection(withRung6.implementedRungs),
          {6});
      expect(
          _table
              .rungsFor(Difficulty.expert, _six)
              .intersection(withRung6.implementedRungs),
          isEmpty,
          reason: '6x6 stays capped at Hard even with rung 6 built');
    });
  });
}
