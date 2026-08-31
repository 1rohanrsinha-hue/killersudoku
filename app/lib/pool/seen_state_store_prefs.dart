import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:killer_engine/engine.dart' show SeenStateStore;
import 'package:shared_preferences/shared_preferences.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE DURABLE SEEN-STATE STORE — Phase 3 step 3 (docs/phase3_promote.md
// Decision 3).
//
// ⛔ THE SHAPE IS FORCED, NOT CHOSEN. `SeenStateStore` is SYNCHRONOUS
// (`DateTime? lastServedAt(String)` / `void stamp(String, DateTime)`) and every
// durable backend in the house is ASYNC. `lastServedAt` cannot await, so the
// only implementable shape is:
//
//     load everything into memory once  ->  answer reads from the map
//                                       ->  write behind on stamp
//
// The async construction therefore lives on `load()`, OUTSIDE the interface,
// called by whoever builds the store before the loader uses it.
//
// ⚠️ AND THE READ VOLUME IS WHY IT MUST BE A MAP READ, NOT MERELY WHY IT MAY
// BE. `PoolLoader._select` calls `lastServedAt` ONCE PER ID IN THE TIER on
// every serve — up to 5,450 for 9x9-easy, and the exhausted (LRS) branch scans
// the list a second time. An implementation touching I/O per call is not slow,
// it is unusable.
//
// ⛔ NO SECOND MUTATOR. `stamp` is the only way to change anything here, which
// is the engine interface's design: solved, abandoned and skipped must all
// stamp identically, because the event recorded is that the player SAW the
// puzzle. There is deliberately no delete, clear or prune — see the bounded
// note on [storageKey].
// ═══════════════════════════════════════════════════════════════════════════

/// A [SeenStateStore] backed by `shared_preferences`, resident in memory.
class PrefsSeenStateStore implements SeenStateStore {
  PrefsSeenStateStore._(this._prefs, this._lastServed);

  /// Builds the store, reading the persisted blob into memory.
  ///
  /// ⚠️ THE ASYNC SEAM IS THIS FACTORY, AND NOTHING IS INJECTED. Splendid's
  /// repositories all call `SharedPreferences.getInstance()` internally and
  /// inject nothing (14 call sites, zero injection), and its tests drive them
  /// with `SharedPreferences.setMockInitialValues` — which gives a test full
  /// control of the stored bytes without an injection seam. Matching that:
  /// there is no `prefs` parameter, because there is nothing it would buy.
  static Future<PrefsSeenStateStore> load() async {
    final prefs = await SharedPreferences.getInstance();
    return PrefsSeenStateStore._(prefs, _decode(prefs.getString(storageKey)));
  }

  final SharedPreferences _prefs;

  /// The resident cache. Every read answers from here; nothing else is
  /// consulted on the read path.
  final Map<String, DateTime> _lastServed;

  Timer? _pending;

  /// Where the blob lives.
  ///
  /// ⛔ DEVICE-GLOBAL BY DECISION, AND IT STAYS THAT WAY. This read
  /// *"DEVICE-GLOBAL, NOT uid-SCOPED — because Killer has no auth yet, so there
  /// is no uid to scope by. Seen-state becomes ACCOUNT-owned when cloud sync
  /// lands (Phase 4), and that migration is a one-time key rename
  /// (`killer_seen_state` -> `killer_seen_state_{uid}`)"*. **All three of those
  /// premises are now false**, and each died to a different thing:
  ///
  ///   "no auth yet"     auth landed (the A1 to A6 rung), and then became
  ///                     OPTIONAL: `requireAuth` is FALSE (`auth/auth_gate
  ///                     .dart`, App Store 5.1.1(v)), so `AuthGate` returns
  ///                     `SelectionScreen` directly and a GUEST is an ordinary
  ///                     state. A uid may therefore be `kGuestScope` rather
  ///                     than a real one. *(This clause read "`requireAuth` is
  ///                     true, `AuthGate` is the app root, and a uid exists" —
  ///                     all three moved.)*
  ///   "Phase 4"         decision 6 removed cloud sync from scope PERMANENTLY.
  ///                     There is no phase in which it lands.
  ///   the key rename    was decided AGAINST. Seen-state is a serve-history
  ///                     CACHE, not account data, so it is device-global on
  ///                     purpose rather than for want of a uid.
  ///
  /// ⭐ THE CONSEQUENCE A FUTURE READER NEEDS: seen-state SURVIVES a sign-out,
  /// a sign-in as somebody else, and an account deletion. A second account on
  /// the same device continues the first one's serve order rather than starting
  /// fresh, and that is intended — the pool is a device asset and the record is
  /// "has this device shown this puzzle", not "has this person solved it".
  ///
  /// ⛔ SO DO NOT ADD A uid HERE, and do not add it to account deletion's
  /// teardown either. The stores that ARE account-owned (`StatsStore`,
  /// `SavedGameStore`) carry the uid; this one deliberately does not.
  /// *(Splendid draws the same line: stats and active-game are per-uid;
  /// settings, pool and ad-frequency are device-global.)*
  ///
  /// ⚠️ The `killer_` prefix is HYGIENE, NOT CORRECTNESS. Killer and Splendid
  /// ship under different bundle ids (`com.sarus.killer_app` vs
  /// `com.sarus.sudoku_app`), and prefs are per-app private storage, so the two
  /// key spaces are structurally incapable of colliding even if identical.
  ///
  /// ⛔ BOUNDED AND APPEND-ONLY. `stamp` is the sole mutator and there is no
  /// prune, so the blob only grows — but it is bounded by the pool itself
  /// (25,940 listed records across all six buckets), because an id can only be
  /// stamped if it was served, and only pool ids are servable.
  static const String storageKey = 'killer_seen_state';

  /// How long a burst of stamps coalesces before one write.
  ///
  /// ⚠️ CHOSEN, NOT MEASURED — stated plainly rather than dressed up as a
  /// tuned constant. It trades a wider loss window against fewer writes; see
  /// [flush] for what the window actually costs.
  static const Duration persistDebounce = Duration(seconds: 2);

  @override
  DateTime? lastServedAt(String id) => _lastServed[id];

  @override
  void stamp(String id, DateTime at) {
    // ⛔ `toUtc()` IS LOAD-BEARING. This store NEVER calls `DateTime.now()` —
    // `PoolLoader.serve` takes `now` as a parameter, so the clock belongs to
    // the caller and a local-time `DateTime` can arrive here. Epoch millis are
    // absolute, so normalising on the way in makes what comes back out of
    // [load] identical to what went in, rather than shifted by the zone.
    //
    // Unconditional overwrite, matching `InMemorySeenStateStore`: last write
    // wins, no guard. LRS re-stamps on every serve and depends on that.
    _lastServed[id] = at.toUtc();
    _schedulePersist();
  }

  /// How many distinct puzzles have been served. Test/diagnostic affordance;
  /// selection never reads it. *(Mirrors `InMemorySeenStateStore.seenCount`.)*
  int get seenCount => _lastServed.length;

  /// Writes any pending changes NOW, and is awaitable.
  ///
  /// ⚠️ DELIBERATELY NOT ON THE INTERFACE. `SeenStateStore` is synchronous and
  /// gains no `Future`-returning method; this is concrete-class API, called by
  /// `SelectionScreen`'s lifecycle handler on `AppLifecycleState.paused`.
  ///
  /// ⚠️ IT SAID *"for a Phase 4 lifecycle handler to call"*, WHICH WAS WRONG
  /// TWICE: that handler EXISTS (the persistence rung built it, on the screen
  /// that owns this store), and there is no Phase 4 — decision 6 removed cloud
  /// sync permanently, as [storageKey] above now records.
  ///
  /// ⚠️ THE RESIDUAL, STATED RATHER THAN DEFENDED AGAINST: a hard kill inside
  /// the debounce window with no pause event loses the last stamps. The cost is
  /// that those puzzles read as UNSEEN and may be served once more — which is
  /// exactly how LRS already treats an unseen puzzle. It is a re-serve, not a
  /// corruption, and it is not worth a synchronous write per stamp.
  Future<void> flush() async {
    _pending?.cancel();
    _pending = null;
    await _persist();
  }

  void _schedulePersist() {
    _pending?.cancel();
    _pending = Timer(persistDebounce, () {
      _pending = null;
      unawaited(_persist());
    });
  }

  Future<void> _persist() =>
      _prefs.setString(storageKey, jsonEncode(_encode(_lastServed)));

  static Map<String, int> _encode(Map<String, DateTime> lastServed) =>
      lastServed.map(
        (id, at) => MapEntry(id, at.toUtc().millisecondsSinceEpoch),
      );

  /// ⛔ A MALFORMED BLOB YIELDS AN EMPTY STORE AND NEVER THROWS. Seen-state is
  /// a convenience record, not the pool: losing it costs some re-serves, while
  /// throwing here would brick startup over data the app can simply rebuild.
  /// *(Same posture as Splendid's `StatsRepository._load`, which catches and
  /// returns a default rather than propagating.)*
  static Map<String, DateTime> _decode(String? raw) {
    final lastServed = <String, DateTime>{};
    if (raw == null) return lastServed;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return lastServed;
      for (final entry in decoded.entries) {
        final millis = entry.value;
        // Per-entry tolerance as well as per-blob: one bad value drops that
        // entry rather than discarding every other puzzle's timestamp.
        if (millis is! int) continue;
        lastServed[entry.key] =
            DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);
      }
    } catch (error) {
      debugPrint('PrefsSeenStateStore: unreadable seen-state blob, '
          'starting empty ($error)');
      return <String, DateTime>{};
    }
    return lastServed;
  }
}
