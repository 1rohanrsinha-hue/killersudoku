// THE LOGIN SCREEN'S SUCCESS EXIT — the seam a pushed LoginScreen needs.
//
// ⛔ WHAT THIS FILE CAN AND CANNOT REACH, STATED UP FRONT BECAUSE THE GAP IS
// STRUCTURAL RATHER THAN AN OMISSION. `_submit` calls `AuthService().signIn`,
// which reaches `FirebaseAuth.instance` — unreachable under `flutter_test`, the
// same fact `widget_test.dart` and `user_scope.dart` both record. So NO TEST
// HERE CAN DRIVE A SUCCESSFUL SIGN-IN, and the line that actually invokes the
// callback is verified by inspection only.
//
// ⭐ WHAT IS TESTABLE IS THE WIRING, AND IT IS THE HALF THAT SILENTLY BREAKS:
// that the parameter defaults to null (so the AuthGate root usage is
// unchanged), and that the feature-gate prompt pushes a LoginScreen carrying a
// NON-null callback. A prompt that pushed a bare `LoginScreen()` would look
// completely correct — the form renders, sign-in works — and would strand the
// user on the login screen afterwards, which is exactly the bug the callback
// exists to prevent.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/auth/feature_gate.dart';
import 'package:killer_app/auth/login_screen.dart';

void main() {
  tearDown(() {
    debugFeatureAccessOverride = null;
  });

  group('L1 — the callback defaults to null', () {
    testWidgets('⭐ a bare LoginScreen carries no callback', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
      await tester.pumpAndSettle();

      final screen = tester.widget<LoginScreen>(find.byType(LoginScreen));
      // ⛔ THE ROOT USAGE'S GUARANTEE. `AuthGate` builds `const LoginScreen()`,
      // and null must mean "behave exactly as before the callback existed" —
      // no pop, no call. That path is currently unreachable in production
      // (`requireAuth` is false) but is kept working so flipping it back stays
      // a one-line change.
      expect(screen.onSignedIn, isNull);
    });

    testWidgets('⛔ and supplying one does not change what renders',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: LoginScreen(onSignedIn: () {})),
      );
      await tester.pumpAndSettle();

      // The form is the form either way — the callback is an exit, not a mode.
      expect(find.text('Email'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Sign In'), findsOneWidget);
    });

    testWidgets('⛔ the callback is NOT invoked merely by mounting',
        (tester) async {
      var called = false;
      await tester.pumpWidget(
        MaterialApp(home: LoginScreen(onSignedIn: () => called = true)),
      );
      await tester.pumpAndSettle();

      // ⚠️ A LOW BAR, AND WORTH HAVING ANYWAY: the callback fires on auth
      // success, so anything that fires it at mount would sign nobody in and
      // dismiss the screen instantly.
      expect(called, isFalse);
    });
  });

  group('L2 — the gate prompt pushes a login screen that can RETURN', () {
    testWidgets('⭐ the pushed LoginScreen carries a non-null callback',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => promptForFeatureAccess(
                    context,
                    access: FeatureAccess.guest,
                    featureLabel: 'wallpapers',
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget,
          reason: 'the prompt must actually reach the login form');
      final pushed = tester.widget<LoginScreen>(find.byType(LoginScreen));
      // ⛔ THE ASSERTION THIS FILE EXISTS FOR. Without the callback the user
      // signs in and stays on the login screen forever, because `requireAuth =
      // false` means no `AuthGate` swaps underneath it.
      expect(pushed.onSignedIn, isNotNull,
          reason: 'a pushed LoginScreen with no exit strands the user after a '
              'successful sign-in');
    });

    testWidgets('⛔ and "Not now" closes the prompt without pushing anything',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => promptForFeatureAccess(
                    context,
                    access: FeatureAccess.guest,
                    featureLabel: 'wallpapers',
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      // ⭐ THE PROMPT IS A PROMPT, NOT A WALL — the whole compliance posture in
      // one assertion. Declining must return the player to what they were
      // doing, with nothing pushed and nothing blocked.
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.text('Not now'), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  });
}
