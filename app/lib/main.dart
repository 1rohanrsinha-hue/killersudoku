import 'package:flutter/material.dart';

import 'app_background.dart';
import 'app_theme.dart';
import 'screens/selection_screen.dart';
import 'settings/game_settings_store.dart';

// The app skeleton. Deliberately thin: everything above the screens and
// nothing else.
//
// ⛔ WHAT main() DELIBERATELY DOES NOT DO, AND WHY THE LIST MATTERS. Splendid's
// main() runs a long pre-runApp sequence before it ever calls runApp: Firebase
// init behind a duplicate-app race guard, a debug-only Auth emulator attach
// under a 5s timeout, UMP consent resolution under a second 5s timeout,
// Crashlytics/Analytics wiring, a post-first-frame iOS ATT prompt, AdMob SDK
// init, an audio-session configuration, and a settings load. NONE of it is
// here. Each belongs to a later chunk — auth, then monetisation — and each
// carries its own decisions.
//
// ⚠️ The shape of that sequence is itself a constraint worth inheriting when
// those chunks land: every step of Splendid's is individually failure-tolerant
// and time-bounded, because an unbounded await before runApp is the documented
// black-screen-before-first-frame hazard (a native call that HANGS rather than
// throws is not caught by a try/catch). Do not port it as a straight-line
// sequence of awaits.
Future<void> main() async {
  // ⛔ FIRST STATEMENT, AND IT IS FORCED RATHER THAN CONVENTIONAL.
  // restoreAppearance reaches SharedPreferences.getInstance(), which talks over
  // a platform channel, and a channel call before the binding exists is a
  // crash — not a slow path. Splendid opens its own main() the same way.
  WidgetsFlutterBinding.ensureInitialized();

  // The one await before first frame. See restoreAppearance for why it is
  // BOUNDED here and is not in the port source.
  await restoreAppearance();

  runApp(const SudokuApp());
}

/// How long [restoreAppearance] waits for the stored appearance before opening
/// on defaults.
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

/// The root widget: two notifiers, one [MaterialApp], nothing else.
///
/// The tree is Splendid's shape exactly —
/// `ValueListenableBuilder<ThemeMode>` over
/// `ValueListenableBuilder<AppWallpaper>` over [MaterialApp] — because the
/// theme selection below has to react to BOTH, and neither is an
/// [InheritedWidget]. There is no DI container, no Provider, and no root
/// state object; these two notifiers are the whole of the shell's root state.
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
            // ⚠️ NOT THE FINAL ROOT. Splendid's home is AuthGate, which swaps
            // its child in rather than pushing it — a structural detail with
            // consequences (a swapped-in screen is not a pushed route, so a
            // NavigatorObserver never sees it). Killer's auth root lands with
            // the auth chunk and is recon'd fresh then.
            home: const SelectionScreen(),
          );
        },
      ),
    );
  }
}
