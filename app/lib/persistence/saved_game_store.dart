import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'saved_game.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE SAVED-GAME STORE — commit 1 of the persistence rung.
//
// ⛔ IT MATCHES `PrefsSeenStateStore`, NOT SPLENDID'S `GameStateRepository`.
// The two differ in three ways that all follow from Killer having no auth:
//
//   NO INJECTION      — `SharedPreferences.getInstance()` is called internally.
//                       Splendid does the same across 14 call sites and its
//                       tests drive them with `setMockInitialValues`, which
//                       gives a test full control of the stored bytes without
//                       an injection seam. There is nothing a `prefs` parameter
//                       would buy.
//   NO uid SCOPE      — Splendid's key is `sudoku_active_game_{uid}` because a
//                       saved game there is account-owned. Killer has no auth
//                       yet, so there is no uid to scope by and the key is
//                       DEVICE-GLOBAL. *(Splendid draws the same line: stats and
//                       active-game are per-uid; settings, pool and ad-frequency
//                       are device-global.)*
//   NO DEBOUNCE       — `PrefsSeenStateStore` coalesces a burst of stamps behind
//                       a 2 s timer, which is right for a convenience record
//                       whose loss costs a re-serve. A saved game is not that:
//                       losing the last move to a window is worse than the
//                       write. One save, one write.
//
// ⚠️ STATIC, NOT AN INSTANCE, and that is the one place it diverges from
// `PrefsSeenStateStore`'s shape rather than its conventions. That store holds a
// resident map because `SeenStateStore` is a SYNCHRONOUS interface it must
// answer thousands of reads from. This one has no such interface and no state to
// hold — every call is a single async prefs operation, so an instance would be
// ceremony around nothing.
// ═══════════════════════════════════════════════════════════════════════════

/// Local, on-device persistence for the single in-progress game.
class SavedGameStore {
  const SavedGameStore._();

  /// Where the blob lives.
  ///
  /// ⚠️ The `killer_` prefix is HYGIENE, NOT CORRECTNESS — Killer and Splendid
  /// ship under different bundle ids and prefs are per-app private storage, so
  /// the two key spaces are structurally incapable of colliding. It is here so
  /// a reader scanning the prefs namespace can tell whose key this is.
  static const String storageKey = 'killer_active_game';

  /// The saved game, or null when there is none and when the stored blob is
  /// unusable.
  ///
  /// ⛔ THE TWO NULLS ARE NOT THE SAME EVENT, AND ONLY ONE OF THEM WRITES.
  ///
  ///   ABSENT  — the key is not there. Returns null and writes NOTHING. A
  ///             `remove` here would be a needless write on every cold start of
  ///             a fresh install. *(`GameStateRepository.load` records the same
  ///             reasoning, and `PrefsSeenStateStore` likewise treats an absent
  ///             key as simply empty.)*
  ///   CORRUPT — the key is there and unreadable. The entry is CLEARED, then
  ///             null is returned. Leaving it would re-fail on every launch
  ///             forever, and there is nothing recoverable in it.
  ///
  /// ⛔ NO EXCEPTION ESCAPES. A corrupt save must never brick startup — the
  /// outer half of the posture seam documented in `saved_game.dart`. Both throw
  /// sources are covered: `jsonDecode` on malformed TEXT, and the decode of a
  /// well-formed but wrong-shaped map, which `SavedGame.fromJson` answers with
  /// null rather than a throw.
  static Future<SavedGame?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(storageKey);
    if (raw == null) return null;

    SavedGame? game;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        game = SavedGame.fromJson(decoded);
      }
    } catch (error) {
      debugPrint('SavedGameStore: unreadable save blob ($error)');
    }

    if (game == null) {
      await prefs.remove(storageKey);
      return null;
    }
    return game;
  }

  /// Writes [game], replacing any existing save.
  ///
  /// ⚠️ ONE WRITE PER CALL, UNCONDITIONALLY — see the no-debounce note above.
  static Future<void> save(SavedGame game) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(game.toJson()));
  }

  /// Removes the save.
  ///
  /// ⚠️ THIS IS WHAT A REPLAY CALLS, NOT `save`. Replay-vs-clear was resolved to
  /// CLEAR: a replay is re-derivable from the served puzzle and the widget's own
  /// budget, so a saved replay-at-zero is a redundant record whose only distinct
  /// effect is to offer Resume on a board the player has not begun.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(storageKey);
  }
}
