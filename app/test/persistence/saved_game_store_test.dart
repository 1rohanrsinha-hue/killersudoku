import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/persistence/saved_game_store.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_scope.dart';
import 'saved_game_fixture.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE SAVED-GAME STORE — the APP boundary of the posture seam.
//
// ⛔ THIS FILE IS THE OTHER HALF OF `saved_game_test.dart`, AND THE SPLIT IS THE
// POINT. There, malformation THROWS `FormatException` unwrapped, from the engine
// layer that detected it. Here, the same malformation must become a NULL and a
// cleared key, with no exception escaping. Both are true at once because they
// are true at different layers, and a single file asserting both would blur
// which layer actually rejected the save.
//
// House pattern, matching seen_state_store_prefs_test: bind first, then
// SharedPreferences.setMockInitialValues to control the stored bytes. Nothing is
// injected — the store calls getInstance() internally, and the mock gives a test
// everything an injection seam would have.
//
// ⚠️ WHAT setMockInitialValues DOES NOT PROVE: that a real device persists this
// blob across process death. It proves the encode/decode contract and that the
// store reads and writes through the `shared_preferences` API correctly.
// On-device durability is a device check, not a `flutter test` one.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // 9x9 ONLY — the fixture's box-span coordinates are geometry-specific. See
  // the header of saved_game_test.dart.
  final config = GridConfig.classic9();

  group('save and load', () {
    test('save -> load returns an equivalent game', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      await SavedGameStore(kTestScope).save(fixtureSavedGame(config));
      final loaded = await SavedGameStore(kTestScope).load();

      expect(loaded, isNotNull);
      expect(loaded!.board.toCellList(),
          fixtureSavedGame(config).board.toCellList());
      expect(loaded.puzzle.cages.length, 4);
      expect(loaded.difficulty, Difficulty.medium);
      expect(loaded.paused, isTrue);
      expect(loaded.mistakeCount, 2);
      expect(loaded.hintsRemaining, 1);
      expect(loaded.elapsedMs, 754321);
      expect(loaded.undo.length, 2);
      expect(loaded.redo.length, 2);
    });

    test('save writes under the documented key', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      await SavedGameStore(kTestScope).save(fixtureSavedGame(config));

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(SavedGameStore(kTestScope).key);
      expect(raw, isNotNull);
      // ⭐ BOTH HALVES OF THE KEY ARE PINNED AS OF A5, AND NEITHER IMPLIES THE
      // OTHER. The prefix is what a namespace scan and the fake store in
      // `game_screen_test.dart` match on; the scoped key is what is actually
      // written. Asserting only the prefix would let the uid segment vanish
      // without a single test noticing.
      expect(SavedGameStore.storageKey, 'killer_active_game');
      expect(
        SavedGameStore(kTestScope).key,
        'killer_active_game_$kTestScope',
      );
      // Round-trips as real JSON, not a Dart toString().
      expect(jsonDecode(raw!), isA<Map<String, dynamic>>());
    });

    test('clear removes the save', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      await SavedGameStore(kTestScope).save(fixtureSavedGame(config));
      expect(await SavedGameStore(kTestScope).load(), isNotNull);

      await SavedGameStore(kTestScope).clear();
      expect(await SavedGameStore(kTestScope).load(), isNull);
    });
  });

  group('an absent key', () {
    test('load returns null and writes NOTHING', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      expect(await SavedGameStore(kTestScope).load(), isNull);

      // ⛔ THE NO-WRITE HALF IS THE ACTUAL CLAIM. Returning null on an absent key
      // is easy; doing it without a needless `remove` on every cold start of a
      // fresh install is the behaviour being pinned.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });
  });

  group('a corrupt blob must never brick startup', () {
    /// Every case asserts the SAME three things: no throw, a null result, and a
    /// cleared key. The clearing is what stops a bad blob re-failing on every
    /// launch forever.
    Future<void> expectDiscarded(String blob, {required String because}) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SavedGameStore(kTestScope).key: blob,
      });

      final loaded = await SavedGameStore(kTestScope).load();
      expect(loaded, isNull, reason: because);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(SavedGameStore(kTestScope).key),
        isNull,
        reason: 'a corrupt entry is cleared, not left to re-fail',
      );
    }

    test('garbage that is not JSON at all', () async {
      // Covers the jsonDecode throw, which SavedGame.fromJson never sees.
      await expectDiscarded('}{not json', because: 'unparseable text');
    });

    test('valid JSON of the wrong shape', () async {
      await expectDiscarded('[1,2,3]', because: 'a list, not an object');
    });

    test('an envelope with a bad version', () async {
      final json = fixtureSavedGame(config).toJson()..['v'] = 99;
      await expectDiscarded(jsonEncode(json), because: 'version gate');
    });

    test('an envelope whose nested puzzle is malformed', () async {
      final json = fixtureSavedGame(config).toJson();
      (json['puzzle'] as Map<String, dynamic>)['cages'] = 42;
      await expectDiscarded(jsonEncode(json), because: 'engine-layer throw');
    });

    test('an envelope with an unknown difficulty', () async {
      final json = fixtureSavedGame(config).toJson()
        ..['difficulty'] = 'impossible';
      await expectDiscarded(jsonEncode(json), because: 'unnameable tier');
    });

    test('a snapshot board of the wrong length', () async {
      // ⭐ THE FINDING-1 CASE AT THE APP BOUNDARY. `Board.fromList` validates by
      // assert, stripped in release AOT, and snapshot boards do not pass through
      // KillerPuzzle's own guard — so without the envelope's `_requireCells`
      // this blob would produce a silently broken board in release instead of a
      // discarded save.
      final json = fixtureSavedGame(config).toJson();
      (json['undo'] as List)[0]['board'] = [1, 2, 3];
      await expectDiscarded(jsonEncode(json), because: 'short snapshot board');
    });

    test('a snapshot board with an out-of-range cell', () async {
      final json = fixtureSavedGame(config).toJson();
      final cells = List<int>.filled(config.totalCells, 0);
      cells[0] = 99;
      (json['undo'] as List)[1]['board'] = cells;
      await expectDiscarded(jsonEncode(json), because: 'cell value 99');
    });

    test('a note digit of 0, which is not a pencil mark', () async {
      final json = fixtureSavedGame(config).toJson();
      (json['notes'] as List)[0][0] = [0];
      await expectDiscarded(jsonEncode(json), because: '0 is the empty marker');
    });
  });
}
