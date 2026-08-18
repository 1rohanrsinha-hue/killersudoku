import 'package:firebase_crashlytics/firebase_crashlytics.dart';
// Provides FlutterError AND re-exports PlatformDispatcher from dart:ui — a
// separate dart:ui import here would be dead (unnecessary_import).
import 'package:flutter/foundation.dart';

// HANDLER WIRING ONLY. The collection ON/OFF flag
// (setCrashlyticsCollectionEnabled) lives in `applyTelemetryConsent`
// (analytics_service.dart) as lever (c), consent-gated — so a Settings consent
// revoke flips Crashlytics off LIVE this session, symmetric with analytics, and
// this function never touches the flag at all.
//
// ⛔ HANDLERS INSTALL ONLY WHEN !kDebugMode, FOR TWO REASONS, AND THE SECOND IS
// PLATFORM-SPECIFIC RATHER THAN STYLISTIC:
//
// 1. Debug keeps Flutter's normal red-screen / console error behaviour
//    untouched; installing FlutterError.onError would REPLACE it. (Debug also
//    runs against the REAL Firebase project's native config — the emulator
//    attach in main() reroutes only Auth and Firestore — so recording there
//    would drown real-user crashes. The collection flag, false in debug via
//    lever (c), is the belt to this braces.)
// 2. It makes the known iOS 26 physical-device DEBUG crash at Firebase init a
//    non-event BY CONSTRUCTION. That is a Flutter/Dart-VM JIT bug and NOT our
//    code — the same bug CLAUDE.md's device-verification rule already routes
//    around by testing on device in PROFILE mode rather than debug.
//
// ⚠️ BECAUSE THE GATE HERE IS !kDebugMode AND NOT CONSENT, profile and release
// always have handlers UP — so a Settings re-GRANT starts recording immediately
// with no relaunch gap. Lever (c)'s flag is the single gate on whether a live
// error is actually recorded.
//
// ⛔ iOS NATIVE CRASH FRAMES ARE UNSYMBOLICATED, AND THAT IS A CHOSEN POSITION
// RATHER THAN AN OVERSIGHT — option (1) of three, matching the port source,
// which sits at option (1) as well. There is no answer to inherit here.
// Crashlytics' dSYM-upload build phase lives in project.pbxproj, which is
// PERMANENTLY UNSTAGED in this repo (CLAUDE.md's git rule), so it was
// deliberately not added. ⚠️ DART errors — both handlers below — carry Dart
// stack traces and are entirely unaffected; only NATIVE iOS frames lose their
// symbols. The three options, to be decided BEFORE submission and not during:
//
//   (1) leave it — current state;
//   (2) add the build phase in Xcode locally, which rides project.pbxproj's
//       never-committed status and therefore makes iOS symbolication a
//       MACHINE-LOCAL property;
//   (3) run `firebase crashlytics:symbols:upload` manually at release time —
//       no pbxproj involvement, but a step someone has to remember.
//
// ⚠️ UNWIRED AS OF H2. Nothing calls this yet — main.dart is untouched until
// H4. The function existing and LINKING is this commit's scope.
Future<void> initCrashReporting() async {
  if (kDebugMode) return;
  final crashlytics = FirebaseCrashlytics.instance;

  // Framework errors (build / layout / paint) -> fatal reports.
  FlutterError.onError = crashlytics.recordFlutterFatalError;

  // Everything else that escapes to the platform dispatcher — async errors with
  // no zone handler, and errors off the framework's path.
  PlatformDispatcher.instance.onError = (error, stack) {
    crashlytics.recordError(error, stack, fatal: true);
    return true;
  };
}
