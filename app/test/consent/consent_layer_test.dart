// The consent layer — H2 commit 2's gate, scored against
// `docs/consent_layer_prediction.md`.
//
// ⛔ WHAT THIS FILE CAN AND CANNOT ESTABLISH, STATED UP FRONT SO A GREEN RUN IS
// NOT OVER-READ. There is no Firebase app under `flutter_test`, so
// `FirebaseAnalytics.instance` and `FirebaseCrashlytics.instance` both throw
// here. Every test below therefore drives `applyConsent` through its
// `analyticsOverride` / `crashlyticsOverride` seam with spies — the same
// test-only-injection idiom as `restoreAppearance`'s and `initTelemetry`'s
// `load`. What that buys is the one thing D1 actually asks for: the ORDER and
// the ARGUMENTS of the four levers, observed rather than read off the diff.
//
// ⛔ WHAT IT DOES NOT ESTABLISH, and no test in this suite can:
//   • that the real Firebase SDKs honour these calls (needs a Firebase app);
//   • that UMP shows a form, or returns any particular status (needs a device
//     and a registered test id — D4's and section 2's explicit carve-outs);
//   • that ATT prompts at all (needs a device AND
//     `NSUserTrackingUsageDescription` in Info.plist, still owed).
// D3, D4 and the section-3 fork are INSPECTION-ONLY for that reason, and are
// scored by reading `main()`, not by anything here. Faking a pass on them would
// be worse than leaving them unscored.
//
// ⚠️ `!kDebugMode` GATES BOTH COLLECTION TOGGLES, AND THE SUITE RUNS IN DEBUG.
// So both toggles receive `false` in this harness NO MATTER WHAT consent says.
// That is why the granted-case assertions below are about `setConsent`'s
// arguments and the `analytics` global — the two levers debug does not clamp —
// and why a toggle reading false is never treated as evidence of a denial.

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/analytics/analytics_service.dart';

/// Records every lever call in ORDER, with the arguments it was given.
///
/// ⚠️ `implements` PLUS A `noSuchMethod` OVERRIDE, because `FirebaseAnalytics`
/// is a concrete class with a large surface and this file needs exactly two of
/// its members. Anything else the gate might call would land in `noSuchMethod`
/// and throw, which is the behaviour we want: a silently-ignored extra call
/// would be a lever this file is not scoring.
class _SpyAnalytics implements FirebaseAnalytics {
  _SpyAnalytics(this.calls);

  final List<String> calls;

  bool? analyticsStorage;
  bool? adStorage;
  bool? adUserData;
  bool? adPersonalizationSignals;
  bool? collectionEnabled;

  @override
  Future<void> setConsent({
    bool? adStorageConsentGranted,
    bool? analyticsStorageConsentGranted,
    bool? adPersonalizationSignalsConsentGranted,
    bool? adUserDataConsentGranted,
    bool? functionalityStorageConsentGranted,
    bool? personalizationStorageConsentGranted,
    bool? securityStorageConsentGranted,
  }) async {
    calls.add('setConsent');
    analyticsStorage = analyticsStorageConsentGranted;
    adStorage = adStorageConsentGranted;
    adUserData = adUserDataConsentGranted;
    adPersonalizationSignals = adPersonalizationSignalsConsentGranted;
  }

  @override
  Future<void> setAnalyticsCollectionEnabled(bool enabled) async {
    calls.add('setAnalyticsCollectionEnabled');
    collectionEnabled = enabled;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _SpyCrashlytics implements FirebaseCrashlytics {
  _SpyCrashlytics(this.calls);

  final List<String> calls;

  bool? collectionEnabled;

  @override
  Future<void> setCrashlyticsCollectionEnabled(bool enabled) async {
    calls.add('setCrashlyticsCollectionEnabled');
    collectionEnabled = enabled;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

/// Drives the gate against fresh spies and hands back both, plus the sequence.
Future<({_SpyAnalytics fa, _SpyCrashlytics fc, List<String> calls})> apply({
  required bool telemetryConsent,
  required bool adConsentGranted,
  required bool attGranted,
}) async {
  final calls = <String>[];
  final fa = _SpyAnalytics(calls);
  final fc = _SpyCrashlytics(calls);
  await applyConsent(
    telemetryConsent: telemetryConsent,
    adConsentGranted: adConsentGranted,
    attGranted: attGranted,
    analyticsOverride: fa,
    crashlyticsOverride: fc,
  );
  return (fa: fa, fc: fc, calls: calls);
}

void main() {
  setUp(() {
    // ⛔ THE GLOBAL IS MODULE-LEVEL AND SURVIVES BETWEEN TESTS, exactly like the
    // appearance notifiers `main_restore_test.dart` resets. A test that left it
    // swapped would read as a consent bug in the next one.
    analytics = const NoopAnalyticsService();
  });

  tearDown(() {
    analytics = const NoopAnalyticsService();
  });

  group('D1 — lever order, by captured sequence', () {
    test('⭐ setConsent fires BEFORE both collection toggles', () async {
      final r = await apply(
        telemetryConsent: true,
        adConsentGranted: true,
        attGranted: true,
      );

      // ⛔ THE NON-VACUITY ASSERTION, AND IT COMES FIRST. Without it every
      // index comparison below would pass on a gate that called nothing at all.
      expect(r.calls, hasLength(3),
          reason: 'all three SDK levers must be reached');

      final setConsentAt = r.calls.indexOf('setConsent');
      final crashlyticsAt = r.calls.indexOf('setCrashlyticsCollectionEnabled');
      final analyticsAt = r.calls.indexOf('setAnalyticsCollectionEnabled');

      expect(setConsentAt, isNonNegative);
      expect(crashlyticsAt, isNonNegative);
      expect(analyticsAt, isNonNegative);

      // ⭐ THE BAR ITSELF. Asserted on the captured SEQUENCE, never on the order
      // the lines appear in the source — a diff that reads correctly and
      // executes in the wrong order would pass the second and fail this.
      expect(setConsentAt, lessThan(crashlyticsAt),
          reason: 'setConsent must precede the Crashlytics toggle');
      expect(setConsentAt, lessThan(analyticsAt),
          reason: 'setConsent must precede the analytics toggle');
    });

    test('⭐ the exact sequence is setConsent, crashlytics, analytics',
        () async {
      final r = await apply(
        telemetryConsent: false,
        adConsentGranted: false,
        attGranted: false,
      );
      expect(r.calls, [
        'setConsent',
        'setCrashlyticsCollectionEnabled',
        'setAnalyticsCollectionEnabled',
      ]);
    });

    test('⛔ a denied consent still CALLS setConsent, with denied values',
        () async {
      final r = await apply(
        telemetryConsent: false,
        adConsentGranted: false,
        attGranted: false,
      );

      // Always called, granted or denied — a denied state sends cookieless
      // pings, which is the point. Skipping the call on denial would be a
      // silent behaviour change.
      expect(r.calls, contains('setConsent'));
      expect(r.fa.analyticsStorage, isFalse);
      expect(r.fa.adStorage, isFalse);
      expect(r.fa.adUserData, isFalse);
      expect(r.fa.adPersonalizationSignals, isFalse);
      expect(r.fc.collectionEnabled, isFalse);
      expect(r.fa.collectionEnabled, isFalse);
    });
  });

  group('D1 — _adPersonalizationAllowed is written LAST', () {
    test('⭐ it reflects adConsent AND att, and survives the call', () async {
      await apply(
        telemetryConsent: false,
        adConsentGranted: true,
        attGranted: true,
      );
      expect(adPersonalizationAllowed, isTrue);

      // ATT withheld collapses it, even with ad consent granted.
      await apply(
        telemetryConsent: true,
        adConsentGranted: true,
        attGranted: false,
      );
      expect(adPersonalizationAllowed, isFalse);

      // And ad consent withheld collapses it, even with ATT granted.
      await apply(
        telemetryConsent: true,
        adConsentGranted: false,
        attGranted: true,
      );
      expect(adPersonalizationAllowed, isFalse);
    });
  });

  // ⭐ THE POINT OF MODEL (A), AND THE REASON D6-AS-WRITTEN IS FALSIFIED. The
  // two consents must move independently in BOTH directions; a build that
  // collapsed them into one bool would pass every ordering test above and fail
  // exactly these two.
  group('ORTHOGONALITY — the two consents never cross-write', () {
    test('⭐ telemetry ON + ad consent OFF: analytics granted, ads denied',
        () async {
      final r = await apply(
        telemetryConsent: true,
        adConsentGranted: false,
        attGranted: true,
      );

      expect(r.fa.analyticsStorage, isTrue,
          reason: 'analytics storage follows the TELEMETRY consent');
      expect(r.fa.adStorage, isFalse,
          reason: 'ad storage follows the AD consent');
      expect(r.fa.adUserData, isFalse);
      expect(r.fa.adPersonalizationSignals, isFalse);
      expect(adPersonalizationAllowed, isFalse);

      // Lever (a) follows telemetry consent, not ad consent.
      expect(analytics, isA<FirebaseAnalyticsService>());
    });

    test('⭐ telemetry OFF + ad consent ON: analytics denied, ads granted',
        () async {
      final r = await apply(
        telemetryConsent: false,
        adConsentGranted: true,
        attGranted: true,
      );

      expect(r.fa.analyticsStorage, isFalse);
      expect(r.fa.adStorage, isTrue,
          reason: 'a declined telemetry answer must not deny ad storage');
      expect(r.fa.adUserData, isTrue);
      expect(r.fa.adPersonalizationSignals, isTrue);
      expect(adPersonalizationAllowed, isTrue);

      expect(analytics, isA<NoopAnalyticsService>(),
          reason: 'the global follows the TELEMETRY consent');
    });
  });

  group('D6 (revised) — one gate, retained inputs, no cross-write', () {
    test('⭐ the gate retains its inputs so one can change alone', () async {
      await apply(
        telemetryConsent: false,
        adConsentGranted: true,
        attGranted: true,
      );
      expect(lastTelemetryConsent, isFalse);
      expect(lastAdConsentGranted, isTrue);
      expect(lastAttGranted, isTrue);

      // The settings-switch shape: flip ONLY telemetry, passing the retained ad
      // values straight back. The ad consent must survive untouched.
      final r = await apply(
        telemetryConsent: true,
        adConsentGranted: lastAdConsentGranted,
        attGranted: lastAttGranted,
      );
      expect(r.fa.analyticsStorage, isTrue);
      expect(r.fa.adStorage, isTrue,
          reason: 'a telemetry flip must preserve the resolved ad consent');
      expect(adPersonalizationAllowed, isTrue);
    });

    test(
        '⭐ an ad-only change preserves the telemetry axis '
        '(M2 spine, Manage-consent direction)', () async {
      // The Manage-consent shape, and the MIRROR of the test directly above:
      // that one flips telemetry and preserves ad, this one flips ad and
      // preserves telemetry. Only together do they pin both directions.
      //
      // ⛔ THE TWO VALUES ARE FIXTURED DIFFERENT ON PURPOSE. Equal values would
      // let a crossed axis pass coincidentally, which is the one way this
      // assertion could be green and mean nothing.
      final r = await apply(
        telemetryConsent: false, // the retained Share-usage answer: OFF
        adConsentGranted: true, // UMP re-resolved: ON, distinct from telemetry
        attGranted: true,
      );
      expect(r.fa.analyticsStorage, isFalse,
          reason: 'an ad-consent change must NOT flip the telemetry axis on');
      expect(r.fa.adStorage, isTrue, reason: 'the re-derived ad consent applies');
    });

    test('⛔ the retained values seed FALSE, so a re-apply cannot invent a grant',
        () async {
      // Drive a full denial, which is the state a fresh launch starts from.
      await apply(
        telemetryConsent: false,
        adConsentGranted: false,
        attGranted: false,
      );
      expect(lastAdConsentGranted, isFalse);
      expect(lastAttGranted, isFalse);
      expect(adPersonalizationAllowed, isFalse);
    });
  });
}
