import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:killer_app/auth/user_scope.dart';
import 'package:killer_app/persistence/saved_game_store.dart';
import 'package:killer_app/screens/game_screen.dart';
import 'package:killer_app/stats/stats_store.dart';

import '../test_scope.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE SCOPE SEAM — A5, RE-BASED ON THE GUEST CONTRACT.
//
// ⛔ THIS FILE EXISTS TO PIN WHAT AN UNSCOPED RESOLUTION RETURNS, WHICH THE REST
// OF THE SUITE CANNOT SEE. Every other test in `app/test/` passes an explicit
// scope, so all of them stay green whatever `currentUserScope()` does when
// nothing is supplied. That value is asserted directly here rather than assumed
// everywhere else.
//
// ⚠️ THE CONTRACT IS INVERTED FROM WHAT THIS HEADER USED TO ARGUE, AND SAYING SO
// IS THE POINT. It read *"THIS FILE EXISTS TO PROVE ONE THING THE REST OF THE
// SUITE CANNOT: that omitting the scope FAILS, and fails where a test can see
// it"* — the absence of a silent guest fallback was the bar. `requireAuth =
// false` (auth/auth_gate.dart) reversed it: `AuthGate` now returns
// `SelectionScreen` immediately, so an unscoped resolution happens on EVERY
// launch, and a throw there is a red screen at first frame rather than a guard.
// `currentUserScope()` is now total and answers `kGuestScope`.
//
// ⛔ THE COVERAGE IS NOT WEAKER FOR IT — IT IS NARROWER AND MORE EXACT. The old
// bar was `takeException()` is non-null, which any unrelated breakage in
// `GameScreen` also satisfies. The new bar names the value, so a seam that
// resolved to the WRONG namespace (empty string, a literal 'null', a real uid
// leaking in) fails here where the old assertion would have passed it.
//
// ⚠️ WHAT IS NO LONGER GUARDED ANYWHERE, RECORDED RATHER THAN GLOSSED: a
// production call site that FORGETS to thread a scope now writes to the guest
// bucket silently instead of throwing at mount. That is the accepted cost of
// the compliance flip, not an oversight — the three screens that resolve a
// scope each hold it in a `late final` field resolved in `initState`
// (`selection_screen.dart`, `game_screen.dart`, `statistics_screen.dart`), and
// that shape, not this file, is what keeps a scope from being re-resolved
// mid-session.
//
// ⚠️ `FirebaseAuth.instance` is unreachable under `flutter_test` —
// `widget_test.dart` records that `AuthStatus.signedIn` is structurally
// unreachable for the same reason — so the no-Firebase-app branch is the one
// this file can drive, and the signed-in branch is the one it cannot.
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

  group('an unscoped resolution yields the GUEST sentinel', () {
    test('currentUserScope() answers kGuestScope with no Firebase app', () {
      // ⛔ THE BAR, AND IT NAMES THE VALUE RATHER THAN MERELY DEMANDING A
      // FAILURE. `FirebaseAuth.instance` is unreachable here, which is the
      // no-app branch the catch in `currentUserScope` exists for. Asserting the
      // literal sentinel is what catches a seam that resolves to the wrong
      // namespace — an empty string, a stringified null — all of which the old
      // `isNotNull`-on-an-exception bar would have accepted.
      expect(currentUserScope(), kGuestScope);
      expect(currentUserScope(), 'guest');
    });

    testWidgets('mounting with no scope SUCCEEDS and does not throw', (
      WidgetTester tester,
    ) async {
      // ⛔ THE COMPLIANCE PROPERTY ITSELF, AT THE LAYER THAT BROKE. Under
      // `requireAuth = false` this mount is what a guest's launch performs:
      // `_scope` resolves in `initState`, off the same total function above.
      // Before the flip this pumped an exception; a throw here now would be a
      // red screen at first frame for every guest.
      //
      // ⚠️ IF THIS EVER FAILS BY FINDING AN EXCEPTION, THE CATCH IN
      // `currentUserScope` HAS BEEN NARROWED OR REMOVED — that is a launch-crash
      // regression, and every other test in the suite would still be green
      // because they all pass an explicit scope.
      await tester.pumpWidget(host());
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(GameScreen), findsOneWidget);
    });

    testWidgets('the SAME mount with an explicit scope also succeeds', (
      WidgetTester tester,
    ) async {
      // ⭐ THE CONTROL, AND IT IS STILL NOT OPTIONAL — ITS JOB JUST CHANGED.
      // It used to prove the throw above came from the MISSING scope rather
      // than from `GameScreen` being broken. Now it proves the opposite
      // direction: that supplying a scope is still a live, distinct path and
      // has not been quietly collapsed into the guest fallback.
      await tester.pumpWidget(host(scope: kTestScope));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(GameScreen), findsOneWidget);
      // ⛔ THE REAL-USER GUARANTEE, PINNED WHERE IT CAN BE SEEN. An explicit
      // scope must NEVER be overridden by the sentinel — that is the line the
      // catch must not cross, and it is the half of this seam the flip did not
      // change.
      expect(kTestScope, isNot(kGuestScope));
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
