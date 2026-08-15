import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE STATS STORE — ST1 of the stats rung, designed in
// docs/STATS_SCREEN_DESIGN.md §2.
//
// ⛔ NOTHING READS THIS YET, AND THAT IS THE COMMIT BOUNDARY RATHER THAN AN
// OVERSIGHT. The writes are wired at ST2 (`_onDigit`'s first-digit gate and
// `_checkWin`), the reader is the statistics screen at ST4. Shipping the store
// alone keeps the arithmetic reviewable in a diff with no screen wiring in it.
//
// ⛔ `Store`, NOT SPLENDID'S `StatsRepository`. Killer's vocabulary is uniformly
// `Store` — `SavedGameStore`, `GameSettingsStore`, `PrefsSeenStateStore` — and
// every one of those already renamed off Splendid's. The faithful port governs
// BEHAVIOUR, not identifiers.
//
// ⭐ A uid-CARRYING INSTANCE AS OF A5, WHICH IS SPLENDID'S SHAPE
// (`const StatsRepository(uid)`). This read "⛔ STATIC, MATCHING
// `SavedGameStore` ... Killer has no auth, so there is nothing to construct
// WITH ... ⏸ At auth it becomes a uid-carrying instance, as Splendid's is."
// Auth landed at A1 to A4, and this is that conversion.
//
// ⛔ THE uid ARRIVES AS A CONSTRUCTOR ARGUMENT AND THIS CLASS NEVER IMPORTS
// firebase_auth. That is what keeps it auth-agnostic and testable: construct it
// with any string. Call sites resolve the real one through `currentUserScope()`
// (auth/user_scope.dart), which is the ONLY place that knows about both
// FirebaseAuth and the guest sentinel.
//
// ⛔ NO `readAll`, NO `clearAll` — each absent for its own reason:
//
//   readAll   the rows are DERIVED from `PoolLoader.availableBuckets()`, so the
//             enumeration lives in the caller. Splendid's `getStatsForAll`
//             hardcodes five tiers for 9x9 and four for 6x6 INSIDE the
//             repository, and that signature deliberately does not survive
//             (`AVAILABLE_BUCKETS_DESIGN.md` §8's no-drift rule). A Map-taking
//             convenience here would put that enumeration straight back.
//   (clearAll landed at A6 — see [StatsStore.clearAll].)
// ═══════════════════════════════════════════════════════════════════════════

/// One tier's record on one geometry: how many games were started, how many
/// were completed, and the best time among them.
class StatsRecord {
  const StatsRecord({
    required this.gamesStarted,
    required this.gamesCompleted,
    this.bestTimeSecs,
  });

  /// The zero record — what an absent or unreadable key reads as.
  static const StatsRecord empty =
      StatsRecord(gamesStarted: 0, gamesCompleted: 0);

  final int gamesStarted;
  final int gamesCompleted;

  /// The best completion time in whole seconds, or null when nothing has been
  /// completed yet.
  ///
  /// ⚠️ TRUNCATED SECONDS, NEVER ROUNDED — `elapsed.inSeconds`, so a 59,900 ms
  /// solve stores 59. Ported as-is. **Rounding would be defensible in isolation
  /// and would make every future stored time incomparable with every
  /// already-stored one, with nothing to signal the change.**
  final int? bestTimeSecs;

  /// ⛔ NULL, NOT ZERO, WHEN NOTHING HAS BEEN STARTED, and the two mean
  /// different things: "never played" against "played and never finished".
  /// Collapsing them would show a discouraging 0% on a tier the player has not
  /// touched.
  double? get successPercent =>
      gamesStarted > 0 ? (gamesCompleted / gamesStarted) * 100 : null;

  /// ⚠️ [clearBestTime] EXISTS BECAUSE `bestTimeSecs` IS NULLABLE. Without it a
  /// null argument is indistinguishable from "leave it alone", so the field
  /// could be set but never cleared. Nothing clears it today; the parameter is
  /// Splendid's and comes over rather than being invented here.
  ///
  /// Precedence: [clearBestTime] wins, else the new value, else keep existing.
  StatsRecord copyWith({
    int? gamesStarted,
    int? gamesCompleted,
    int? bestTimeSecs,
    bool clearBestTime = false,
  }) =>
      StatsRecord(
        gamesStarted: gamesStarted ?? this.gamesStarted,
        gamesCompleted: gamesCompleted ?? this.gamesCompleted,
        bestTimeSecs:
            clearBestTime ? null : (bestTimeSecs ?? this.bestTimeSecs),
      );

  /// Compact keys: `s` started, `c` completed, `b` best time.
  ///
  /// ⚠️ `b` IS OMITTED WHEN NULL rather than written as `null`, so an
  /// un-completed tier costs three bytes less and the absent case is the same
  /// shape a pre-existing record has.
  Map<String, dynamic> toJson() => {
        's': gamesStarted,
        'c': gamesCompleted,
        if (bestTimeSecs != null) 'b': bestTimeSecs,
      };

  /// ⚠️ TOLERANT PER FIELD, LIKE `GameSettings.fromJson` AND UNLIKE
  /// `SavedGame.fromJson`. A missing or mistyped counter costs that counter, not
  /// the record — there is nothing here whose absence makes the rest
  /// meaningless, which is exactly what a saved game's nested puzzle IS.
  factory StatsRecord.fromJson(Map<String, dynamic> json) => StatsRecord(
        gamesStarted: (json['s'] as num?)?.toInt() ?? 0,
        gamesCompleted: (json['c'] as num?)?.toInt() ?? 0,
        bestTimeSecs: (json['b'] as num?)?.toInt(),
      );
}

/// Local, on-device statistics, one record per (grid size, tier), scoped to one
/// account.
class StatsStore {
  /// [uid] is the account's Firebase uid, or `kGuestScope` when there is no
  /// signed-in user. Callers resolve it through `currentUserScope()`; this class
  /// takes it as data and never asks who is signed in.
  const StatsStore(this.uid);

  final String uid;

  /// The single site that builds a key. Every read and every write routes
  /// through it.
  ///
  /// ⭐ uid-SCOPED AS OF A5, MATCHING SPLENDID'S
  /// `sudoku_stats_{uid}_{size}_{tier}`. Stats are account-owned: two accounts
  /// on one device each keep their own, and signing into either shows that
  /// account's numbers. **Still 100% on-device — this is key construction, not
  /// sync** (decision 6 removed cloud sync permanently).
  ///
  /// ⭐ THE ONE-FUNCTION SHAPE PAID OFF EXACTLY AS PREDICTED. It was written
  /// device-global with the note that it "is what makes the later `clearAll` and
  /// the later uid migration one-site edits instead of a sweep through every
  /// call site" — and the uid landed here as a one-site edit.
  ///
  /// ⛔ PRE-A5 KEYS (`killer_stats_{size}_{tier}`) ARE NOT MIGRATED AND NOT
  /// DELETED. They are orphaned in place, unread. Killer's pre-launch data is
  /// device-testing-only, so there is nothing worth carrying and nothing worth
  /// the risk of a migration path that runs once and can never be tested again.
  /// *(Splendid records the identical decision at both of its own stores.)*
  String _key(int gridSize, Difficulty difficulty) =>
      'killer_stats_${uid}_${gridSize}_${difficulty.name}';

  /// This tier's record, or the zero record when there is none.
  ///
  /// ⛔ CORRUPT READS AS ZERO AND REMOVES NOTHING — DELIBERATELY UNLIKE
  /// `SavedGameStore.load`, WHICH CLEARS. The two failures differ in kind: a
  /// corrupt saved game is unusable and re-fails on every launch forever, so
  /// clearing it is the only way out; a corrupt stats record is a COUNTER, and
  /// the next completion overwrites the key anyway. Reading it as zero costs
  /// some history; removing it costs the same history plus a write.
  Future<StatsRecord> read(int gridSize, Difficulty difficulty) async {
    final prefs = await SharedPreferences.getInstance();
    return _read(prefs, gridSize, difficulty);
  }

  /// The shared read, taking an already-resolved [prefs] so a read-modify-write
  /// does not resolve the platform channel twice.
  StatsRecord _read(
    SharedPreferences prefs,
    int gridSize,
    Difficulty difficulty,
  ) {
    final raw = prefs.getString(_key(gridSize, difficulty));
    if (raw == null) return StatsRecord.empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return StatsRecord.fromJson(decoded);
      }
    } catch (error) {
      debugPrint('StatsStore: unreadable record ($error)');
    }
    return StatsRecord.empty;
  }

  Future<void> _save(
    SharedPreferences prefs,
    int gridSize,
    Difficulty difficulty,
    StatsRecord record,
  ) =>
      prefs.setString(_key(gridSize, difficulty), jsonEncode(record.toJson()));

  /// Counts one started game.
  ///
  /// ⚠️ ITS CALLER IS THE FIRST-DIGIT GATE, NOT A BUTTON PRESS — a game counts
  /// as started on the first digit the player enters, which is `CLAUDE.md`'s
  /// stats model and Splendid's own call site. That gate is wired at ST2.
  Future<void> recordGameStarted(
    int gridSize,
    Difficulty difficulty,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final record = _read(prefs, gridSize, difficulty);
    await _save(
      prefs,
      gridSize,
      difficulty,
      record.copyWith(gamesStarted: record.gamesStarted + 1),
    );
  }

  /// Counts one completed game, and returns whether THIS completion set a new
  /// best time.
  ///
  /// ⭐ THE RETURN IS DECIDED BY THE SAME EXPRESSION THAT DECIDES THE STORED
  /// VALUE, AND THAT IS THE WHOLE SHAPE OF THIS METHOD. A caller's
  /// "New best time!" label therefore CANNOT disagree with what was actually
  /// stored — not because the two are kept in sync, but because there is only
  /// one decision. ⛔ **Do not split this into a comparison followed by a
  /// separate write**, and do not let any caller re-derive the answer by reading
  /// the record back: a second best-time comparison anywhere in `app/lib` is the
  /// defect this shape exists to make impossible.
  ///
  /// ⛔ THE COMPARISON IS STRICT `<`, SO A TIED TIME IS NOT A NEW BEST. Relaxing
  /// it to `<=` would report a new best on every repeat of a tied time and store
  /// a value identical to the one already there.
  ///
  /// ⚠️ EVERY COMPLETION COMPETES, HINTED OR NOT. There is deliberately ONE best
  /// time: no hint-free record, no asterisk, and no hint count reaches this
  /// method. *(`CLAUDE.md`'s stats model AGREES: its "only explicit HINTS
  /// disqualify a record" clause predated Amit's request, which Splendid's own
  /// code already reflected, and the stats rung's docs commit corrected it.)*
  ///
  /// ⛔ [eligibleForBestTime] IS THE ONE EXCEPTION, AND IT IS NOT ABOUT HINTS: a
  /// REPLAY is a second run at a board the player has already seen, so it
  /// records the completion but must never set the record. `gamesCompleted`
  /// increments either way; only the best time is suppressed, and the return is
  /// then false — one condition, not two to keep in sync.
  Future<bool> recordGameCompleted(
    int gridSize,
    Difficulty difficulty,
    Duration elapsed, {
    bool eligibleForBestTime = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final record = _read(prefs, gridSize, difficulty);
    final secs = elapsed.inSeconds;
    final previousBest = record.bestTimeSecs;

    // ⭐ ONE DECISION, READ TWICE — the stored value below and the returned bool
    // are the same fact. See the doc comment.
    final isNewBest = eligibleForBestTime &&
        (previousBest == null || secs < previousBest);

    await _save(
      prefs,
      gridSize,
      difficulty,
      record.copyWith(
        gamesCompleted: record.gamesCompleted + 1,
        bestTimeSecs: isNewBest ? secs : previousBest,
      ),
    );
    return isNewBest;
  }

  /// Wipes every statistics record for THIS instance's [uid] — all tiers, both
  /// geometries, one account. Other accounts on the same device are untouched,
  /// which is the entire reason the key carries a uid.
  ///
  /// ⛔ ITS ONLY CALLER IS ACCOUNT DELETION, AND LOG OUT MUST NEVER CALL IT.
  /// A deleted account has no owner to return to, so its statistics go with it;
  /// a logged-out player is the same person signing back in, and wiping their
  /// history would be data loss dressed up as hygiene. *(Splendid draws the line
  /// in exactly the same place.)*
  ///
  /// ⭐ IT ITERATES `Difficulty.values`, DELIBERATELY NOT `availableBuckets()`,
  /// AND THIS IS THE ONE PLACE THAT ENUMERATION SHOULD BE HARDCODED. Removing a
  /// key that was never written is a harmless no-op, so over-iterating costs
  /// nothing; under-iterating would strand a record forever. The no-drift rule
  /// in `AVAILABLE_BUCKETS_DESIGN.md` §8 governs what is DISPLAYED, where a
  /// wrong list is visible; here a derived list could silently shrink and leave
  /// data behind on an account that no longer exists.
  ///
  /// ⚠️ SO IT DELETES `beginner` AND `expert` KEYS TOO, WHICH THE SHIPPED POOL
  /// NEVER WRITES. That is the point, not a bug.
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final size in const [6, 9]) {
      for (final difficulty in Difficulty.values) {
        await prefs.remove(_key(size, difficulty));
      }
    }
  }
}
