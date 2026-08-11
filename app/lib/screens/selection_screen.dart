// The screen that chooses a puzzle — S1b: the mount seam, the state it lands
// in, the failure surface, and the layout shell.
//
// COPY-ADAPTED from Splendid's `SelectionScreen` / `_SelectionScreenState` (its
// app/lib/main.dart, 2627-3264 at e73e5c3) per docs/TRANSFER_MANIFEST.md's
// copy-clean mechanism, and grounded on docs/SELECTION_SCREEN_DESIGN.md — §2.1
// (mount), §2.2 (mount failure), §3 (the loader's home), §4.1-4.2 (state, and
// what renders before the pool answers) and §7 (layout).
//
// ⛔ S1b IS NOT PLAYABLE AND PLAY IS DISABLED. `onPressed` is a flat `null`,
// not Splendid's `_starting ? null : _onPlay`. The tap path — `_onPlay`, the
// serve, the solution seam and the push — is S2; the derived size options and
// difficulty chips are S1c; re-validation on a geometry change is S1d. This
// file deliberately contains none of them.
//
// ══════════════════════════════════════════════════════════════════════════
// ⛔ A RECORDED DEPARTURE FROM A CLOSED DESIGN: NO `AppBackground`.
//
// §7 says the body ports copy-clean as `AppBackground` → `SafeArea` →
// `Padding(24)` → `Column`, and that is a FAITHFUL description of Splendid,
// which ships its wallpaper JPGs. Killer does not: `CLAUDE.md` records that the
// wallpaper images are NOT shipped and that `pubspec.yaml` declares no
// `assets/wallpapers/` entry, so a non-`none` `appWallpaperNotifier` makes
// `AppBackground` call `Image.asset` on a missing file. `widget_test.dart` sets
// `appWallpaperNotifier.value = AppWallpaper.beachSunset` at three sites and
// pumps `SudokuApp`, so the moment S3 points `home:` at this screen that
// becomes live — turning S3 from the design's deliberate one-line change into a
// one-line change plus a test repair.
//
// CLAUDE.md wins on conflict, and CLAUDE.md is what names the missing
// precondition. PRECEDENT: `shell_placeholder_screen.dart` and
// `game_screen.dart` (its `build`, at the `return Scaffold`) both refuse
// `AppBackground` for this same reason, each saying so. All three Killer
// screens now agree, so they close together in one later wallpaper commit
// rather than this one diverging alone.
//
// ⚠️ THE COST, CARRIED FROM `game_screen.dart` SO IT IS NOT A SURPRISE:
// `AppBackground` also supplies the system-bar overlay style for an AppBar-less
// screen. This screen therefore has none. Both close together, with the
// wallpaper assets.
// ══════════════════════════════════════════════════════════════════════════

// `visibleForTesting` arrives via material.dart's foundation re-export; a
// separate foundation import fires `unnecessary_import`.
import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import '../pool/asset_pack_source.dart';
import '../pool/seen_state_store_prefs.dart';

/// The home screen: pick a grid size and a difficulty, then play.
class SelectionScreen extends StatefulWidget {
  const SelectionScreen({super.key, this.loader});

  /// An already-built [PoolLoader], for tests only.
  ///
  /// ⭐ THE ONE SEAM, AND IT MIRRORS SPLENDID'S `userScope` EXACTLY — including
  /// the annotation, so the analyzer flags any production call site that ever
  /// passes it. When null, `_init` builds the production loader over
  /// [AssetPackSource] and [PrefsSeenStateStore]; when supplied, it skips BOTH,
  /// so a test needs no real assets and no `SharedPreferences` binding.
  @visibleForTesting
  final PoolLoader? loader;

  @override
  State<SelectionScreen> createState() => _SelectionScreenState();
}

class _SelectionScreenState extends State<SelectionScreen> {
  // ── §4.1's inventory, as far as S1b has readers for ──────────────────────
  //
  // ⚠️ §4.1's SIX FIELDS ARRIVE WITH THEIR READERS, AND THAT IS ONE MECHANICAL
  // POLICY WITH TWO FORMS RATHER THAN TWO DECISIONS. Dart reports a private
  // field that is never read (`unused_field`), which is a warning and therefore
  // an analyze-0 failure, so the inventory cannot be front-loaded whole.
  //
  //   THREE ARE OMITTED — no writer and no reader yet: `_config` and `_tier`
  //   are written by the seeding S1c builds and read by the derived rows S1c
  //   builds; `_starting` is written and read only by S2's `_onPlay`.
  //
  //   TWO ARE PRESENT, WRITTEN, AND ANNOTATED — `_loader` and `_buckets` are
  //   what `_init` exists to produce, so dropping either would gut the mount
  //   seam to satisfy a linter. Each carries `// ignore: unused_field` naming
  //   the reader that arrives later. ⛔ The ignore binds to the line directly
  //   below it: do not insert a blank line between it and the declaration.

  /// The one loader, built at mount and kept for this screen's life (§3).
  ///
  /// ⛔ NOT CONSTRUCT-PER-TAP. The screen must already hold a loader at mount
  /// because that is what answers `availableBuckets()`; building a SECOND one
  /// per tap while this one is still alive would be stranger, not simpler.
  ///
  /// S2's `_onPlay` is this field's first READER — it serves every game through
  /// this exact instance, which is what makes a repeat game in the same tier
  /// cost ~0 ms instead of re-reading up to 81 packs.
  // ignore: unused_field
  PoolLoader? _loader;

  /// What the pool can serve — the whole availability guard (§4.2).
  ///
  /// Null until `_init` lands. The screen renders nothing selectable while it
  /// is null, which at 0.9 ms after the store load is a state gone before or
  /// during the first frame.
  ///
  /// S1c's derived rows are this field's first READERS — the size options from
  /// its keys, the chips from `_buckets[_config]`. S2 adds a second: Play's
  /// enablement guard.
  // ignore: unused_field
  Map<GridConfig, Set<Difficulty>>? _buckets;

  /// A mount failure, held and rendered rather than swallowed (§2.2).
  Object? _initError;

  @override
  void initState() {
    super.initState();
    // ⛔ UNAWAITED, AND `initState` IS NOT ASYNC — the framework calls it
    // synchronously. The idiom is Splendid's `_reloadSavedGame`: kick off, then
    // `setState` when it lands, `mounted`-guarded.
    //
    // ⛔ NOT A `FutureBuilder`, and the reasons are structural: this codebase
    // contains no `FutureBuilder` idiom anywhere; the loader has to be a field
    // regardless, so a builder would own nothing; and the loading branch a
    // builder forces into `build` is precisely the sub-frame window §4.2 says
    // must not be dressed up as a designed surface.
    _init();
  }

  /// Resolve the store, the loader and the availability Map (§2.1).
  ///
  /// ⚠️ NO `WidgetsFlutterBinding.ensureInitialized()` HERE, unlike
  /// `main_g3_debug.dart` and `main_measure.dart`. Those run their work BEFORE
  /// `runApp`; this runs in `initState`, after, where `runApp` has already
  /// brought the binding up. Named because the files read as inconsistent
  /// otherwise.
  ///
  /// ⛔ AND NO TIMEOUT, unlike those two — the asymmetry is deliberate. An
  /// unbounded await before `runApp` is the black-screen-before-first-frame
  /// hazard, which is why they bound theirs. This screen has ALREADY PAINTED: a
  /// wedged platform channel degrades to "the controls never arrive", which is
  /// the state §4.2 already describes. Adding a timeout would mean designing a
  /// timeout-distinct error surface for a failure with no evidence behind it.
  Future<void> _init() async {
    try {
      final PoolLoader loader;
      final injected = widget.loader;
      if (injected != null) {
        // A test's loader arrives whole — no store load, no asset bundle.
        loader = injected;
      } else {
        final store = await PrefsSeenStateStore.load();
        loader = PoolLoader(source: AssetPackSource(), seen: store);
      }

      final buckets = await loader.availableBuckets();

      // ⛔ AFTER THE AWAIT, BEFORE THE `setState` — and the analyzer wants the
      // same line correctness does. A `setState` on a disposed State throws.
      if (!mounted) return;
      setState(() {
        _loader = loader;
        _buckets = buckets;
      });
    } catch (error) {
      // ⛔ CAUGHT AND RENDERED, BECAUSE THE DEFAULT IS THE WORST OUTCOME (§2.2).
      // An unhandled error in an unawaited `initState` future does NOT crash the
      // app — it logs to a console nobody has attached and leaves this screen in
      // its pre-resolve state FOREVER, showing a player controls that never
      // arrive with no signal at all.
      if (!mounted) return;
      setState(() => _initError = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    // ── §7.1 — THE BANNER'S STRUCTURAL SLOT: A COMMENT AND A LAYOUT RULE,
    // NOT A WIDGET. ⛔ There is deliberately NO empty `bottomNavigationBar` and
    // NO reserved-height box: a placeholder that renders nothing is dead code,
    // and an anchored/adaptive AdMob banner's height is not knowable in advance,
    // so any reserved number would be wrong.
    //
    // WHERE IT GOES WHEN THE AD CHUNK LANDS: `Scaffold.bottomNavigationBar`,
    // wrapped `SafeArea(top: false)`, exactly as Splendid does it — and for its
    // two reasons, both of which still bind here:
    //
    //   1. A banner appended as the body Column's last child would be the
    //      immediate neighbour of the primary button — one thumb-overshoot from
    //      an accidental tap, which CLAUDE.md's ad rules forbid. As
    //      `bottomNavigationBar` it is laid out BELOW the body, so the body's
    //      SafeArea and its 24 padding terminate above it.
    //   2. `bottomNavigationBar` does NOT auto-inset, and Flutter's targetSdk 36
    //      means Android 15+ force-enables edge-to-edge — without `SafeArea` the
    //      banner sits under the gesture pill. Only the bottom inset is its
    //      business, hence `top: false`.
    //
    // ⭐ THE RULE THIS FILE OBEYS TODAY, AND ALL IT COSTS: Play stays the LAST
    // child of the body Column with nothing appended below it. Zero shipped
    // pixels, and the retrofit never has to re-cut the layout.
    //
    // ⛔ PLAIN `Scaffold` — see the AppBackground departure at the top of this
    // file.
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _initError != null
              ? _MountErrorSurface(error: _initError!)
              : _body(cs),
        ),
      ),
    );
  }

  /// The chooser proper.
  ///
  /// ⚠️ WHAT IT RENDERS WITH `_buckets == null` IS AN ABSENCE, NOT A SPINNER
  /// (§4.2): the header, the two section labels, and Play present-and-disabled.
  /// At 0.9 ms after the store's 2.4-6.0 ms this state is gone before or during
  /// the first frame, and a spinner that appears and vanishes inside one frame
  /// is worse than nothing — it is a flash the player reads as jank. ⛔ IT MUST
  /// NOT GROW: §1.1 closed it as a formality, and anything richer is optimising
  /// a window nobody can see.
  Widget _body(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        // TODO(amit): the wordmark and subtitle strings are PLACEHOLDERS. The
        // real copy is a product call (SELECTION_SCREEN_DESIGN.md §7) and must
        // not gate the build; the SHAPE below is what ports.
        //
        // ⛔ SPLENDID'S HEADER ICON ROW DOES NOT PORT — Rules, Statistics and
        // Settings do not exist here. With the icons gone the wordmark no longer
        // shares a Row, so Splendid's `Expanded` + `CrossAxisAlignment.center`
        // machinery goes with them. The `FittedBox` stays: its job is scaling a
        // long wordmark down on a narrow phone, which is independent of the
        // icons and survives whatever copy Amit lands on.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            'Killer Sudoku',
            maxLines: 1,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
        ),
        Text(
          'Choose your puzzle',
          style: TextStyle(fontSize: 17, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 36),
        _SectionLabel(text: 'GRID SIZE', color: cs.onSurfaceVariant),
        const SizedBox(height: 12),
        // ⛔ THE GRID-SIZE ROW LANDS AT S1c — a `Row` of `Expanded` `SizeOption`s
        // built from `_buckets!.keys` sorted on `size`, NEVER from two hardcoded
        // options. Nothing renders here in S1b.
        const SizedBox(height: 36),
        _SectionLabel(text: 'DIFFICULTY', color: cs.onSurfaceVariant),
        const SizedBox(height: 12),
        // ⛔ THE CHIP `Wrap` LANDS AT S1c — `_buckets![_config]` sorted on
        // `Difficulty.index`. That one line is what replaces Splendid's
        // `_difficulties9x9` / `_difficulties6x6`. Nothing renders here in S1b.
        const Spacer(),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            // ⛔ FLAT `null` THROUGHOUT S1 — Splendid's `_starting ? null :
            // _onPlay` arrives whole at S2, with `_starting` and the handler.
            // The button RENDERS so the layout is final and so §4.2's "Play
            // present and disabled" is a real, testable state; it does nothing.
            onPressed: null,
            style: ElevatedButton.styleFrom(
              backgroundColor: cs.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Play',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }
}

/// A section heading — `GRID SIZE`, `DIFFICULTY`.
///
/// Extracted only because the two are identical down to the letter spacing;
/// Splendid repeats the `TextStyle` at both sites.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: color,
        letterSpacing: 1,
      ),
    );
  }
}

/// §2.2's terminal mount-failure surface — visible, and deliberately RETRY-FREE.
///
/// ⛔ NO RETRY BUTTON. Everything that can throw here is a BUILD DEFECT, not a
/// runtime condition: `PrefsSeenStateStore.load()` on a platform-channel
/// failure, or `availableBuckets()` with a `FormatException` on a malformed
/// manifest or a `PackNotFoundException` if `assets/pool/manifest.json` is not
/// in the bundle. The pool is a bundled asset and `app/test/pool/` already
/// guards its presence at build time, so retrying a missing asset never
/// succeeds and a retry button would promise a recovery that cannot happen.
///
/// ⛔ IT IS NOT A DESIGNED ERROR EXPERIENCE AND MUST NOT GROW INTO ONE. Its
/// whole job is to fail visibly instead of hanging.
class _MountErrorSurface extends StatelessWidget {
  const _MountErrorSurface({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'The puzzle pool could not be read.',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'This is a build defect rather than something that went wrong just '
          'now, so there is nothing to retry.',
          style: TextStyle(fontSize: 15, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        // ⭐ SELECTABLE, the reason `main_g3_debug.dart` gives for its own error
        // path: you cannot copy from a device console, and the asset key inside
        // a PackNotFoundException IS the diagnosis.
        SelectableText(
          '$error',
          style: TextStyle(
            fontSize: 14,
            fontFamily: 'monospace',
            color: cs.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
