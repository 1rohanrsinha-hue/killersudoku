// The LINK WITNESS for the telemetry seam, plus the fail-closed seed.
//
// ⛔ THIS FILE'S PRIMARY JOB IS THE IMPORTS, NOT THE ASSERTIONS, AND THAT IS THE
// WHOLE REASON IT EXISTS AT H2. `flutter test` compiles what its entrypoints
// REACH — an unreferenced file under lib/ is analyzed but never handed to the
// CFE, so two brand-new lib files that nothing imports would ship without ever
// being linked. The firebase_analytics / firebase_crashlytics version choice
// fails at LINK time ("Type 'FirebasePlugin' not found") and is invisible to
// `flutter analyze`, so without this file the version claim would rest on
// nothing until main.dart first imported the seam at H4.
//
// ⛔ SO DO NOT DELETE THESE IMPORTS AS "UNUSED-LOOKING". Both are referenced
// below precisely so the analyzer keeps them and the compiler links them.
//
// ⚠️ [initCrashReporting] IS REFERENCED AS A TEAR-OFF AND DELIBERATELY NEVER
// CALLED. Calling it would install FlutterError.onError and
// PlatformDispatcher.onError over the ones `flutter_test` relies on to report
// failures. It early-returns under kDebugMode today, but depending on that is a
// promise rather than a structure — a tear-off links the symbol without any
// chance of running it.

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/analytics/analytics_service.dart';
import 'package:killer_app/analytics/crash_reporting.dart';
import 'package:killer_engine/engine.dart';

void main() {
  test('the telemetry seam links, and the analytics global is fail-closed', () async {
    // The seed, which IS the fail-closed property: before any consent resolves
    // — and if Firebase never inits, so none ever does — the global emits
    // nothing. A test that only checked "not null" would pass on the real
    // service too, so the type is what is asserted.
    expect(analytics, isA<NoopAnalyticsService>());

    // The no-op honours the interface and cannot throw into a caller. Awaited
    // rather than fire-and-forget: a returned-but-rejected Future is exactly
    // what an unawaited call would hide.
    const noop = NoopAnalyticsService();
    await noop.logGameStarted(difficulty: Difficulty.easy, gridSize: 9);
    await noop.logGameCompleted(
      difficulty: Difficulty.medium,
      gridSize: 9,
      elapsedSeconds: 61,
      hintsUsed: 2,
      isReplay: true,
    );
    await noop.logGameFailed(difficulty: Difficulty.hard, gridSize: 6);
    await noop.logHintUsed(
      difficulty: Difficulty.easy,
      gridSize: 6,
      hintsRemaining: 1,
    );
    await noop.logScreenView('selection');

    // ⛔ NOT CALLED — see the header. This reference is what links
    // crash_reporting.dart, and therefore firebase_crashlytics, at all.
    expect(initCrashReporting, isA<Function>());
  });
}
