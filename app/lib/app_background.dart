import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// The wallpaper / background / system-bar layer, copy-adapted from Splendid
// (../sudoku-app, app/lib/app_background.dart) per CLAUDE.md's reuse policy.
// This file carries more than its name suggests, and all of it is one concern:
// what is painted BEHIND a screen, and what the OS bars do about it.
//
// ⛔ THE WALLPAPER IMAGES ARE NOT SHIPPED IN THIS REPO — see [AppWallpaper]'s
// assetPath. The MECHANISM is ported; the assets are a later, product-gated
// step.

// Persisted by storageKey (a STRING), never by index. Appending values here
// therefore cannot repoint an existing user's saved choice at a different
// image; an unknown key falls back to none. ⛔ KEEP IT THAT WAY: do not persist
// ordinals, and APPEND rather than insert.
//
// A wallpaper here must be a DARK, SATURATED photo. AppBackground lays a 40%
// black scrim over it and the board adds a further 15% tint, so whatever is
// chosen is painted at ~51% of its own value. A deep blue at 51% is still a
// deep blue; a pale colour at 51% is olive mud, and looks nothing like its
// swatch in a settings picker.
//
// ⚠️ THE CONTRAST NUMBERS BELOW ARE SPLENDID'S, MEASURED AGAINST SPLENDID'S
// BOARD — and they are carried as PROVENANCE, not as a Killer result. They were
// taken against a classic grid whose entered digits paint light blue
// (#4A9FE4). Killer's board does not exist yet, and a Killer cage board also
// has to keep CAGE OUTLINES and CAGE-SUM LABELS legible — two ink classes
// Splendid never measured. ⛔ DO NOT TREAT THIS SET AS VALIDATED FOR KILLER.
// Whichever wallpapers Killer ships get re-measured against Killer's own board.
enum AppWallpaper {
  none,
  beachSunset,
  mountainLake,
  twilightHills,
  starryLake,
  auroraGradient,
  // APPENDED, never inserted — see the string-key note above. Order here is
  // display order in a settings picker, nothing more.
  //
  // Splendid's measurement, per-cell across the board region, through the full
  // 0.51 stack. Worst-cell entered-digit contrast (the check that killed five
  // flat pastel wallpapers, which measured 1.5:1): charcoal 4.12, emerald 5.11,
  // crimson 5.72, navy 5.87, gold 2.87, violet 5.07 — against 1.98-2.72 for the
  // five photos above. Gold is the weakest of the six and still beats every
  // photo.
  charcoalRibbon,
  emeraldRibbon,
  crimsonRibbon,
  navyRibbon,
  goldRibbon,
  violetRibbon;

  static AppWallpaper fromStorageKey(String key) => switch (key) {
    'beach_sunset' => AppWallpaper.beachSunset,
    'mountain_lake' => AppWallpaper.mountainLake,
    'twilight_hills' => AppWallpaper.twilightHills,
    'starry_lake' => AppWallpaper.starryLake,
    'aurora_gradient' => AppWallpaper.auroraGradient,
    'charcoal_ribbon' => AppWallpaper.charcoalRibbon,
    'emerald_ribbon' => AppWallpaper.emeraldRibbon,
    'crimson_ribbon' => AppWallpaper.crimsonRibbon,
    'navy_ribbon' => AppWallpaper.navyRibbon,
    'gold_ribbon' => AppWallpaper.goldRibbon,
    'violet_ribbon' => AppWallpaper.violetRibbon,
    _ => AppWallpaper.none,
  };

  String get storageKey => switch (this) {
    AppWallpaper.none => 'none',
    AppWallpaper.beachSunset => 'beach_sunset',
    AppWallpaper.mountainLake => 'mountain_lake',
    AppWallpaper.twilightHills => 'twilight_hills',
    AppWallpaper.starryLake => 'starry_lake',
    AppWallpaper.auroraGradient => 'aurora_gradient',
    AppWallpaper.charcoalRibbon => 'charcoal_ribbon',
    AppWallpaper.emeraldRibbon => 'emerald_ribbon',
    AppWallpaper.crimsonRibbon => 'crimson_ribbon',
    AppWallpaper.navyRibbon => 'navy_ribbon',
    AppWallpaper.goldRibbon => 'gold_ribbon',
    AppWallpaper.violetRibbon => 'violet_ribbon',
  };

  // ⛔ NONE OF THESE FILES EXIST IN THIS REPO YET, AND THE PUBSPEC DECLARES NO
  // `assets/wallpapers/` ENTRY. The shell scaffold ports the wallpaper
  // MECHANISM without the images: which wallpapers Killer ships is a product
  // decision (Splendid's set was measured against Splendid's board — see the
  // enum comment), and adding assets speculatively would presume it.
  //
  // ⚠️ THE CONSEQUENCE, STATED PLAINLY: activating any value other than `none`
  // today makes AppBackground call Image.asset on a missing asset, which
  // THROWS. Nothing can currently do that — appWallpaperNotifier is seeded to
  // `none` and the scaffold has no settings surface to change it — so this is a
  // latent trap, not a live bug. Shipping wallpapers is therefore ONE change
  // with THREE parts that must land together: the jpgs under
  // app/assets/wallpapers/, an `assets/wallpapers/` pubspec entry, and the
  // re-measured contrast numbers.
  //
  // ⛔ AND THE POOL'S TWO PUBSPEC ENTRIES ARE NOT A MODEL TO COPY FROM HERE:
  // `assets/pool/` + `assets/pool/packs/` are two lines because Flutter's
  // directory form is NON-RECURSIVE and packs sit in a subdirectory. A flat
  // wallpapers directory needs one line. Do not touch the pool entries.
  String? get assetPath => switch (this) {
    AppWallpaper.none => null,
    AppWallpaper.beachSunset => 'assets/wallpapers/beach_sunset.jpg',
    AppWallpaper.mountainLake => 'assets/wallpapers/mountain_lake.jpg',
    AppWallpaper.twilightHills => 'assets/wallpapers/twilight_hills.jpg',
    AppWallpaper.starryLake => 'assets/wallpapers/starry_lake.jpg',
    AppWallpaper.auroraGradient => 'assets/wallpapers/aurora_gradient.jpg',
    AppWallpaper.charcoalRibbon => 'assets/wallpapers/charcoal_ribbon.jpg',
    AppWallpaper.emeraldRibbon => 'assets/wallpapers/emerald_ribbon.jpg',
    AppWallpaper.crimsonRibbon => 'assets/wallpapers/crimson_ribbon.jpg',
    AppWallpaper.navyRibbon => 'assets/wallpapers/navy_ribbon.jpg',
    AppWallpaper.goldRibbon => 'assets/wallpapers/gold_ribbon.jpg',
    AppWallpaper.violetRibbon => 'assets/wallpapers/violet_ribbon.jpg',
  };

  String get displayName => switch (this) {
    AppWallpaper.none => 'None',
    AppWallpaper.beachSunset => 'Beach Sunset',
    AppWallpaper.mountainLake => 'Mountain Lake',
    AppWallpaper.twilightHills => 'Twilight Hills',
    AppWallpaper.starryLake => 'Starry Lake',
    AppWallpaper.auroraGradient => 'Aurora Gradient',
    AppWallpaper.charcoalRibbon => 'Charcoal Ribbon',
    AppWallpaper.emeraldRibbon => 'Emerald Ribbon',
    AppWallpaper.crimsonRibbon => 'Crimson Ribbon',
    AppWallpaper.navyRibbon => 'Navy Ribbon',
    AppWallpaper.goldRibbon => 'Gold Ribbon',
    AppWallpaper.violetRibbon => 'Violet Ribbon',
  };
}

/// The active wallpaper. Paired with `themeModeNotifier` (app_theme.dart) —
/// together they are the whole of the shell's root state, and `SudokuApp`
/// selects its theme from exactly these two.
final appWallpaperNotifier = ValueNotifier<AppWallpaper>(AppWallpaper.none);

const wallpaperScrimColor = Color(0x66000000);

// ~15% black — enough to darken bright photo patches under board text without
// hiding the wallpaper. No blur: the photo stays sharp.
//
// ⭐ LIVE. Applied by `GameScreen` as the bottom child of the board's Stack,
// under `SudokuGrid` and inside its `ClipRRect` — board region only, so the
// full-screen scrim is not doubled. That completes the 0.51 stack the enum
// comment's contrast numbers were measured through.
//
// ⚠️ AND THE QUESTION THAT WAITED ON THE BOARD IS NOW OPEN, NOT ANSWERED:
// whether cage outlines and sum labels survive this tint the way Splendid's
// plain digits did is an ON-DEVICE judgement against `GridColors.wallpaper()`,
// and Splendid never measured either ink class.
const wallpaperBoardTint = Color(0x26000000);

// Reusable transparent-glass card: a translucent tint clipped to a rounded
// rect, no blur — the wallpaper stays sharp behind it. Only ever used from
// wallpaper-active branches — never touches light/dark rendering.
class FrostedPanel extends StatelessWidget {
  const FrostedPanel({
    super.key,
    required this.child,
    required this.tint,
    this.borderRadius = 16,
    this.padding,
  });

  final Widget child;
  final Color tint;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(color: tint),
        child: child,
      ),
    );
  }
}

// THE ONE definition of the OS status-bar / navigation-bar style. Every call
// site goes through this. Do NOT hand-roll a second SystemUiOverlayStyle
// anywhere: the two brightness fields below describe OPPOSITE things and are
// deliberately inverted relative to each other, which is exactly the kind of
// thing a second copy gets backwards.
//
//   statusBarBrightness           — iOS ONLY. The brightness of the BACKGROUND
//                                   behind the bar. Light background => .light.
//   statusBarIconBrightness       — Android ONLY. The brightness of the ICONS
//                                   themselves. Light background => .dark icons.
//
// So for one and the same screen these two take OPPOSITE values. That is not a
// typo. Set only one and the other platform is left broken — which is how
// Splendid's light-mode status bar shipped invisible in the first place.
//
// darkBackground is NOT `theme brightness == dark`: a wallpaper is a dark photo
// under ANY theme, so a light-theme wallpaper user has a dark background and
// needs light glyphs. Callers must fold the wallpaper check in — which is what
// darkBackgroundFor below is for.
//
// systemNavigationBarColor is deliberately NOT set. targetSdk is 36 and Android
// 15+ force-enables edge-to-edge for targetSdk >= 35, under which that property
// is deprecated and ignored — the bar is transparent with app content behind
// it. Only the ICON brightness is still honoured, and without it the light-mode
// gesture pill is white-on-white: the same bug as the status bar, one bar down.
// Do not "complete" this object by adding the colour back.
//
// ⚠️ CLAUDE.md's device rule binds here: anything touching the system bars must
// be verified on an API 35+ Android device. A below-enforcement-line device
// (API <= 34) structurally cannot see this class of regression.
SystemUiOverlayStyle appOverlayStyle({required bool darkBackground}) {
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: darkBackground ? Brightness.dark : Brightness.light,
    statusBarIconBrightness: darkBackground
        ? Brightness.light
        : Brightness.dark,
    systemNavigationBarIconBrightness: darkBackground
        ? Brightness.light
        : Brightness.dark,
  );
}

// True when the background behind the system bars is dark — either because the
// app is in dark theme, or because a wallpaper is active (every wallpaper is a
// dark, saturated photo BY REQUIREMENT — see the enum comment). Wallpaper wins
// over theme.
bool darkBackgroundFor(BuildContext context, AppWallpaper wallpaper) =>
    wallpaper != AppWallpaper.none ||
    Theme.of(context).brightness == Brightness.dark;

// Paints the selected wallpaper edge-to-edge behind [child], with a scrim for
// readability. A no-op passthrough when no wallpaper is selected.
//
// Also owns the SYSTEM BAR STYLE for every screen without an AppBar, via the
// AnnotatedRegion below. AnnotatedRegion (declarative, lives in the layer tree)
// rather than SystemChrome.setSystemUIOverlayStyle (imperative, global): the
// region is re-derived from whatever is actually on screen after every push and
// pop, so a Selection -> Game -> Settings -> back trip cannot leave a stale
// style behind. There is no stored state to go stale.
//
// ⛔ THE SPLIT RULE, CARRIED OVER BECAUSE IT WAS EARNED BY A SHIPPED BUG:
// screens WITHOUT an AppBar get their bar style from this AnnotatedRegion.
// Screens WITH an AppBar are NOT covered by it — Scaffold paints the app bar
// ABOVE the body, so AppBar's own AnnotatedRegion sits topmost in the layer
// tree and wins over this one. Those screens MUST pass appOverlayStyle() to
// AppBar.systemOverlayStyle themselves, because an AppBar with no explicit
// style derives one from its background colour, and a TRANSPARENT background
// estimates as dark (alpha is ignored, so 0x00000000 reads as black) — asking
// for light glyphs on a white screen. In Splendid that was the original bug and
// it cost three screens (Rules, Statistics, Settings). Every Killer screen that
// grows an AppBar inherits the obligation.
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppWallpaper>(
      valueListenable: appWallpaperNotifier,
      builder: (context, wallpaper, _) {
        final asset = wallpaper.assetPath;
        // Wraps BOTH branches — the no-wallpaper passthrough needs the style
        // just as much as the wallpaper Stack does. In fact light-theme +
        // no-wallpaper is the ONLY broken case, so skipping it here would fix
        // nothing.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: appOverlayStyle(
            darkBackground: darkBackgroundFor(context, wallpaper),
          ),
          child: asset == null
              ? child
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    // ⛔ THROWS TODAY — no wallpaper jpg ships in this repo and
                    // the pubspec declares no assets/wallpapers/ entry. See
                    // AppWallpaper.assetPath. Unreachable while the notifier
                    // stays at `none`, which nothing in the scaffold changes.
                    Image.asset(asset, fit: BoxFit.cover),
                    Container(color: wallpaperScrimColor),
                    child,
                  ],
                ),
        );
      },
    );
  }
}
