// The pre-`runApp` telemetry init — H4's half of `main()`.
//
// ⛔ THESE TEST `initTelemetry` DIRECTLY, NEVER `main()`, for the reason
// `main_restore_test.dart` gives about its own subject: `widget_test.dart`
// pumps `SudokuApp` and never calls `main()`, so nothing in the suite can reach
// a `main()` body. That is why the block is an extracted top-level function.
//
// ⛔ WHAT THIS FILE CAN AND CANNOT ESTABLISH, STATED UP FRONT SO A GREEN RUN IS
// NOT OVER-READ. No Firebase app exists under `flutter_test`, so `applyConsent`
// ALWAYS throws here, at its first `.instance` read — `initTelemetry` passes no
// override, unlike `consent_layer_test.dart`, which is what makes THAT file able
// to observe the levers and this one not.
// Every test below therefore exercises a FAILING telemetry path. What they pin
// is the property that actually matters at launch: **the block is reached, it
// never propagates, and it never turns telemetry on.** They pin NOTHING about
// telemetry working when consent is granted — that needs a real Firebase app
// and is owed to the post-H5 device session.
//
// ⚠️ SO THE NON-VACUITY CHECK IS "WAS THE BLOCK REACHED", NOT "DID IT
// SUCCEED". `analytics` staying a no-op would pass just as well if
// `initTelemetry` returned immediately and did nothing at all, which is exactly
// the regression a `firebaseReady` guard or an early return could introduce.
// Each test therefore asserts the injected `load` was CALLED before asserting
// anything about the outcome.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/analytics/analytics_service.dart';
import 'package:killer_app/main.dart';
import 'package:killer_app/settings/game_settings_store.dart';

void main() {
  setUp(() {
    // ⛔ THE GLOBAL IS MODULE-LEVEL AND SURVIVES BETWEEN TESTS, exactly like the
    // appearance notifiers `main_restore_test.dart` resets. A test that left it
    // swapped would read as a telemetry bug in the next one.
    analytics = const NoopAnalyticsService();
  });

  tearDown(() {
    analytics = const NoopAnalyticsService();
  });

  group('T1 — the block is REACHED, and it is fail-closed', () {
    test('⭐ a stored TRUE still leaves telemetry OFF, and nothing escapes',
        () async {
      // The seed, asserted as a precondition so "still a no-op" below is
      // measured against a known start rather than assumed.
      expect(analytics, isA<NoopAnalyticsService>());

      var loadCalled = false;
      await initTelemetry(
        adConsentGranted: false,
        attGranted: false,
        load: () async {
          loadCalled = true;
          return const GameSettings(telemetryConsent: true);
        },
      );

      // ⛔ THE NON-VACUITY ASSERTION, AND IT COMES FIRST. Without it, every
      // other expectation in this file would pass on an `initTelemetry` that
      // returned immediately without doing anything.
      expect(loadCalled, isTrue,
          reason: 'the block must reach the stored-flag read');

      // ⚠️ CONSENT WAS TRUE AND TELEMETRY IS STILL OFF — because
      // `applyTelemetryConsent` threw on `FirebaseCrashlytics.instance` with no
      // Firebase app. That is the FAIL-CLOSED direction, and it is the only
      // direction this harness can observe. A device with a real Firebase app
      // would swap the global here; nothing in this suite proves that.
      expect(analytics, isA<NoopAnalyticsService>());
    });
  });

  group('T2 — when the store throws', () {
    test('⛔ it does not propagate, and telemetry stays off', () async {
      var loadCalled = false;
      await initTelemetry(
        adConsentGranted: false,
        attGranted: false,
        load: () async {
          loadCalled = true;
          throw StateError('the store is broken');
        },
      );

      expect(loadCalled, isTrue);
      expect(analytics, isA<NoopAnalyticsService>());
    });
  });

  // ⛔ THE HALF A `catch` CANNOT COVER, and the reason the prefs read is bounded
  // at all: a wedged `getInstance()` neither resolves nor throws
  // (SELECTION_SCREEN_DESIGN.md §12 item 10, measured). A `Completer` never
  // completed is that condition, deterministically.
  //
  // ⚠️ `testWidgets`, NOT `test`, because the elapsed time has to be FAKE — the
  // bound is 2 real seconds and no suite should wait them. Same reason R3 in
  // `main_restore_test.dart` is a widget test.
  group('T3 — when the store never answers', () {
    testWidgets('⛔ the bound fires, the call returns, telemetry stays off',
        (tester) async {
      final never = Completer<GameSettings>();
      var loadCalled = false;

      final pending = initTelemetry(
        adConsentGranted: false,
        attGranted: false,
        load: () {
          loadCalled = true;
          return never.future;
        },
      );

      // ⛔ A ZERO PUMP IS REQUIRED BEFORE THIS ASSERTION, AND THE REASON IS
      // WORTH KEEPING: `initTelemetry` suspends at its FIRST `await`
      // (`initCrashReporting`) before it ever reaches the stored-flag read, so
      // synchronously after the call `loadCalled` is still false. Asserting it
      // there fails on the harness's scheduling, not on the production path —
      // which is exactly what this test did on its first run.
      await tester.pump(Duration.zero);
      expect(loadCalled, isTrue,
          reason: 'the read is entered before the bound can elapse');

      await tester.pump(kAppearanceRestoreTimeout + const Duration(seconds: 1));
      // ⭐ THAT THIS AWAIT COMPLETES AT ALL IS THE ASSERTION. Without the bound
      // the future never resolves and the test times out rather than failing on
      // an expectation — a hang, which is precisely the launch hazard.
      await pending;

      expect(analytics, isA<NoopAnalyticsService>());
    });
  });
}
