import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:killer_engine/engine.dart';

// The ONE place this app talks to Firebase Analytics. Gameplay code calls the
// [analytics] global below and never imports firebase_analytics — that is the
// whole point of the indirection, and it is what CLAUDE.md's Conventions ask
// for ("keep ad and IAP code isolated behind interfaces"; same discipline).
//
// ⛔ CONSENT GATES THIS SURFACE IN EXACTLY ONE PLACE — [applyConsent].
// Do NOT gate at the event call sites: a missed one is a silent consent
// violation, and the single gate's whole value is that there is one of it.
//
// ⛔ GA4 PARAMETER TYPES: parameters must be String or num. A bool is NOT a
// legal parameter value and is silently DROPPED — so `is_replay` is sent as an
// int 1/0 rather than a bool. Anything added here obeys the same rule.
//
// ⭐ FULLY WIRED AS OF H2. This read "UNWIRED AS OF H2, DELIBERATELY" when the
// seam landed alone; H3, H4 and H5 each closed one clause of it. [applyConsent]
// is called by main() at launch and again on the ATT upgrade, by the Settings
// telemetry switch, and by the Manage-consent row; the event sites log through
// the [analytics] global it sets.
//
// ⚠️ NO ScreenViewObserver / routeObserver, unlike the port source. screen_view
// is H5b and needs more than an observer: `AuthGate` is `home:` and SWAPS
// `SelectionScreen` in rather than pushing it, so '/' names five different
// screens and the selection screen never fires didPush. Porting the observer
// without that plumbing would log the wrong thing, so neither half is here.
abstract class AnalyticsService {
  Future<void> logGameStarted({
    required Difficulty difficulty,
    required int gridSize,
  });

  Future<void> logGameCompleted({
    required Difficulty difficulty,
    required int gridSize,
    required int elapsedSeconds,
    required int hintsUsed,
    required bool isReplay,
  });

  Future<void> logGameFailed({
    required Difficulty difficulty,
    required int gridSize,
  });

  Future<void> logHintUsed({
    required Difficulty difficulty,
    required int gridSize,
    required int hintsRemaining,
  });

  /// ⚠️ ON THE INTERFACE BUT REACHED BY NOTHING UNTIL H5b — see the file
  /// header. Kept rather than dropped-and-re-added, because the observer that
  /// will call it is the deferred part, not this signature.
  Future<void> logScreenView(String screenName);
}

/// The fail-closed implementation, and the value [analytics] is SEEDED to.
///
/// ⛔ THIS IS THE DEFAULT STATE, NOT A FALLBACK. It is what runs before
/// [applyConsent] has ever been called, what runs if Firebase init
/// fails, and what runs whenever consent is not affirmatively granted. Every
/// method is a no-op and nothing throws: telemetry must never be the reason a
/// game screen breaks.
class NoopAnalyticsService implements AnalyticsService {
  const NoopAnalyticsService();

  @override
  Future<void> logGameStarted({
    required Difficulty difficulty,
    required int gridSize,
  }) async {}

  @override
  Future<void> logGameCompleted({
    required Difficulty difficulty,
    required int gridSize,
    required int elapsedSeconds,
    required int hintsUsed,
    required bool isReplay,
  }) async {}

  @override
  Future<void> logGameFailed({
    required Difficulty difficulty,
    required int gridSize,
  }) async {}

  @override
  Future<void> logHintUsed({
    required Difficulty difficulty,
    required int gridSize,
    required int hintsRemaining,
  }) async {}

  @override
  Future<void> logScreenView(String screenName) async {}
}

/// The real implementation. Every method is one `logEvent` and nothing else.
///
/// ⚠️ `difficulty.name` IS THE ENUM NAME, NOT `Difficulty.label`. The label is
/// display copy (capitalised, `difficulty_label.dart`) and belongs on screen;
/// an analytics dimension wants the stable machine name, which is what a GA4
/// report groups by and what stays put if the copy is ever reworded.
class FirebaseAnalyticsService implements AnalyticsService {
  FirebaseAnalyticsService(this._analytics);

  final FirebaseAnalytics _analytics;

  @override
  Future<void> logGameStarted({
    required Difficulty difficulty,
    required int gridSize,
  }) =>
      _analytics.logEvent(
        name: 'game_started',
        parameters: {'difficulty': difficulty.name, 'grid_size': gridSize},
      );

  @override
  Future<void> logGameCompleted({
    required Difficulty difficulty,
    required int gridSize,
    required int elapsedSeconds,
    required int hintsUsed,
    required bool isReplay,
  }) =>
      _analytics.logEvent(
        name: 'game_completed',
        parameters: {
          'difficulty': difficulty.name,
          'grid_size': gridSize,
          'elapsed_seconds': elapsedSeconds,
          'hints_used': hintsUsed,
          // ⛔ int, NEVER bool — see the GA4 note in the file header. A bool
          // here is dropped silently, so the parameter would simply vanish.
          'is_replay': isReplay ? 1 : 0,
        },
      );

  @override
  Future<void> logGameFailed({
    required Difficulty difficulty,
    required int gridSize,
  }) =>
      _analytics.logEvent(
        name: 'game_failed',
        parameters: {'difficulty': difficulty.name, 'grid_size': gridSize},
      );

  @override
  Future<void> logHintUsed({
    required Difficulty difficulty,
    required int gridSize,
    required int hintsRemaining,
  }) =>
      _analytics.logEvent(
        name: 'hint_used',
        parameters: {
          'difficulty': difficulty.name,
          'grid_size': gridSize,
          'hints_remaining': hintsRemaining,
        },
      );

  @override
  Future<void> logScreenView(String screenName) =>
      _analytics.logScreenView(screenName: screenName);
}

/// Set by [applyConsent], read by every event call site.
///
/// ⛔ SEEDED TO THE NO-OP, AND THAT SEED IS THE FAIL-CLOSED PROPERTY ITSELF.
/// Any code path that runs before consent resolves — or when Firebase failed to
/// init, so consent never resolves at all — reads a no-op and emits nothing.
///
/// A mutable top-level global, matching this app's existing convention
/// (`appWallpaperNotifier`, `authStatusNotifier`) rather than a DI framework
/// this codebase has never had.
AnalyticsService analytics = const NoopAnalyticsService();

/// Whether personalized ads may be requested — the UMP ad consent AND (on iOS)
/// ATT, from the same expression lever (d) applies.
///
/// Read by the ad layer to set `AdRequest.nonPersonalizedAds`. Written ONLY by
/// [applyConsent], so every entry point moves it in lockstep with the levers and
/// there is no second source of truth.
///
/// ⛔ DEFAULTS FALSE, AND THAT DEFAULT IS LOAD-BEARING. [applyConsent] runs only
/// from inside `main()`'s `firebaseReady` guards, so a Firebase init failure
/// means consent never resolves at all. Ads still serve in that case — they do
/// not need Firebase — and this default is what makes them serve
/// NON-personalized rather than optimistically personalized.
bool _adPersonalizationAllowed = false;
bool get adPersonalizationAllowed => _adPersonalizationAllowed;

/// The three inputs the last [applyConsent] call was given.
///
/// ⭐ THEY EXIST SO A SURFACE THAT CHANGES **ONE** CONSENT CAN RE-APPLY WITHOUT
/// RE-RESOLVING THE OTHERS, which is what keeps the single gate single. The
/// settings switch changes only the telemetry answer and must not run a UMP
/// round-trip to do it; the post-frame ATT callback changes only [attGranted]
/// and must not re-read the stored settings. Each passes the values it is not
/// changing straight back in.
///
/// ⛔ ALL THREE SEED FALSE, SO A RE-APPLY BEFORE [applyConsent] HAS EVER RUN
/// CANNOT GRANT ANYTHING by reading a stale `true`. `_lastAttGranted` seeds
/// false rather than `defaultTargetPlatform != TargetPlatform.iOS` on purpose:
/// `main()` always supplies the real value before any re-apply can happen, and
/// seeding the permissive one here would be a grant this file invented.
bool _lastTelemetryConsent = false;
bool _lastAdConsentGranted = false;
bool _lastAttGranted = false;
bool get lastTelemetryConsent => _lastTelemetryConsent;
bool get lastAdConsentGranted => _lastAdConsentGranted;
bool get lastAttGranted => _lastAttGranted;

/// Applies the two independent consents to every lever — the ONE consent
/// surface.
///
/// ⛔ TWO CONSENTS, AND NEITHER EVER WRITES THE OTHER. [telemetryConsent] is the
/// player's own *Share usage data* answer, whose SOLE writer is the settings
/// switch; it drives analytics STORAGE, both collection toggles and the
/// [analytics] global. [adConsentGranted] is what UMP resolved at launch; it
/// drives the three AD signals and nothing else. [attGranted] is Apple's
/// tracking permission and narrows the ad signals further on iOS.
///
/// ⛔ UMP MUST NEVER WRITE THE TELEMETRY FIELD, AND THAT IS A PUBLISHED
/// COMMITMENT RATHER THAN A PREFERENCE. The live policy at
/// `sudoku-b934f.web.app` states, in its Killer Sudoku fence, that analytics and
/// crash reporting are off by default, that nothing is collected unless the
/// player turns on *Share usage data* under Settings > Privacy, and that
/// "turning it off again stops collection". A UMP form asks about ADVERTISING,
/// so completing one is not a request for analytics.
///
/// ⚠️ AND THE COUPLING WOULD BREAK IN BOTH DIRECTIONS, NOT ONE. Outside the EEA
/// the UMP status is `ConsentStatus.notRequired`, NOT `obtained` — so a
/// UMP-written telemetry field would flip an opted-IN non-EEA player OFF on
/// every launch, while an EEA player who completed the ad form would be flipped
/// ON after explicitly declining. `docs/consent_layer_prediction.md`'s D6
/// predicted the coupled shape and is recorded FALSIFIED for exactly this
/// reason; it was not coded around.
///
/// ⛔ THE PORT SOURCE IS NOT A GUIDE ON THIS POINT. Splendid has no app-owned
/// telemetry switch at all — UMP is its only consent source, so one bool is
/// coherent there and is not coherent here.
///
/// ⛔ FOUR LEVERS, AND (b) IS NOT REDUNDANT WITH (a). The global swap silences
/// OUR call sites and nothing else; the native SDK auto-collects `first_open`,
/// `session_start` and `app_update` with no Dart involvement, and only
/// `setAnalyticsCollectionEnabled` stops those. Fail-closed needs (a) AND (b) —
/// dropping either leaves a hole the other cannot cover.
///
/// ⛔ LEVER (d) IS `setConsent`, AND IT RUNS **FIRST** — BEFORE BOTH COLLECTION
/// TOGGLES, NEVER APPENDED AFTER THEM. That ordering is the port source's rule
/// (setConsent -> collection toggles -> global assign) and appending would
/// invert it silently. `consent_layer_test.dart` asserts it by captured call
/// SEQUENCE, not by the lines appearing in order.
///
/// ⚠️ POLICY, UNRESOLVED AND INHERITED: gating Crashlytics (lever c) on
/// telemetry consent may be over-tight — crash telemetry can often stand on
/// legitimate interest, independently of analytics consent. Held FAIL-CLOSED,
/// matching the port source. To flip it, change the ONE crashlytics gate below
/// to `!kDebugMode` alone; because launch, the ATT upgrade and the settings
/// revoke all route through here, that single edit moves them together.
///
/// ⛔ CALL ONLY WITH FIREBASE INITIALIZED. Both `.instance` reads below throw if
/// `Firebase.initializeApp` has not completed — which is why `main()` calls this
/// only from inside its `firebaseReady` guards.
///
/// [analyticsOverride] and [crashlyticsOverride] exist ONLY so the lever
/// ORDERING is testable — no Firebase app exists under `flutter_test`, so the
/// `.instance` reads throw there and the sequence would otherwise be
/// unobservable. Production passes neither and gets the real SDKs. Same idiom,
/// and same reason, as `restoreAppearance`'s and `initTelemetry`'s `load`.
Future<void> applyConsent({
  required bool telemetryConsent,
  required bool adConsentGranted,
  required bool attGranted,
  FirebaseAnalytics? analyticsOverride,
  FirebaseCrashlytics? crashlyticsOverride,
}) async {
  final fa = analyticsOverride ?? FirebaseAnalytics.instance;
  final fc = crashlyticsOverride ?? FirebaseCrashlytics.instance;

  // Hoisted so lever (d) and [adPersonalizationAllowed] are fed by ONE
  // expression and cannot drift apart.
  final adPersonalization = adConsentGranted && attGranted;

  // Lever (d) — Google Consent Mode. FIRST, before the toggles; see the doc
  // comment. Always called, granted OR denied: a denied state sends cookieless
  // pings, which is the point. The three Web-only params
  // (functionality/personalization/security storage) are omitted — no-ops on
  // iOS and Android.
  //
  // ⛔ NOTE WHICH BOOL FEEDS WHICH KEY. `analyticsStorage` follows the TELEMETRY
  // consent; the three ad keys follow the AD consent. That split IS model (A),
  // and collapsing it back to one bool is the coupling the doc comment above
  // rules out.
  await fa.setConsent(
    analyticsStorageConsentGranted: telemetryConsent,
    adStorageConsentGranted: adConsentGranted,
    adUserDataConsentGranted: adPersonalization,
    adPersonalizationSignalsConsentGranted: adPersonalization,
  );

  // Lever (c) — Crashlytics collection. See the POLICY note above.
  await fc.setCrashlyticsCollectionEnabled(!kDebugMode && telemetryConsent);

  // Lever (b) — analytics collection. This is the one that reaches the SDK's
  // own auto-collected events; (a) below cannot.
  await fa.setAnalyticsCollectionEnabled(!kDebugMode && telemetryConsent);

  // Lever (a) — the global the event sites read.
  //
  // ⚠️ ASSIGNED AFTER THE AWAITS, AND THE RESULTING ASYMMETRY IS DELIBERATE
  // RATHER THAN AN OVERSIGHT: at LAUNCH a throw above leaves the global at its
  // fail-closed seed, which is correct; on a REVOKE a throw above leaves it
  // STALE at the previous value. The port source carries the identical
  // asymmetry, and reordering to fix the revoke case would break the launch
  // case instead.
  analytics = telemetryConsent
      ? FirebaseAnalyticsService(fa)
      : const NoopAnalyticsService();

  // The retained inputs — see their declarations. Written here so a throw above
  // leaves them at the PREVIOUS applied values rather than at inputs that never
  // took effect.
  _lastTelemetryConsent = telemetryConsent;
  _lastAdConsentGranted = adConsentGranted;
  _lastAttGranted = attGranted;

  // ⛔ LAST, AFTER THE GLOBAL — the ordering rule's closing clause. The ad layer
  // reads [adPersonalizationAllowed], and it inherits lever (a)'s last-write
  // property exactly: fail-closed at launch, stale on a revoke that throws.
  _adPersonalizationAllowed = adPersonalization;
}
