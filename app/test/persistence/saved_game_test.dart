import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/persistence/saved_game.dart';
import 'package:killer_engine/engine.dart';

import 'saved_game_fixture.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE SAVED-GAME ENVELOPE — scoring docs/cage_roundtrip_prediction.md.
//
// ⛔ THE FIXTURE IS INSTANTIATED AT 9x9 ONLY, AND THAT IS A CORRECTNESS
// CONSTRAINT RATHER THAN A CONVENIENCE. Its cage coordinates are chosen to cross
// SPECIFIC box boundaries: (2,0)-(3,0)-(4,0) crosses the box-ROW boundary at
// 9x9's 3x3 boxes (rows 0-2 | 3-5), and (5,2)-(5,3)-(5,4) crosses the box-COLUMN
// boundary (cols 0-2 | 3-5). At 6x6 the boxes are 2x3, so the SAME coordinates
// cross different boundaries — or none — and R2's box-spanning clause would be
// silently unexercised while every assertion still passed. **A 6x6 test needs a
// different fixture; it must not reuse this one.**
//
// ⚠️ TWO BOUNDARIES, KEPT DISTINCT ON PURPOSE. R2 and R3 sit at the ENGINE
// boundary and assert `FormatException` UNWRAPPED, straight out of
// `KillerPuzzle.fromJson` / `Cage` / the `KillerPuzzle` constructor. The APP
// boundary — where those throws become a null — is `saved_game_store_test.dart`.
// Collapsing them would hide which layer actually rejected a bad save.
//
// ⚠️ LAYER ATTRIBUTION IS BY MESSAGE, AND THAT IS A REAL LIMIT. Dart cannot
// assert "this throw came from that class", so each R3 case matches the thrower's
// own message text. If a message is reworded, the test fails and the wording is
// re-pinned; it does NOT silently start scoring a different layer.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final config = GridConfig.classic9();

  /// A REAL encode/decode boundary, which R1 requires explicitly.
  ///
  /// ⛔ NOT MAP-TO-MAP. Comparing `toJson()` against `fromJson()` without going
  /// through a string would pass a value that is not JSON-encodable at all — a
  /// record, a `Set`, a `DateTime` — and that value would throw on a device
  /// instead. The `jsonEncode` here is the only thing that proves the envelope
  /// is actually serializable.
  SavedGame roundTrip(SavedGame game) {
    final encoded = jsonEncode(game.toJson());
    final decoded = jsonDecode(encoded) as Map<String, dynamic>;
    final restored = SavedGame.fromJson(decoded);
    expect(restored, isNotNull, reason: 'the fixture must survive a round trip');
    return restored!;
  }

  /// The fixture puzzle's JSON, freshly decoded so each case mutates its own
  /// copy and JSON types (not Dart literals) reach the parser.
  Map<String, dynamic> puzzleJson() =>
      jsonDecode(jsonEncode(fixturePuzzle(config).toJson()))
          as Map<String, dynamic>;

  group('R1 - the play state round-trips element-wise', () {
    test('board survives cell for cell', () {
      final original = fixtureSavedGame(config);
      final restored = roundTrip(original);

      for (int r = 0; r < config.size; r++) {
        for (int c = 0; c < config.size; c++) {
          expect(
            restored.board.valueAt(r, c),
            original.board.valueAt(r, c),
            reason: 'cell ($r,$c)',
          );
        }
      }
    });

    test('notes survive as SETS, per cell', () {
      final original = fixtureSavedGame(config);
      final restored = roundTrip(original);

      // ⛔ SET EQUALITY, NOT LIST EQUALITY, AND IT IS MANDATORY: `_notesToJson`
      // SORTS on write, so an unsorted in-memory set and its sorted serialized
      // form are equal as sets and unequal as lists. Asserting list equality
      // would score a correct round trip as a failure.
      for (int r = 0; r < config.size; r++) {
        for (int c = 0; c < config.size; c++) {
          expect(
            restored.notes[r][c],
            equals(original.notes[r][c]),
            reason: 'notes at ($r,$c)',
          );
        }
      }
      expect(restored.notes[4][4], equals({3, 5, 7}), reason: 'multi-digit');
      expect(restored.notes[7][7], equals({9}), reason: 'single-digit');
      expect(restored.notes[0][0], isEmpty, reason: 'an empty note cell');
    });

    test('the undo stack survives in depth and per level', () {
      final original = fixtureSavedGame(config);
      final restored = roundTrip(original);

      expect(restored.undo.length, original.undo.length);
      expect(restored.undo.length, greaterThanOrEqualTo(2));

      for (int i = 0; i < original.undo.length; i++) {
        expect(
          restored.undo[i].board.toCellList(),
          original.undo[i].board.toCellList(),
          reason: 'undo[$i] board',
        );
        for (int r = 0; r < config.size; r++) {
          for (int c = 0; c < config.size; c++) {
            expect(
              restored.undo[i].notes[r][c],
              equals(original.undo[i].notes[r][c]),
              reason: 'undo[$i] notes ($r,$c)',
            );
          }
        }
      }

      // The levels must DIFFER, or per-level fidelity is untested.
      expect(
        restored.undo[0].board.toCellList(),
        isNot(restored.undo[1].board.toCellList()),
      );
    });

    test('the redo stack survives in depth and per level', () {
      final original = fixtureSavedGame(config);
      final restored = roundTrip(original);

      expect(restored.redo.length, original.redo.length);
      expect(restored.redo.length, greaterThanOrEqualTo(2));

      for (int i = 0; i < original.redo.length; i++) {
        expect(
          restored.redo[i].board.toCellList(),
          original.redo[i].board.toCellList(),
          reason: 'redo[$i] board',
        );
        for (int r = 0; r < config.size; r++) {
          for (int c = 0; c < config.size; c++) {
            expect(
              restored.redo[i].notes[r][c],
              equals(original.redo[i].notes[r][c]),
              reason: 'redo[$i] notes ($r,$c)',
            );
          }
        }
      }

      expect(
        restored.redo[0].board.toCellList(),
        isNot(restored.redo[1].board.toCellList()),
      );
    });

    test('the scalars survive exactly', () {
      final restored = roundTrip(fixtureSavedGame(config));

      expect(restored.mistakeCount, 2);
      expect(restored.hintsRemaining, 1);
      expect(restored.elapsedMs, 754321);
      expect(restored.difficulty, Difficulty.medium);
    });

    test('paused: true survives', () {
      // ⛔ THE FIXTURE IS PAUSED, WHICH IS WHY THIS TEST MEANS ANYTHING. `false`
      // is the field's default on the game screen, so a false fixture would
      // round-trip indistinguishably through a field never written at all.
      expect(fixtureSavedGame(config).paused, isTrue, reason: 'fixture guard');
      expect(roundTrip(fixtureSavedGame(config)).paused, isTrue);
    });

    test('difficulty round-trips as a STRING and rebuilds', () {
      final json = fixtureSavedGame(config).toJson();
      expect(json['difficulty'], 'medium', reason: 'stored as the enum name');
      expect(json['difficulty'], isA<String>());
      expect(roundTrip(fixtureSavedGame(config)).difficulty, Difficulty.medium);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // ENV - THE VERSION GATE AND THE v1 MIGRATION
  //
  // ⛔ THE FIRST TWO CASES ARE A PAIR, AND EITHER ALONE PROVES THE WRONG HALF.
  // A v1 envelope missing both keys must DECODE with defaults (the tolerant
  // path); a v2 envelope missing either key must be DISCARDED (a damaged new
  // save staying loud). A key-absence fallback would pass the first and fail
  // the second — which is the whole reason the decode gates on the VERSION
  // rather than on whether the key happens to be there.
  //
  // ⚠️ DISCARDED, NOT THROWN, IS WHAT IS ASSERTED HERE. `fromJson` is the app
  // boundary and answers a malformed envelope with null; the unwrapped
  // `FormatException` is R3's subject one layer in.
  // ═════════════════════════════════════════════════════════════════════════
  group('ENV - the version gate and the v1 migration', () {
    /// The current envelope, renumbered to v1 with the two fields the stats
    /// rung added stripped back out — i.e. exactly what a pre-rung save is.
    Map<String, dynamic> v1Json() {
      final json = jsonDecode(jsonEncode(fixtureSavedGame(config).toJson()))
          as Map<String, dynamic>;
      json['v'] = 1;
      json.remove('isReplay');
      json.remove('gameStarted');
      return json;
    }

    test('a v1 envelope with both keys ABSENT decodes to (false, true)', () {
      final restored = SavedGame.fromJson(v1Json());

      expect(restored, isNotNull,
          reason: 'a pre-rung save must survive the bump, not be discarded and '
              'then removed by SavedGameStore.load');
      expect(restored!.isReplay, isFalse,
          reason: 'a v1 save could not have flagged a replay, so false is a '
              'reconstruction rather than a guess');
      expect(restored.gameStarted, isTrue,
          reason: 'true is exactly what the v1-era restore forced, so the save '
              'resumes precisely as it did before the bump');
    });

    test('a v1 envelope keeps every OTHER field', () {
      // Guards a migration that reaches the defaults by abandoning the rest of
      // the decode — which would pass the case above and lose the game.
      final restored = SavedGame.fromJson(v1Json())!;

      expect(restored.mistakeCount, 2);
      expect(restored.hintsRemaining, 1);
      expect(restored.elapsedMs, 754321);
      expect(restored.paused, isTrue);
      expect(restored.difficulty, Difficulty.medium);
      expect(restored.puzzle.cages.length, 4, reason: 'the cages came too');
    });

    test('a v2 envelope MISSING isReplay is discarded', () {
      final json = fixtureSavedGame(config).toJson()..remove('isReplay');
      expect(json['v'], SavedGame.schemaVersion,
          reason: 'precondition: the fixture writes the CURRENT version, so '
              'this is a damaged new save and not an old one');
      expect(SavedGame.fromJson(json), isNull,
          reason: 'a v2 save that lost the key must not quietly read as a '
              'non-replay');
    });

    test('a v2 envelope MISSING gameStarted is discarded', () {
      final json = fixtureSavedGame(config).toJson()..remove('gameStarted');
      expect(SavedGame.fromJson(json), isNull,
          reason: 'and must not quietly read as an already-started game');
    });

    test('the relaxed gate still rejects both ends of the range', () {
      // ⛔ ADJACENT VALUES, NOT A FAR-AWAY 99. The store suite already pins 99;
      // what the RANGE introduces is a boundary, and only schemaVersion + 1 and
      // 0 can tell an inclusive bound from an exclusive one.
      final tooNew = fixtureSavedGame(config).toJson()
        ..['v'] = SavedGame.schemaVersion + 1;
      expect(SavedGame.fromJson(tooNew), isNull,
          reason: 'a save from a LATER build is unreadable, not migratable');

      final tooOld = fixtureSavedGame(config).toJson()..['v'] = 0;
      expect(SavedGame.fromJson(tooOld), isNull,
          reason: 'there is no version below 1 to migrate from');
    });

    test('both flags round-trip at v2, each differing from the v1 fallback',
        () {
      // The fixture inverts both against the fallback (false, true) on purpose,
      // so a decode that wrongly took the v1 path would be visible here.
      final original = fixtureSavedGame(config);
      expect(original.isReplay, isTrue, reason: 'fixture guard');
      expect(original.gameStarted, isFalse, reason: 'fixture guard');

      final restored = roundTrip(original);
      expect(restored.isReplay, isTrue);
      expect(restored.gameStarted, isFalse);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // S5/S6/S7 — the v3 bump and the persisted `hintsGranted`, scoring
  // docs/rewarded_lifecycle_prediction.md.
  //
  // ⛔ WHY THE FIELD IS PERSISTED AT ALL: the rewarded-hint cap is meaningless
  // if it resets on resume — a player could background-and-reopen to refill it.
  // The counter therefore has to survive the envelope, which is what makes this
  // a schema change rather than a screen-local field.
  //
  // ⚠️ NO GAMEPLAY IS EXERCISED HERE, DELIBERATELY. This is the envelope only:
  // `_persist` does not yet write the field and `_restoreFromSnapshot` does not
  // yet read it. Those land with the gameplay wiring, and a test asserting them
  // now would be asserting against code that does not exist.
  group('S5 - the v3 envelope round-trips hintsGranted element-wise', () {
    test('a NON-ZERO hintsGranted survives a real encode/decode boundary', () {
      final original = fixtureSavedGame(config);
      // ⛔ THE PRECONDITION IS THE BAR'S OWN CLAUSE, NOT DECORATION. A zero
      // fixture round-trips through a field that was never written, so S5
      // requires the value to be non-zero before the assertion below means
      // anything.
      expect(original.hintsGranted, isNot(0),
          reason: 'fixture guard: a zero value would round-trip vacuously');

      final restored = roundTrip(original);
      expect(restored.hintsGranted, original.hintsGranted);
      expect(restored.hintsGranted, 3);
    });

    test('and the neighbouring fields are undisturbed by the bump', () {
      // Guards a bump that reaches the new field by disturbing the map around
      // it — an int written into the wrong key, or a cage list dropped while
      // the envelope grew.
      final original = fixtureSavedGame(config);
      final restored = roundTrip(original);

      expect(restored.hintsRemaining, original.hintsRemaining,
          reason: 'the adjacent counter must not be crossed with the new one');
      expect(restored.hintsRemaining, 1);
      expect(restored.mistakeCount, 2);
      expect(restored.elapsedMs, 754321);

      // The cage-carrying half of the envelope, which the bump also must not
      // disturb — R2's subject, re-checked at the new version.
      expect(restored.puzzle.cages.length, original.puzzle.cages.length);
      expect(restored.puzzle.cages.length, 4);
      for (int i = 0; i < original.puzzle.cages.length; i++) {
        expect(restored.puzzle.cages[i].sum, original.puzzle.cages[i].sum,
            reason: 'cage $i sum');
        expect(restored.puzzle.cages[i].cells, original.puzzle.cages[i].cells,
            reason: 'cage $i cells');
      }
    });

    test('the envelope writes version 3', () {
      expect(SavedGame.schemaVersion, 3);
      expect(fixtureSavedGame(config).toJson()['v'], 3);
    });
  });

  group('S6 - a pre-v3 save decodes with hintsGranted defaulted, not rejected',
      () {
    /// A genuine pre-bump shape: the current envelope renumbered and with the
    /// key that did not exist at that version stripped back out.
    Map<String, dynamic> preV3Json(int version) {
      final json = jsonDecode(jsonEncode(fixtureSavedGame(config).toJson()))
          as Map<String, dynamic>;
      json['v'] = version;
      json.remove('hintsGranted');
      if (version < 2) {
        json.remove('isReplay');
        json.remove('gameStarted');
      }
      return json;
    }

    test('a v2 envelope with hintsGranted ABSENT decodes, defaulting to 0', () {
      final restored = SavedGame.fromJson(preV3Json(2));

      expect(restored, isNotNull,
          reason: 'a pre-bump save must survive the bump, not be discarded and '
              'then removed by SavedGameStore.load');
      expect(restored!.hintsGranted, 0,
          reason: 'a v2 save could not have granted a rewarded hint, so 0 is a '
              'reconstruction rather than a guess');
    });

    test('a v1 envelope does the same, alongside its own two defaults', () {
      final restored = SavedGame.fromJson(preV3Json(1));

      expect(restored, isNotNull);
      expect(restored!.hintsGranted, 0);
      // The v1 pair still resolves as ENV pins it — the new default must not
      // have disturbed the older migration.
      expect(restored.isReplay, isFalse);
      expect(restored.gameStarted, isTrue);
    });

    test('a pre-v3 envelope keeps every OTHER field', () {
      // Guards a migration that reaches the default by abandoning the rest of
      // the decode — which would pass the cases above and lose the game.
      final restored = SavedGame.fromJson(preV3Json(2))!;

      expect(restored.mistakeCount, 2);
      expect(restored.hintsRemaining, 1);
      expect(restored.elapsedMs, 754321);
      expect(restored.paused, isTrue);
      expect(restored.difficulty, Difficulty.medium);
      expect(restored.puzzle.cages.length, 4, reason: 'the cages came too');
    });

    test('a resumed pre-v3 game therefore starts with a FULL cap', () {
      // The point of the default, stated as a behaviour rather than a number:
      // zero granted means nothing has been spent against the per-game ceiling,
      // so an old save cannot arrive pre-capped and cannot arrive farmable.
      expect(SavedGame.fromJson(preV3Json(2))!.hintsGranted, 0);
    });
  });

  group('S7 - a malformed hintsGranted is rejected, never coerced', () {
    /// A CURRENT-version envelope with the key replaced by a bad value, so the
    /// v3 branch is the one under test rather than the migration path.
    Map<String, dynamic> withHintsGranted(Object? value) {
      final json = jsonDecode(jsonEncode(fixtureSavedGame(config).toJson()))
          as Map<String, dynamic>;
      json['hintsGranted'] = value;
      return json;
    }

    test('precondition: the same blob decodes when the value is a real int',
        () {
      // ⛔ THE NON-VACUITY GUARD. Without it every case below would pass on a
      // decode that rejected the blob for some unrelated reason.
      final ok = SavedGame.fromJson(withHintsGranted(3));
      expect(ok, isNotNull);
      expect(ok!.hintsGranted, 3);
    });

    test('a STRING "2" is discarded, not parsed', () {
      expect(SavedGame.fromJson(withHintsGranted('2')), isNull,
          reason: 'a numeric-looking string must not be coerced to 2');
    });

    test('a MAP is discarded', () {
      expect(SavedGame.fromJson(withHintsGranted(<String, dynamic>{'n': 2})),
          isNull);
    });

    test('a NULL is discarded, not read as 0', () {
      // ⛔ THE CASE THE DEFAULT COULD SWALLOW. At v3 the key is required, so a
      // null must fail loudly rather than fall through to the migration's 0 —
      // otherwise a damaged new save would silently restore a full cap.
      expect(SavedGame.fromJson(withHintsGranted(null)), isNull);
    });

    test('a DOUBLE is discarded — Dart ints and doubles are distinct here', () {
      expect(SavedGame.fromJson(withHintsGranted(2.5)), isNull);
    });
  });

  group('R2 - the cages round-trip element-wise', () {
    test('the cage count survives', () {
      final original = fixtureSavedGame(config);
      final restored = roundTrip(original);

      expect(restored.puzzle.cages.length, original.puzzle.cages.length);
      expect(restored.puzzle.cages.length, 4);
    });

    test('every cage keeps its sum and its cells, in order', () {
      final original = fixtureSavedGame(config);
      final restored = roundTrip(original);

      // ⛔ PER CAGE, NEVER IN AGGREGATE. A total-sum or count-only check would
      // pass a partition that lost a cell from one cage and gained it in
      // another — which is precisely the corruption this bar exists to catch.
      for (int i = 0; i < original.puzzle.cages.length; i++) {
        expect(
          restored.puzzle.cages[i].sum,
          original.puzzle.cages[i].sum,
          reason: 'cage $i sum',
        );
        expect(
          restored.puzzle.cages[i].cells,
          original.puzzle.cages[i].cells,
          reason: 'cage $i cells, in order',
        );
      }
    });

    test('the box-spanning cages and the size-4 elbow specifically survive',
        () {
      final restored = roundTrip(fixtureSavedGame(config));
      final byCells = {
        for (final cage in restored.puzzle.cages) cage.cells.toString(): cage,
      };

      expect(
        byCells[kVerticalBoxSpanner.toString()],
        isNotNull,
        reason: 'crosses the box-ROW boundary (rows 0-2 | 3-5)',
      );
      expect(
        byCells[kHorizontalBoxSpanner.toString()],
        isNotNull,
        reason: 'crosses the box-COLUMN boundary (cols 0-2 | 3-5)',
      );
      final elbow = byCells[kElbow.toString()];
      expect(elbow, isNotNull, reason: 'the L-shaped cage');
      expect(elbow!.cells.length, 4, reason: 'size >= 3, and not a rectangle');
    });
  });

  group('R3 - malformed cage input is rejected, by a named layer', () {
    test('cages not a list -> KillerPuzzle.fromJson', () {
      final json = puzzleJson()..['cages'] = 42;
      expect(
        () => KillerPuzzle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('"cages" to be a list'),
          ),
        ),
      );
    });

    test('a cage entry is not a map -> KillerPuzzle.fromJson', () {
      final json = puzzleJson()..['cages'] = [42];
      expect(
        () => KillerPuzzle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Expected a cage object'),
          ),
        ),
      );
    });

    test('a cell is not a 2-element list -> KillerPuzzle.fromJson', () {
      final json = puzzleJson();
      (json['cages'] as List)[0]['cells'][0] = [1, 2, 3];
      expect(
        () => KillerPuzzle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('[row,col] pair'),
          ),
        ),
      );
    });

    test('a cage sum outside the achievable range -> Cage factory', () {
      final json = puzzleJson();
      (json['cages'] as List)[3]['sum'] = 999;
      expect(
        () => KillerPuzzle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('cannot sum to 999'),
          ),
        ),
      );
    });

    test('a cage repeating a cell -> Cage factory', () {
      final json = puzzleJson();
      // The 2-cell cage, whose sum stays valid for length 2 — so the repeat
      // check is what fires, not the sum check that follows it.
      (json['cages'] as List)[3]['cells'] = [
        [0, 0],
        [0, 0],
      ];
      expect(
        () => KillerPuzzle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('repeats a cell'),
          ),
        ),
      );
    });

    test('a cell outside the grid -> Cage factory', () {
      final json = puzzleJson();
      (json['cages'] as List)[3]['cells'][0] = [99, 0];
      expect(
        () => KillerPuzzle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('outside the grid'),
          ),
        ),
      );
    });

    test('a version mismatch -> KillerPuzzle.fromJson version gate', () {
      final json = puzzleJson()..['v'] = 99;
      expect(
        () => KillerPuzzle.fromJson(json),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Unsupported save version 99'),
          ),
        ),
      );
    });
  });

  group('OVERLAP - scored OUTSIDE R3', () {
    // ⛔ THIS IS AN EIGHTH THROWER THE BLIND PREDICTION UNDER-ENUMERATED, AND IT
    // IS DELIBERATELY NOT A ROW OF R3. R3's table locked SEVEN rows before any
    // code existed; widening a locked bar after seeing the implementation is the
    // re-scoring the prediction docs forbid. R3 scores 7-against-7, and this is
    // recorded as a finding beside it.
    //
    // The layer is genuinely third: `KillerPuzzle`'s CONSTRUCTOR builds its cage
    // index eagerly and detects the overlap there — neither `fromJson`'s own
    // checks nor `Cage`'s factory can see it, because each cage is individually
    // well-formed.
    test('two cages claiming one cell -> the KillerPuzzle constructor', () {
      expect(
        () => KillerPuzzle(
          config: config,
          cages: [
            Cage(config, const [(0, 0), (0, 1)], 5),
            Cage(config, const [(0, 1), (0, 2)], 7),
          ],
          board: Board.empty(config),
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('claimed by two cages'),
          ),
        ),
      );
    });
  });
}
