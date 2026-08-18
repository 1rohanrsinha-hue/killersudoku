import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
// ⚠️ `show kDebugMode` IS REQUIRED AND IS NOT REDUNDANT WITH material.dart.
// material re-exports foundation SELECTIVELY: `debugPrint` comes through and
// `kDebugMode` does NOT, so the two Firebase gates below fail to compile
// without this line while the debugPrint calls beside them are fine.
// firebase_options_dev.dart imports it the same way.
//
// ⚠️ `kProfileMode` JOINED IT AT H4 for the same reason — it is the gate on the
// `traffic_type` marker, and it does not come through material.dart either.
import 'package:flutter/foundation.dart' show kDebugMode, kProfileMode;
import 'package:flutter/material.dart';

import 'analytics/analytics_service.dart';
import 'analytics/crash_reporting.dart';
import 'app_background.dart';
import 'app_theme.dart';
import 'auth/auth_gate.dart';
import 'auth/auth_state.dart';
import 'auth/firebase_options_dev.dart';
import 'firebase_options.dart';
import 'settings/game_settings_store.dart';

// The app skeleton. Deliberately thin: everything above the screens and
// nothing else.
//
// ⭐ THE PRE-runApp SEQUENCE HAS STARTED LANDING, SO THIS IS NOW A SPLIT LIST
// RATHER THAN AN EMPTY ONE. Splendid's main() runs a long sequence before it
// ever calls runApp: Firebase init behind a duplicate-app race guard, a
// debug-only Auth emulator attach under a 5s timeout, UMP consent resolution
// under a second 5s timeout, Crashlytics/Analytics wiring, a post-first-frame
// iOS ATT prompt, AdMob SDK init, an audio-session configuration, and a
// settings load.
//
// ✅ HERE NOW (the auth rung, A1): the Firebase init, the debug-only emulator
// attach, and initAuthState() — each ported with its guards intact.
// ⛔ STILL NOT HERE: UMP consent, Crashlytics/Analytics, the ATT prompt and
// AdMob init. All four are monetisation, all one later chunk, each with its own
// decisions.
// ⛔ AND THE AUDIO SESSION IS NOT A PENDING ITEM AT ALL — it is CUT. The audio
// context rides on the play() call (game_screen.dart), so no pre-runApp session
// step is owed; adding one would be the unbounded-await hazard below, which is
// exactly the shape Splendid's own session config takes.
//
// ⚠️ The shape of that sequence is a constraint this rung had to MEET, not
// merely inherit: every step of Splendid's is individually failure-tolerant AND
// time-bounded, because an unbounded await before runApp is the documented
// black-screen-before-first-frame hazard (a native call that HANGS rather than
// throws is not caught by a try/catch). Do not port it as a straight-line
// sequence of awaits — the emulator attach below is bounded for precisely that
// reason, and it is the failure that actually happens.
Future<void> main() async {
  // ⛔ FIRST STATEMENT, AND IT IS FORCED RATHER THAN CONVENTIONAL.
  // restoreAppearance reaches SharedPreferences.getInstance(), which talks over
  // a platform channel, and a channel call before the binding exists is a
  // crash — not a slow path. Splendid opens its own main() the same way.
  WidgetsFlutterBinding.ensureInitialized();

  // ── FIREBASE INIT ──────────────────────────────────────────────────────────
  //
  // Runs unconditionally in all modes (behind firebaseReady): AuthGate becomes
  // the app's front door at A4 and needs Firebase everywhere, not just debug.
  //
  // On iOS and Android the native GoogleService-Info.plist / google-services.
  // json AUTO-INITIALIZE the [DEFAULT] app before main() runs (iOS from the
  // plist, Android via firebase-common's FirebaseInitProvider). So a default app
  // may already exist here, and calling initializeApp(options:) again throws
  // [core/duplicate-app] — which, swallowed as "non-fatal", would leave
  // firebaseReady false, skip initAuthState(), and pin authStatusNotifier at
  // unknown forever. Two layers handle it: (1) a Firebase.apps.isEmpty
  // fast-path that skips re-init when the native app is already visible (e.g.
  // hot restart), and (2) — because iOS's native auto-init is ASYNC and can land
  // between that check and our initializeApp, losing the race — a catch that
  // treats 'duplicate-app' as SUCCESS, since it means [DEFAULT] already exists.
  //
  // ⚠️ WHICH PATH RUNS DIFFERS BY MACHINE HERE, AND BOTH ARE HANDLED. The plist
  // is registered in the Xcode project by project.pbxproj, which this repo never
  // commits (CLAUDE.md's git rule) — so on a fresh clone there is no native
  // auto-init and the EXPLICIT init below is the live path, while on a machine
  // that has run `flutterfire configure` locally the native one wins and the
  // duplicate-app catch is what carries it. Splendid is in the identical state:
  // its committed pbxproj contains zero references to the plist.
  //
  // Options apply ONLY to that explicit-init fallback. Wrapped in try/catch: a
  // genuine init failure must never crash launch — worst case Firebase does not
  // init and authStatusNotifier stays at unknown (initAuthState is guarded).
  var firebaseReady = false;
  try {
    if (Firebase.apps.isEmpty) {
      final options = kDebugMode
          ? devFirebaseOptions
          : DefaultFirebaseOptions.currentPlatform;
      await Firebase.initializeApp(options: options);
    }
    firebaseReady = true;
  } on FirebaseException catch (error, stackTrace) {
    // 'duplicate-app' means [DEFAULT] already exists — Firebase IS initialized.
    // That is the SUCCESS state, not a failure. Any OTHER FirebaseException is a
    // genuine init failure, left non-fatal.
    if (error.code == 'duplicate-app') {
      firebaseReady = true;
    } else {
      debugPrint('Firebase init failed (non-fatal): $error\n$stackTrace');
    }
  } catch (error, stackTrace) {
    debugPrint('Firebase init failed (non-fatal): $error\n$stackTrace');
  }

  if (firebaseReady && kDebugMode) {
    try {
      // Firestore FIRST: useFirestoreEmulator is synchronous — it only writes
      // settings, it cannot block — so doing it here keeps Firestore pointed at
      // the emulator even when the Auth attach below times out.
      FirebaseFirestore.instance.useFirestoreEmulator(emulatorHost, 8080);
      // ⛔ THE await BELOW IS A GENUINE LAUNCH HAZARD, AND THE try/catch AROUND
      // IT DOES NOT COVER THE FAILURE THAT ACTUALLY HAPPENS: when the emulator
      // refuses the connection the native call HANGS rather than throwing, and a
      // hang is not a throw. main() would then never return, runApp would never
      // be called, and the result is a bare activity with no Flutter frame and
      // nothing in the log. Same two-guards-for-two-failures reasoning as
      // restoreAppearance below.
      //
      // Seen for real on Splendid's Android emulator: the Firebase emulators
      // default to binding localhost, the Android emulator reaches the host Mac
      // via 10.0.2.2, and a loopback-bound service refuses that as an external
      // connection. (Fixed properly by "host": "0.0.0.0" in firebase.json — this
      // timeout is the belt to that braces.) It also fires for the far more
      // ordinary case of simply forgetting to start the emulators.
      //
      // The timeout degrades that to "Firebase unreachable, app still launches",
      // which is a debuggable state. Timing out does not cancel the underlying
      // native call — it abandons it — but a late completion lands on an
      // already-completed future and is discarded, so there is no
      // unhandled-error path here. Debug-only: release never attaches at all.
      await FirebaseAuth.instance
          .useAuthEmulator(emulatorHost, 9099)
          .timeout(kEmulatorAttachTimeout);
    } on TimeoutException catch (error, stackTrace) {
      debugPrint(
        'Firebase Auth emulator attach timed out after '
        '${kEmulatorAttachTimeout.inSeconds}s — is the emulator running, and '
        'is it bound to 0.0.0.0? Continuing without it (non-fatal): '
        '$error\n$stackTrace',
      );
    } catch (error, stackTrace) {
      debugPrint('Firebase emulator connect failed (non-fatal): '
          '$error\n$stackTrace');
    }
  }

  // Ordering contract (see auth_state.dart): initAuthState() must run AFTER
  // Firebase.initializeApp() (and useAuthEmulator, in dev) completes. Guarded on
  // firebaseReady since authStateChanges() throws if Firebase never initialized.
  if (firebaseReady) initAuthState();

  // ── TELEMETRY (H4) ─────────────────────────────────────────────────────────
  //
  // ⛔ GUARDED ON `firebaseReady` FOR THE SAME REASON `initAuthState` IS.
  // `initTelemetry` reaches `FirebaseCrashlytics.instance` and
  // `FirebaseAnalytics.instance`, both of which throw when Firebase never
  // initialized. Its own catch would swallow that, but running it at all in
  // that state would be asking a question whose answer we already know.
  //
  // ⚠️ AFTER `initAuthState` AND BEFORE `restoreAppearance`, which is the port
  // source's own position for this block, and it is not arbitrary: nothing
  // above reads telemetry, and `restoreAppearance` stays the LAST thing before
  // first frame.
  if (firebaseReady) await initTelemetry();

  // The one await before first frame. See restoreAppearance for why it is
  // BOUNDED here and is not in the port source.
  //
  // ⚠️ LAST, NOT FIRST, AND THAT MATCHES THE PORT SOURCE — Splendid's settings
  // load is likewise the tail of its sequence. Nothing above reads appearance,
  // and nothing below Firebase depends on it.
  await restoreAppearance();

  runApp(const SudokuApp());
}

/// How long the debug-only Auth emulator attach is allowed to take.
///
/// ⚠️ GENEROUS ON PURPOSE: a reachable emulator attaches in milliseconds, so
/// this only ever elapses when the emulator is unreachable — and there it is a
/// launch DELAY rather than a launch failure, which is the entire point. See
/// the attach site for why a plain try/catch does not cover that case.
///
/// ⚠️ 5 s, NOT [kAppearanceRestoreTimeout]'s 2 s, and the difference is the kind
/// of call being bounded — this one crosses a socket to another process, that
/// one is a local `shared_preferences` read. Splendid bounds its own at the same
/// 5 s for the same reason.
const kEmulatorAttachTimeout = Duration(seconds: 5);

/// How long a pre-`runApp` `shared_preferences` read is allowed to take.
///
/// ⚠️ TWO CALLERS AS OF H4, AND THE NAME IS NOW NARROWER THAN THE ROLE:
/// [restoreAppearance] waits on the stored appearance, and [initTelemetry]
/// waits on the stored consent flag. Both are the SAME KIND of call, which is
/// the only thing that decides the bound here, so they share the constant
/// rather than growing a second one with identical reasoning. **Renaming it is
/// deliberately not done in this commit** — it would touch a third file's tests
/// for no behavioural gain.
///
/// ⚠️ 2 s, NOT SPLENDID'S 5 s, AND THE DIFFERENCE IS THE KIND OF CALL BEING
/// BOUNDED. Splendid's two pre-`runApp` timeouts guard NETWORK round-trips (its
/// emulator attach and its UMP consent fetch). This is a local
/// `shared_preferences` read, measured at 2.4–6.0 ms on a physical iOS device
/// (SELECTION_SCREEN_DESIGN.md §1, M1) — so 2 s is roughly 330× the measured
/// worst case, and still ~80× after the 3–4× Android penalty that document
/// calls measured-owed.
///
/// ⛔ TIGHTER IS NOT BETTER. A false trip costs a returning player their theme
/// for one launch, so the bound wants to be loose enough that only a genuine
/// wedge reaches it.
const kAppearanceRestoreTimeout = Duration(seconds: 2);

/// How long a single in-process native Firebase SDK call may take before
/// [initTelemetry] gives up on it.
///
/// ⛔ A THIRD KIND, AND IT IS ITS OWN CONSTANT RATHER THAN A REUSE OF EITHER
/// NEIGHBOUR — the rule this file already follows is that the KIND OF CALL
/// decides the bound, so a new kind gets a new constant even at the same
/// duration. [kEmulatorAttachTimeout] crosses a SOCKET to another process;
/// [kAppearanceRestoreTimeout] is a local `shared_preferences` read. This one
/// is a METHOD-CHANNEL HOP INTO ALREADY-LOADED NATIVE CODE: no network, no
/// disk, no other process. Collapsing it into the prefs constant would attach
/// that constant's measured-prefs-read reasoning to a call it never measured.
///
/// ⚠️ 2 s IS A CEILING, NOT A MEASUREMENT, AND SAYING SO IS THE POINT. Unlike
/// [kAppearanceRestoreTimeout]'s 2.4-6.0 ms figure, nothing here has been timed
/// on a device — these calls have never run on one (H4 proves no runtime). It
/// is sized to be far above any plausible in-process hop while still bounding a
/// wedged channel. **Re-visit it with a real number after the post-H5 device
/// session**, rather than treating it as already calibrated.
///
/// ⛔ IT BOUNDS THE NATIVE CALLS ONLY. `initCrashReporting` is NOT bounded by
/// it and must not be: that function contains no `await` at all — an early
/// return plus two field assignments — so it cannot hang, and wrapping it would
/// suggest a hazard that does not exist.
const kTelemetryInitTimeout = Duration(seconds: 2);

/// Seeds [themeModeNotifier] and `appWallpaperNotifier` from the stored
/// appearance, or leaves both at their defaults if the store does not answer.
///
/// ⛔ EXTRACTED RATHER THAN INLINED IN `main()`, AND THAT IS A TESTABILITY
/// REQUIREMENT, NOT A STYLE PREFERENCE. `widget_test.dart` pumps `SudokuApp`
/// directly and never calls `main()` — a property this app has and Splendid
/// does not — so anything living inside `main()` is unreachable from the suite.
/// Inlined, the one genuinely risky piece of this rung would ship untested.
///
/// ⛔ THE BOUND IS A DELIBERATE DEPARTURE FROM THE COPY-ADAPT SOURCE. Splendid's
/// restore (its main.dart:339-343) is `await SettingsRepository().load()` with
/// NO timeout and NO try/catch — the only naked await in a pre-`runApp`
/// sequence that otherwise bounds its emulator attach (:54) and its consent
/// fetch (:62) and try/catches its audio setup (:325-337). Copying it faithfully
/// would put an unbounded await in the one position that blocks first frame.
/// ⚠️ **A future reader diffing against Splendid will find this extra code and
/// must not "simplify" it away** — the guard is the point, not an accretion.
///
/// ⛔ AND IT TAKES BOTH HALVES, BECAUSE THEY COVER DIFFERENT FAILURES.
/// `SELECTION_SCREEN_DESIGN.md` §12 item 10 measured that a wedged-or-absent
/// plugin makes `SharedPreferences.getInstance()` **neither resolve nor throw**.
/// So the timeout covers never-resolves, which no `catch` can see; and the
/// catch covers a throw, which no timeout can see. **Either alone leaves a
/// hole.** The catch is deliberately bare — `on TimeoutException` would let
/// every other throw escape into the position that blocks first frame.
///
/// ⭐ THE FALLBACK IS NOT AN INVENTED STATE. On timeout or throw both notifiers
/// keep their declaration seeds — `ThemeMode.light` (app_theme.dart) and
/// `AppWallpaper.none` (app_background.dart) — which is byte-for-byte the
/// configuration verified on a physical iPhone at `d9c05be`. The degraded path
/// is a device-verified path.
///
/// ⛔ AND THE FALLBACK IS NEVER WRITTEN BACK. There is no `save()` on the catch
/// branch and there must never be one: a slow read costs the player their theme
/// for ONE launch, whereas persisting the fallback would turn it into permanent
/// data loss.
///
/// [load] exists ONLY so the two failure paths are testable — a wedged channel
/// and a throwing one are not otherwise reachable on demand. Production passes
/// nothing and gets the real store.
Future<void> restoreAppearance({
  Future<GameSettings> Function()? load,
}) async {
  try {
    final settings = await (load ?? GameSettingsStore().load)()
        .timeout(kAppearanceRestoreTimeout);
    themeModeNotifier.value =
        settings.darkMode ? ThemeMode.dark : ThemeMode.light;
    appWallpaperNotifier.value =
        AppWallpaper.fromStorageKey(settings.wallpaper);
  } catch (error, stackTrace) {
    // ⛔ SEED-ONLY. Do not add a save() here — see the doc comment above.
    // Splendid's own audio-session catch takes this shape: report, carry on.
    debugPrint('Appearance restore failed (non-fatal): $error\n$stackTrace');
  }
}

/// Installs the crash handlers and applies the stored telemetry consent.
///
/// ⛔ EXTRACTED RATHER THAN INLINED IN `main()`, FOR THE REASON
/// [restoreAppearance] STATES AND NOT AS A MATTER OF TASTE: `widget_test.dart`
/// pumps `SudokuApp` and never calls `main()`, so anything living inside
/// `main()` is unreachable from the suite. Inlined, the whole telemetry block
/// would ship with no test able to touch it.
///
/// ⛔ FAIL-CLOSED, AND THE SEED IS WHAT MAKES IT SO. Every failure path leaves
/// the `analytics` global at the `NoopAnalyticsService` H2 seeded it to, and
/// leaves both collection flags wherever they were — which, on a first launch,
/// is off. There is no branch here that turns telemetry ON by accident.
///
/// ⚠️ ONE catch FOR THE WHOLE BLOCK, WITH ITS OWN MESSAGE. The distinct wording
/// is deliberate: this file already logs an emulator-attach failure and an
/// appearance-restore failure, and three indistinguishable "non-fatal" lines in
/// one launch log would be worse than none.
///
/// ⛔ THE BOUNDS ARE PER-KIND, NOT ONE BOUND ROUND THE WHOLE BLOCK.
/// [kAppearanceRestoreTimeout] guards the prefs read, [kTelemetryInitTimeout]
/// guards each native call, and `initCrashReporting` is guarded by NEITHER
/// because it contains no `await` and cannot hang. A single outer timeout would
/// have been simpler and would have hidden which kind of call actually stalled.
///
/// ⚠️ AND IT ADDS NO UNBOUNDED AWAIT to the pre-`runApp` sequence, which is the
/// §22 rule this block had to meet rather than merely inherit. (`main()`'s
/// `Firebase.initializeApp` is still unbounded and is deliberately untouched
/// here — pre-existing, and its own decision.)
///
/// [load] exists ONLY so the failure paths are testable — a wedged prefs read
/// and a throwing one are not otherwise reachable on demand. Production passes
/// nothing and gets the real store.
Future<void> initTelemetry({
  Future<GameSettings> Function()? load,
}) async {
  try {
    // Handler wiring. No `await` inside it, so no bound: see its own header,
    // and [kTelemetryInitTimeout]'s closing note.
    await initCrashReporting();

    // ⛔ BEFORE THE CONSENT CALL, NEVER AFTER, AND THE ORDER IS THE PORT
    // SOURCE'S RULE: nothing may collect UNLABELLED. Marking profile builds as
    // internal is what lets a GA4 filter exclude dev traffic from the real
    // property — and that property is SHARED WITH SPLENDID, where an
    // already-active, irreversible filter reads exactly this parameter.
    //
    // ⚠️ `kProfileMode`, NOT A HAND-FLIPPED CONST: debug collects nothing,
    // release must never set this, and profile is both collecting AND how this
    // app is device-verified. A manual flag would rot; this one cannot.
    //
    // ⏸ OWED, RECORDED NOT BUILT: nothing ever UNSETS this. A profile build
    // that later ran as release within one install would keep the marker. That
    // is a real gap and it is deferred deliberately, not overlooked.
    if (kProfileMode) {
      await FirebaseAnalytics.instance
          .setDefaultEventParameters(const {'traffic_type': 'internal'})
          .timeout(kTelemetryInitTimeout);
    }

    final settings =
        await (load ?? GameSettingsStore().load)().timeout(
      kAppearanceRestoreTimeout,
    );

    await applyTelemetryConsent(settings.telemetryConsent)
        .timeout(kTelemetryInitTimeout);
  } catch (error, stackTrace) {
    debugPrint('Telemetry init failed (non-fatal): $error\n$stackTrace');
  }
}

/// The root widget: two notifiers, one [MaterialApp], nothing else.
///
/// The tree is Splendid's shape exactly —
/// `ValueListenableBuilder<ThemeMode>` over
/// `ValueListenableBuilder<AppWallpaper>` over [MaterialApp] — because the
/// theme selection below has to react to BOTH, and neither is an
/// [InheritedWidget]. There is no DI container, no Provider, and no root state
/// object.
///
/// ⚠️ THIS ONCE READ "these two notifiers are the whole of the shell's root
/// state", AND A4 MADE THAT FALSE. `authStatusNotifier` (auth/auth_state.dart)
/// is a third module-level notifier and it decides what the app actually shows,
/// but it is read ONE LEVEL DOWN by [AuthGate] rather than here — so this
/// widget still listens to exactly two, and the app's global state is three.
/// The distinction matters to anyone reasoning about rebuild scope: an auth
/// transition rebuilds the gate's subtree, not the [MaterialApp].
class SudokuApp extends StatelessWidget {
  const SudokuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, themeMode, _) => ValueListenableBuilder<AppWallpaper>(
        valueListenable: appWallpaperNotifier,
        builder: (context, wallpaper, _) {
          final active = wallpaper != AppWallpaper.none;
          // ⛔ AN ACTIVE WALLPAPER OVERRIDES THE USER'S LIGHT/DARK CHOICE, AND
          // IT TAKES ALL THREE LINES TO DO IT. AppTheme.wallpaper goes into
          // BOTH slots and themeMode is pinned dark, so no combination of
          // platform brightness and stored preference can resolve back to
          // light/dark while a wallpaper is up. Setting only `theme:` would
          // leave a dark-mode user on AppTheme.dark over a photo the palette
          // was never built for. This is the one place the three-mode design
          // is expressed; do not "simplify" it to a conditional on one line.
          return MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: active ? AppTheme.wallpaper : AppTheme.light,
            darkTheme: active ? AppTheme.wallpaper : AppTheme.dark,
            themeMode: active ? ThemeMode.dark : themeMode,
            // ⭐ THE AUTH ROOT, AS OF A4. This read "NOT THE FINAL ROOT ...
            // Killer's auth root lands with the auth chunk" until that chunk
            // landed; AuthGate is now it, and SelectionScreen is reached
            // THROUGH the gate rather than mounted here.
            //
            // ⛔ THE STRUCTURAL DETAIL SURVIVES THE REWRITE BECAUSE IT IS STILL
            // TRUE AND STILL LOAD-BEARING: the gate SWAPS its child in rather
            // than pushing it, so a swapped-in screen is not a pushed route and
            // a NavigatorObserver never sees it. A6's log-out and
            // account-deletion flows pop back TO the gate and let it do the
            // swap, rather than routing to LoginScreen themselves.
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}
