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
//   uid-SCOPED (A5)   — matching Splendid's `sudoku_active_game_{uid}`, because
//                       a saved game is account-owned. This bullet read "NO uid
//                       SCOPE ... Killer has no auth yet"; auth landed at A1 to
//                       A4. *(Splendid draws the line in the same place: stats
//                       and active-game are per-uid; settings, pool and
//                       ad-frequency stay device-global, and so do Killer's
//                       `GameSettingsStore` and `PrefsSeenStateStore`.)*
//   NO DEBOUNCE       — `PrefsSeenStateStore` coalesces a burst of stamps behind
//                       a 2 s timer, which is right for a convenience record
//                       whose loss costs a re-serve. A saved game is not that:
//                       losing the last move to a window is worse than the
//                       write. One save, one write.
//
// ⚠️ AN INSTANCE AS OF A5, AND THE OLD REASONING IS WORTH KEEPING BECAUSE IT
// EXPLAINS WHAT CHANGED. This read "STATIC, NOT AN INSTANCE ... this one has no
// such interface and no state to hold — every call is a single async prefs
// operation, so an instance would be ceremony around nothing." That was true
// while there was nothing to construct WITH. There is now: the uid.
//
// ⛔ IT STILL HOLDS NO RESIDENT STATE, and the distinction matters.
// `PrefsSeenStateStore` is an instance because it must answer thousands of
// SYNCHRONOUS reads from a resident map. This one is an instance solely to carry
// a key segment — every call is still a single async prefs operation, and
// constructing one per call site is deliberate and free.
// ═══════════════════════════════════════════════════════════════════════════

/// Local, on-device persistence for one account's single in-progress game.
class SavedGameStore {
  /// [uid] is the account's Firebase uid, or `kGuestScope` when there is no
  /// signed-in user. Callers resolve it through `currentUserScope()`; this class
  /// takes it as data and never asks who is signed in.
  const SavedGameStore(this.uid);

  final String uid;

  /// The un-scoped PREFIX. ⛔ NOT A COMPLETE KEY ON ITS OWN AS OF A5 — nothing
  /// is stored under this string. [key] is what the store reads and writes.
  ///
  /// ⚠️ IT REMAINS PUBLIC AND UNCHANGED IN VALUE ON PURPOSE: it is what a
  /// namespace scan matches on, and `game_screen_test.dart`'s fake
  /// `SharedPreferencesStorePlatform` uses it to recognise this store's writes
  /// across any uid. Renaming it would break that recognition silently.
  ///
  /// ⚠️ The `killer_` prefix is HYGIENE, NOT CORRECTNESS — Killer and Splendid
  /// ship under different bundle ids and prefs are per-app private storage, so
  /// the two key spaces are structurally incapable of colliding. It is here so
  /// a reader scanning the prefs namespace can tell whose key this is.
  static const String storageKey = 'killer_active_game';

  /// Where THIS account's blob lives: `killer_active_game_{uid}`.
  ///
  /// ⭐ PUBLIC, UNLIKE `StatsStore._key`, AND THE ASYMMETRY IS DELIBERATE. Tests
  /// assert on the raw stored blob for this store — round-tripping it, holding
  /// it open across a mutation, checking a corrupt entry is cleared — so they
  /// need the exact key. Stats tests never touch raw prefs, so that key stays
  /// private.
  ///
  /// ⛔ PRE-A5 SAVES UNDER THE BARE `killer_active_game` ARE NOT MIGRATED AND
  /// NOT DELETED — orphaned in place, unread, per the same reasoning recorded at
  /// `StatsStore._key`.
  String get key => '${storageKey}_$uid';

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
  Future<SavedGame?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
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
      await prefs.remove(key);
      return null;
    }
    return game;
  }

  /// Writes [game], replacing any existing save.
  ///
  /// ⚠️ ONE WRITE PER CALL, UNCONDITIONALLY — see the no-debounce note above.
  Future<void> save(SavedGame game) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(game.toJson()));
  }

  /// Removes the save.
  ///
  /// ⚠️ THIS IS WHAT A REPLAY CALLS, NOT `save`. Replay-vs-clear was resolved to
  /// CLEAR: a replay is re-derivable from the served puzzle and the widget's own
  /// budget, so a saved replay-at-zero is a redundant record whose only distinct
  /// effect is to offer Resume on a board the player has not begun.
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
