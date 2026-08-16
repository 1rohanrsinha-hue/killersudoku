// THE WORDMARK FACE — that the three display strings actually ask for Fraunces.
//
// ⛔ THIS EXISTS TO CATCH A SILENT FALLBACK, WHICH IS THE ONLY WAY THIS FEATURE
// CAN FAIL. `fontFamily: 'Fraunces'` with the TTF missing from `pubspec.yaml`
// renders in the system font with NO error, no warning and no visual cue in a
// test — the screen just looks like it did before. Asserting the resolved
// `style.fontFamily` is what makes the wiring checkable at all.
//
// ⚠️ IT PINS THE REQUEST, NOT THE RENDERED GLYPHS, AND THE DISTINCTION IS REAL.
// `flutter test` does NOT load fonts declared in `pubspec.yaml` — it substitutes
// a fallback whose every glyph is a square of the font size (measured: 'Killer
// Sudoku' at 28pt comes back exactly 13 x 28 = 364.0, and a Fraunces-vs-default
// width ratio of exactly 1.000). So no widget test in this suite can prove the
// TTF is bundled correctly; only a device or simulator run can. **What this file
// proves is that every wordmark asks for the family** — the half that rots when
// someone edits a TextStyle. The other half is the asset declaration, and its
// check is `flutter pub get` plus the on-device look.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/app_identity.dart';
import 'package:killer_app/auth/welcome_screen.dart';
import 'package:killer_app/screens/selection_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_scope.dart';

/// The family every display string in this app is expected to set.
const kWordmarkFamily = 'Fraunces';

/// The resolved style of the `Text` carrying [text].
TextStyle styleOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('⭐ the selection wordmark asks for Fraunces', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: SelectionScreen(userScope: kTestScope),
    ));
    await tester.pump();

    final style = styleOf(tester, kAppDisplayName);
    expect(style.fontFamily, kWordmarkFamily);
    // ⚠️ THE OTHER FIELDS ARE ASSERTED TOO, because P5's whole instruction was
    // "add the family, change nothing else" — a size or weight that drifted
    // here would be an unreviewed visual change riding a font commit.
    expect(style.fontSize, 28);
    expect(style.fontWeight, FontWeight.w700);
  });

  testWidgets('⭐ the welcome greeting asks for Fraunces', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: WelcomeScreen(returning: false, onMinimumHoldElapsed: () {}),
    ));
    await tester.pump();

    // ⚠️ THE GREETING, NOT THE WORDMARK — this screen never renders the app
    // name. It carries the face for consistency with the login screen that
    // pushes it; see this file's and that screen's headers.
    final style = styleOf(tester, kWelcomeGeneric);
    expect(style.fontFamily, kWordmarkFamily);
    expect(style.fontSize, 32);
    expect(style.fontWeight, FontWeight.w700);
    expect(style.letterSpacing, 1);
  });
}
