import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

// The interstitial frequency cap. Owns the two facts the cap needs — how many
// games have ended, and when an interstitial last actually showed — and the
// decision built from them.
//
// CLAUDE.md's ad rules this enforces: interstitials at "natural breakpoints
// only (after completing/abandoning a game), NEVER mid-puzzle, frequency-capped
// (~1 per 2-3 min; none on first session/game)". ⚠️ Killer's sessions are longer
// and more cognitively loaded than classic Sudoku, and CLAUDE.md says to cap
// MORE aggressively here for exactly that reason — so the gap below takes the
// conservative end of the range rather than the middle.
//
// ⚠️ DEVICE-GLOBAL, NOT uid-namespaced — a deliberate divergence from
// `StatsStore` and `SavedGameStore`, which ARE per-uid. The cap protects the
// person holding the phone, not an account: namespacing it by uid would make
// sign-out/sign-in a cap-reset hole (switch accounts, get another ad
// immediately). This matches `GameSettingsStore` and `PrefsSeenStateStore`,
// device-global for the same class of reason. Do NOT "fix" this to match stats.
//
// ⚠️ THIS IS THE APP'S FIRST DateTime.now(). Everything else times with
// Stopwatch (monotonic, per-game, resets each launch) — which cannot work here,
// because a cap that forgets on relaunch would serve back-to-back ads to anyone
// who reopens the app. A wall clock is the only thing that survives a restart,
// and the cost is that the cap is only as honest as the device clock. Every
// clock-weirdness path below is therefore steered toward FEWER ads.
class AdFrequency {
  const AdFrequency();

  // ⚠️ `killer_`-PREFIXED, like every other key this app writes. Prefs are
  // per-app private storage and the two apps ship under different bundle ids, so
  // the key spaces cannot collide even if identical — the prefix is hygiene, and
  // it keeps a `killer_`-wide sweep meaningful.
  //
  // Device-global: no {uid} segment, unlike killer_stats_/killer_active_game_.
  static const _key = 'killer_ad_frequency';
  static const _schemaVersion = 1;

  // The conservative end of CLAUDE.md's "~1 per 2-3 min".
  static const _kMinGap = Duration(minutes: 3);

  // Blob shape: {'v': 1, 'last': <epochMs>, 'games': <int>}
  // 'last' is ABSENT until an ad has actually shown (null = never shown), which
  // is why it is read as a nullable rather than defaulted to 0 — a 0 would read
  // as "shown at the epoch", i.e. cap long elapsed, which is the wrong default.
  Future<(int games, int? lastMs)> _read(SharedPreferences prefs) async {
    final raw = prefs.getString(_key);
    if (raw == null) return (0, null);
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      if (json['v'] != _schemaVersion) return (0, null);
      return (
        (json['games'] as num?)?.toInt() ?? 0,
        (json['last'] as num?)?.toInt(),
      );
    } catch (_) {
      // Corrupt blob reads as empty, never throws — the same posture as
      // `SavedGameStore.load` and `PrefsSeenStateStore`. Empty means games == 0,
      // which SKIPS the ad (the first-game gate), so a corrupt read fails
      // CLOSED.
      return (0, null);
    }
  }

  // `'last': ?lastMs` is a null-aware element: a null lastMs OMITS the entry
  // entirely rather than writing 'last': null. That omission is load-bearing —
  // _read above distinguishes ABSENT ("never shown") from present, and a
  // 'last': null would parse back as null but is a different blob shape. Do not
  // "clarify" this into an unconditional 'last': lastMs.
  Future<void> _write(SharedPreferences prefs, int games, int? lastMs) =>
      prefs.setString(
        _key,
        jsonEncode({
          'v': _schemaVersion,
          'games': games,
          'last': ?lastMs,
        }),
      );

  // Called once per ENDED game, on the way out to the selection screen. Returns
  // whether an interstitial is allowed right now, and records that this game
  // happened.
  //
  // ⛔ ORDER IS LOAD-BEARING: the gates read the games count from BEFORE this
  // game, then the count is incremented. A player's first game therefore reads
  // games == 0 and skips. Incrementing first would read 1 and show an ad on the
  // very first game — exactly what "none on first session/game" forbids.
  //
  // Returns false on ANY failure — a prefs throw, a corrupt blob, anything.
  // Fail-closed: the cost of a missed ad is nothing; the cost of an unwanted one
  // is a policy violation.
  Future<bool> onGameEnded() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final (games, lastMs) = await _read(prefs);

      // Gate: not the first game. Reads the PRE-increment count (see above).
      final notFirstGame = games >= 1;

      var allowed = notFirstGame;
      var repairedLast = lastMs;

      if (allowed && lastMs != null) {
        final elapsed = DateTime.now().millisecondsSinceEpoch - lastMs;
        // Gate: >= 3 minutes since an ad ACTUALLY showed.
        //
        // ⚠️ This single comparison ALSO handles a backward clock set, and that
        // is deliberate, not an accident: a rollback makes `elapsed` NEGATIVE,
        // and negative < _kMinGap, so it skips. Do NOT "fix" this with
        // elapsed.abs() or a separate isNegative branch — abs() would turn a
        // rollback into a LARGE elapsed and let the ad through, which is the
        // exact opposite of what we want.
        if (elapsed < _kMinGap.inMilliseconds) {
          allowed = false;
          // REPAIR, and the one deliberate exception to "only write `last` when
          // an ad actually shows". A large backward clock set (days) would
          // otherwise leave `last` parked in the future and suppress every ad
          // until the clock caught up — a lockout, not a cap. Pinning `last` to
          // now costs exactly one skipped ad and makes the next check sane.
          // Only fires on a rollback; an ordinary within-3-min skip leaves
          // `last` alone.
          if (elapsed < 0) repairedLast = DateTime.now().millisecondsSinceEpoch;
        }
      }

      await _write(prefs, games + 1, repairedLast);
      return allowed;
    } catch (_) {
      return false;
    }
  }

  // Stamps the cap. Called ONLY after an ad was actually handed to the SDK —
  // never on a mere attempt. Writing this on an attempt would let a no-fill burn
  // the 3-minute window and silently suppress the next real ad.
  Future<void> recordShown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final (games, _) = await _read(prefs);
      await _write(prefs, games, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      // Non-fatal. Worst case the cap forgets this ad and allows the next one
      // slightly early — one extra ad, never a crash, never a blocked exit.
    }
  }
}
