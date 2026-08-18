import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:killer_engine/engine.dart';

// The ONE place this app talks to Firebase Analytics. Gameplay code calls the
// [analytics] global below and never imports firebase_analytics — that is the
// whole point of the indirection, and it is what CLAUDE.md's Conventions ask
// for ("keep ad and IAP code isolated behind interfaces"; same discipline).
//
// ⛔ CONSENT GATES THIS SURFACE IN EXACTLY ONE PLACE — [applyTelemetryConsent].
// Do NOT gate at the event call sites: a missed one is a silent consent
// violation, and the single gate's whole value is that there is one of it.
//
// ⛔ GA4 PARAMETER TYPES: parameters must be String or num. A bool is NOT a
// legal parameter value and is silently DROPPED — so `is_replay` is sent as an
// int 1/0 rather than a bool. Anything added here obeys the same rule.
//
// ⚠️ UNWIRED AS OF H2, DELIBERATELY, AND THAT IS THE WHOLE SCOPE OF THIS
// COMMIT. Nothing calls [applyTelemetryConsent] and nothing calls a log method:
// main.dart is untouched (H4), the event sites are H5, the Settings consent row
// is H3. What lands here is the seam existing and LINKING.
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
/// [applyTelemetryConsent] has ever been called, what runs if Firebase init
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

/// Set by [applyTelemetryConsent], read by every event call site.
///
/// ⛔ SEEDED TO THE NO-OP, AND THAT SEED IS THE FAIL-CLOSED PROPERTY ITSELF.
/// Any code path that runs before consent resolves — or when Firebase failed to
/// init, so consent never resolves at all — reads a no-op and emits nothing.
///
/// A mutable top-level global, matching this app's existing convention
/// (`appWallpaperNotifier`, `authStatusNotifier`) rather than a DI framework
/// this codebase has never had.
AnalyticsService analytics = const NoopAnalyticsService();

/// Applies [granted] to every telemetry lever — the ONE consent surface.
///
/// ⛔ THREE LEVERS THIS RUNG, AND (b) IS NOT REDUNDANT WITH (a). The global swap
/// silences OUR call sites and nothing else; the native SDK auto-collects
/// `first_open`, `session_start` and `app_update` with no Dart involvement, and
/// only `setAnalyticsCollectionEnabled` stops those. Fail-closed therefore needs
/// (a) AND (b) — dropping either leaves a hole that the other cannot cover.
///
/// ⛔ LEVER (d) IS DEFERRED TO THE AdMob/UMP RUNG, and its INSERTION POINT is
/// marked in the body rather than left to be guessed. It is `setConsent` (Google
/// Consent Mode) plus the `adPersonalizationAllowed` value the ad layer reads,
/// and it needs `attGranted` from ATT — `app_tracking_transparency`, which is
/// not a Killer dependency. ⚠️ WHEN IT LANDS IT INSERTS **BEFORE** THE
/// COLLECTION TOGGLES, NEVER APPENDED: the port source's ordering rule is
/// setConsent -> collection toggles -> global assign, and appending it would
/// invert that silently.
///
/// ⛔ AND IT GROWS THIS FUNCTION RATHER THAN ADDING A SECOND ONE. When UMP
/// lands it becomes the AUTHORITY feeding [granted] and this gains `attGranted`;
/// a UMP-specific consent path beside this one is exactly the split brain the
/// single surface exists to prevent.
///
/// ⚠️ POLICY, UNRESOLVED AND INHERITED: gating Crashlytics (lever c) on the same
/// consent may be over-tight — crash telemetry can often stand on legitimate
/// interest, independently of analytics consent. Held FAIL-CLOSED, matching the
/// port source. To flip it, change the ONE crashlytics gate below to
/// `!kDebugMode` alone; because launch and revoke both route through here, that
/// single edit moves both together.
///
/// ⛔ CALL ONLY WITH FIREBASE INITIALIZED. Both `.instance` reads below throw if
/// `Firebase.initializeApp` has not completed — which is why H4 calls this from
/// inside main()'s `if (firebaseReady)` block and nowhere above it.
Future<void> applyTelemetryConsent(bool granted) async {
  final fa = FirebaseAnalytics.instance;

  // ── LEVER (d) GOES HERE ────────────────────────────────────────────────────
  // `await fa.setConsent(...)` plus the ad-personalization value, when the
  // AdMob/UMP rung lands. BEFORE the two toggles below, not after — see the doc
  // comment. Nothing is stubbed here on purpose: an empty call with invented
  // arguments would look wired while signalling the wrong thing.

  // Lever (c) — Crashlytics collection. See the POLICY note above.
  await FirebaseCrashlytics.instance
      .setCrashlyticsCollectionEnabled(!kDebugMode && granted);

  // Lever (b) — analytics collection. This is the one that reaches the SDK's
  // own auto-collected events; (a) below cannot.
  await fa.setAnalyticsCollectionEnabled(!kDebugMode && granted);

  // Lever (a) — the global the event sites read.
  //
  // ⚠️ ASSIGNED LAST, AND THE RESULTING ASYMMETRY IS DELIBERATE RATHER THAN AN
  // OVERSIGHT: at LAUNCH a throw above leaves the global at its fail-closed
  // seed, which is correct; on a REVOKE a throw above leaves it STALE at the
  // previous value. The port source carries the identical asymmetry, and
  // reordering to fix the revoke case would break the launch case instead.
  analytics =
      granted ? FirebaseAnalyticsService(fa) : const NoopAnalyticsService();
}
