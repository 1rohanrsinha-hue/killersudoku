import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:killer_app/persistence/saved_game_store.dart';
import 'package:killer_app/screens/game_screen.dart';
import 'package:killer_app/stats/stats_store.dart';

import '../test_scope.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE SCOPE SEAM — A5.
//
// ⛔ THIS FILE EXISTS TO PROVE ONE THING THE REST OF THE SUITE CANNOT: that
// omitting the scope FAILS, and fails where a test can see it.
//
// Every other test in `app/test/` passes an explicit scope, so all of them
// would stay green if the seam silently fell back to a guest namespace instead
// of throwing. That is the failure this seam is most at risk of, and a green
// suite is exactly what it would look like. So the absence is asserted directly
// here rather than assumed everywhere else.
//
// ⚠️ THE MECHANISM IS NOT PREDICTED, IT IS OBSERVED. `FirebaseAuth.instance` is
// unreachable under `flutter_test` — `widget_test.dart` already records that
// `AuthStatus.signedIn` is structurally unreachable for the same reason. What
// this file pins is WHERE that throw surfaces: synchronously out of
// `initState`, where `pumpWidget` rethrows it, rather than inside an async
// store call where a discarded future or an existing `catch` would swallow it.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  // Matching `stats_store_test.dart`: the plain `test` cases below reach
  // `SharedPreferences` without a `testWidgets` to bring the binding up.
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  final config = GridConfig.six();
  final puzzle = KillerPuzzle(
    config: config,
    cages: [
      Cage(config, const [(0, 0), (0, 1)], 5),
    ],
    board: Board.empty(config),
  );

  Widget host({String? scope}) => MaterialApp(
        home: GameScreen(
          puzzle: puzzle,
          solution: Board.empty(config),
          difficulty: Difficulty.medium,
          userScope: scope,
        ),
      );

  group('an unscoped mount fails OBSERVABLY', () {
    testWidgets('mounting with no scope throws, and the test sees it', (
      WidgetTester tester,
    ) async {
      // ⛔ THE BAR. Without a scope the screen resolves one through
      // currentUserScope(), which reads FirebaseAuth.instance and throws with no
      // Firebase app. Because that resolution happens in `initState` and NOT
      // lazily at a store call, the throw escapes into the framework and
      // `takeException` finds it.
      //
      // ⚠️ IF THIS TEST EVER FAILS BY FINDING NULL, THE SEAM HAS GONE SILENT —
      // the scope is being resolved somewhere that swallows it, or a default is
      // being substituted. That is a REGRESSION even though every other test in
      // the suite would still be green, and it is the entire reason this file
      // exists.
      await tester.pumpWidget(host());
      expect(
        tester.takeException(),
        isNotNull,
        reason: 'an unscoped mount must fail loudly, not fall back to a guest '
            'namespace and write the wrong account key',
      );
    });

    testWidgets('the SAME mount with an explicit scope succeeds', (
      WidgetTester tester,
    ) async {
      // ⭐ THE CONTROL, AND IT IS NOT OPTIONAL. Without it the test above would
      // also pass if `GameScreen` were broken outright for some unrelated
      // reason — any throw satisfies `isNotNull`. This pins that the ONLY
      // difference is the scope.
      await tester.pumpWidget(host(scope: kTestScope));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(GameScreen), findsOneWidget);
    });
  });

  group('the scope actually separates accounts', () {
    test('two scopes do not see each other\'s saved game', () async {
      // The key shape is mechanical, but that two uids are ISOLATED is the
      // property the whole change exists for, so it is asserted rather than
      // inferred from the string.
      expect(
        SavedGameStore(kTestScope).key,
        isNot(SavedGameStore(kOtherTestScope).key),
      );
      expect(SavedGameStore(kTestScope).key, 'killer_active_game_$kTestScope');
    });

    test('two scopes keep separate statistics', () async {
      await StatsStore(kTestScope).recordGameStarted(9, Difficulty.medium);

      expect(
        (await StatsStore(kTestScope).read(9, Difficulty.medium)).gamesStarted,
        1,
      );
      expect(
        (await StatsStore(kOtherTestScope).read(9, Difficulty.medium))
            .gamesStarted,
        0,
        reason: 'a second account must not see the first account\'s stats',
      );
    });
  });
}
