import 'package:flutter/material.dart';

import 'app_background.dart';
import 'app_theme.dart';
import 'screens/selection_screen.dart';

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
void main() {
  // Seeded from DEFAULTS — themeModeNotifier is ThemeMode.light and
  // appWallpaperNotifier is AppWallpaper.none at their declarations, so there
  // is nothing to assign here.
  //
  // ⚠️ RESTORING A PERSISTED PREFERENCE IS NOT DONE AND IS NOT FORGOTTEN.
  // Splendid awaits SettingsRepository().load() here and seeds both notifiers
  // from it, so a returning player keeps their theme and wallpaper.
  //
  // ⛔ KILLER NOW HAS A SETTINGS STORE AND IT DOES NOT HELP HERE.
  // GameSettingsStore (SET1) is GAMEPLAY-ONLY — showErrors, mistakeLimit,
  // hintBudget — and SelectionScreen._onPlay resolves it per tap and threads it
  // into GameScreen (SET2). darkMode and wallpaper were excluded from that rung
  // DELIBERATELY: restoring them means an await BEFORE runApp, which is the
  // black-screen-before-first-frame hazard named above, and the wallpaper JPGs
  // are not shipped at all.
  //
  // So every launch still starts light with no wallpaper. That is a real
  // behavioural gap, recorded rather than hidden: it closes with the APPEARANCE
  // half of the settings port, and NOT with the first screen that merely reads
  // a notifier.
  runApp(const SudokuApp());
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
