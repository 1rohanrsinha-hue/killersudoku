import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/stats/stats_store.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_scope.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE STATS STORE — scoring the ST1-assigned bars of
// docs/stats_best_time_prediction.md (locked blind at d5d285f).
//
// ⭐ EVERY TEST NAMES THE BAR IT SCORES, so a bar with no test is visible by
// absence and a test scoring nothing is visible by having no name to carry.
// The bars NOT scored here are ST2's (E6, E7, E8, E10, E11 — they need the game
// screen), plus the halves this commit cannot reach: E5's by-absence grep is
// re-run at ST3 once the "New best time!" label has a consumer, and E14's
// rendering half is ST4's.
//
// ⛔ NO INJECTION SEAM, MATCHING `SavedGameStore`'s TESTS.
// `SharedPreferences.setMockInitialValues` gives a test full control of the
// stored bytes, so a `prefs` parameter would buy nothing and would exist only
// for the tests.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const size = 9;
  const tier = Difficulty.medium;

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('E1 - a first completion sets the record', () {
    test('stores the time, counts the completion, and returns true', () async {
      final isNewBest = await StatsStore(kTestScope).recordGameCompleted(
        size,
        tier,
        const Duration(seconds: 300),
      );

      expect(isNewBest, isTrue, reason: 'E1: the first completion is a best');
      final record = await StatsStore(kTestScope).read(size, tier);
      expect(record.bestTimeSecs, 300);
      expect(record.gamesCompleted, 1);
    });
  });

  group('E2 - a slower completion competes and loses', () {
    test('leaves the best, returns false, and STILL counts the completion',
        () async {
      await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 300));

      final isNewBest = await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 400));

      expect(isNewBest, isFalse);
      final record = await StatsStore(kTestScope).read(size, tier);
      expect(record.bestTimeSecs, 300, reason: 'E2: the best is untouched');
      // ⭐ THE HALF AN IMPLEMENTATION GETS WRONG: losing the best-time race must
      // not suppress the completion count.
      expect(record.gamesCompleted, 2,
          reason: 'E2: a slower completion is still a completion');
    });
  });

  group('E3 - a faster completion takes the record', () {
    test('replaces the best and returns true', () async {
      await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 300));

      final isNewBest = await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 299));

      expect(isNewBest, isTrue);
      expect((await StatsStore(kTestScope).read(size, tier)).bestTimeSecs, 299);
    });
  });

  group('E3b - an EQUAL time is not a new best', () {
    test('a tie returns false and stores nothing new', () async {
      await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 300));

      // ⛔ THE STRICT `<` IS WHAT THIS SCORES. Relaxed to `<=`, this returns
      // true and reports a new best on every repeat of a tied time.
      final isNewBest = await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 300));

      expect(isNewBest, isFalse, reason: 'E3b: a tie is not an improvement');
      final record = await StatsStore(kTestScope).read(size, tier);
      expect(record.bestTimeSecs, 300);
      expect(record.gamesCompleted, 2);
    });
  });

  group('E4 - a replay records the completion and never the record', () {
    test('suppresses the best EVEN WHEN FASTER, and returns false', () async {
      await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 300));

      // ⭐ FASTER THAN THE STORED BEST — THE WHOLE BAR. A suppression that only
      // held for slower replays would be indistinguishable from no suppression
      // at all, because a slower run would not have taken the record anyway.
      final isNewBest = await StatsStore(kTestScope).recordGameCompleted(
        size,
        tier,
        const Duration(seconds: 100),
        eligibleForBestTime: false,
      );

      expect(isNewBest, isFalse);
      final record = await StatsStore(kTestScope).read(size, tier);
      expect(record.bestTimeSecs, 300,
          reason: 'E4: a replay cannot take the record');
      expect(record.gamesCompleted, 2,
          reason: 'E4: but the completion still counts');
    });
  });

  group('E5 - isNewBest is computed where the value is written', () {
    test('the returned bool agrees with the stored value at every step',
        () async {
      // ⭐ SCORED AS AGREEMENT ACROSS A SEQUENCE, NOT AS A SINGLE OUTCOME. The
      // property is that the two can never disagree, so the check is run after
      // every write, including the ones that do not move the record.
      const runs = <(int, bool)>[
        (300, true), // first
        (400, false), // slower
        (299, true), // faster
        (299, false), // tie with the new best
      ];

      int? expectedBest;
      for (final (secs, expectNew) in runs) {
        final isNewBest = await StatsStore(kTestScope).recordGameCompleted(
            size, tier, Duration(seconds: secs));
        if (isNewBest) expectedBest = secs;

        expect(isNewBest, expectNew, reason: 'E5: verdict for ${secs}s');
        expect((await StatsStore(kTestScope).read(size, tier)).bestTimeSecs, expectedBest,
            reason: 'E5: the stored best agrees with the returned verdict '
                'after ${secs}s');
      }
    });
  });

  group('E9 - an abandoned game counts against success', () {
    test('started without completed puts successPercent below 100', () async {
      await StatsStore(kTestScope).recordGameStarted(size, tier);
      await StatsStore(kTestScope).recordGameStarted(size, tier);
      await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 300));

      final record = await StatsStore(kTestScope).read(size, tier);
      expect(record.gamesStarted, 2);
      expect(record.gamesCompleted, 1);
      expect(record.successPercent, 50);
    });
  });

  group('E12 - corrupt and absent both read as zero, and neither throws', () {
    test('an ABSENT key reads as the zero record', () async {
      final record = await StatsStore(kTestScope).read(size, tier);

      expect(record.gamesStarted, 0);
      expect(record.gamesCompleted, 0);
      expect(record.bestTimeSecs, isNull);
    });

    test('a CORRUPT value reads as the zero record', () async {
      SharedPreferences.setMockInitialValues(
          <String, Object>{'killer_stats_${kTestScope}_9_medium': '}{not json'});

      final record = await StatsStore(kTestScope).read(size, tier);
      expect(record.gamesStarted, 0);
      expect(record.gamesCompleted, 0);
    });

    test('a completion written OVER a corrupt record succeeds from zero',
        () async {
      // ⭐ THE HALF WORTH TESTING. Reading corrupt as zero is easy; the failure
      // shape is a read-modify-write that propagates the decode failure instead
      // of starting from the zero record.
      SharedPreferences.setMockInitialValues(
          <String, Object>{'killer_stats_${kTestScope}_9_medium': '[1,2,3]'});

      final isNewBest = await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(seconds: 300));

      expect(isNewBest, isTrue);
      final record = await StatsStore(kTestScope).read(size, tier);
      expect(record.gamesCompleted, 1, reason: 'counted from zero, not thrown');
      expect(record.bestTimeSecs, 300);
    });

    test('a corrupt record is NOT removed, unlike a corrupt saved game',
        () async {
      // ⛔ THE DELIBERATE DIVERGENCE FROM `SavedGameStore.load`, which clears.
      // A stats counter is overwritten by the next write; a corrupt saved game
      // re-fails every launch, which is why only that one is cleared.
      SharedPreferences.setMockInitialValues(
          <String, Object>{'killer_stats_${kTestScope}_9_medium': '}{not json'});

      await StatsStore(kTestScope).read(size, tier);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('killer_stats_${kTestScope}_9_medium'),
          '}{not json',
          reason: 'the read left the bytes alone');
    });
  });

  group('E13 - best times are stored in TRUNCATED seconds', () {
    test('59,900 ms stores 59, not 60', () async {
      await StatsStore(kTestScope).recordGameCompleted(
          size, tier, const Duration(milliseconds: 59900));

      expect((await StatsStore(kTestScope).read(size, tier)).bestTimeSecs, 59);
    });
  });

  group('E14 - successPercent is null, never zero, at no activity', () {
    test('nothing started yields null rather than 0', () async {
      expect((await StatsStore(kTestScope).read(size, tier)).successPercent, isNull,
          reason: 'E14: "never played" is not "played and never finished"');
    });

    test('started but never completed yields 0, which is a DIFFERENT fact',
        () async {
      await StatsStore(kTestScope).recordGameStarted(size, tier);

      expect((await StatsStore(kTestScope).read(size, tier)).successPercent, 0);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // NOT AN E-BAR — the key format and the record separation.
  //
  // ⚠️ STATED AS NOT-A-BAR ON PURPOSE. P1 says nothing about the key, but a
  // silent change to its shape would orphan every stored record while every bar
  // above still passed, because they all read back through the same `_key`.
  // ══════════════════════════════════════════════════════════════════════════
  group('the key format and record separation', () {
    test('the key is killer_stats_{uid}_{gridSize}_{difficultyName}', () async {
      await StatsStore(kTestScope).recordGameStarted(size, tier);

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('killer_stats_${kTestScope}_9_medium');
      expect(raw, isNotNull, reason: 'the documented key, pinned literally');
      expect(jsonDecode(raw!), {'s': 1, 'c': 0},
          reason: 'compact keys, and b omitted while null');

      // ⛔ AND THE PRE-A5 KEY IS NOT WRITTEN. Without this the test above would
      // still pass if the uid segment were dropped tomorrow and the store went
      // back to writing device-global — `isNotNull` on a key that happens to
      // exist proves the shape only from one side. This is also what makes the
      // orphaning decision visible: the old key is neither written nor migrated
      // to, it is simply never touched again.
      expect(
        prefs.getString('killer_stats_9_medium'),
        isNull,
        reason: 'the device-global key is dead as of A5, not dual-written',
      );
    });

    test('geometry and tier each separate a record', () async {
      await StatsStore(kTestScope).recordGameStarted(9, Difficulty.medium);
      await StatsStore(kTestScope).recordGameStarted(6, Difficulty.medium);
      await StatsStore(kTestScope).recordGameStarted(9, Difficulty.hard);

      expect((await StatsStore(kTestScope).read(9, Difficulty.medium)).gamesStarted, 1);
      expect((await StatsStore(kTestScope).read(6, Difficulty.medium)).gamesStarted, 1);
      expect((await StatsStore(kTestScope).read(9, Difficulty.hard)).gamesStarted, 1);
      expect((await StatsStore(kTestScope).read(6, Difficulty.hard)).gamesStarted, 0);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // A6 - clearAll. Pure storage, so it is testable in full even though its only
  // caller (account deletion) is not.
  // ══════════════════════════════════════════════════════════════════════════
  group('clearAll', () {
    test('wipes every tier on BOTH geometries for this account', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await StatsStore(kTestScope).recordGameStarted(9, Difficulty.medium);
      await StatsStore(kTestScope).recordGameStarted(6, Difficulty.hard);
      await StatsStore(kTestScope).recordGameCompleted(
          9, Difficulty.easy, const Duration(seconds: 120));

      await StatsStore(kTestScope).clearAll();

      // ⛔ BOTH GEOMETRIES ASSERTED. A loop that iterated one size would pass a
      // 9x9-only check while stranding every 6x6 record on a deleted account.
      expect((await StatsStore(kTestScope).read(9, Difficulty.medium)).gamesStarted, 0);
      expect((await StatsStore(kTestScope).read(6, Difficulty.hard)).gamesStarted, 0);
      final easy = await StatsStore(kTestScope).read(9, Difficulty.easy);
      expect(easy.gamesCompleted, 0);
      expect(easy.bestTimeSecs, isNull);
    });

    test('⭐ leaves ANOTHER account untouched', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await StatsStore(kTestScope).recordGameStarted(9, Difficulty.medium);
      await StatsStore(kOtherTestScope).recordGameStarted(9, Difficulty.medium);

      await StatsStore(kTestScope).clearAll();

      // The whole reason the key carries a uid: deleting one account must not
      // touch a second account's data on the same device.
      expect((await StatsStore(kTestScope).read(9, Difficulty.medium)).gamesStarted, 0);
      expect(
        (await StatsStore(kOtherTestScope).read(9, Difficulty.medium)).gamesStarted,
        1,
        reason: 'a second account on the device keeps its statistics',
      );
    });

    test('is a no-op on keys that were never written', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      // Iterating Difficulty.values means beginner and expert are removed too,
      // and the shipped pool never writes either. Removing an absent key must
      // be harmless rather than throwing.
      await StatsStore(kTestScope).clearAll();
      expect((await StatsStore(kTestScope).read(9, Difficulty.expert)).gamesStarted, 0);
    });
  });
}
