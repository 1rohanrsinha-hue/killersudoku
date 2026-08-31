// The screen that chooses a puzzle: it mounts, resolves what the pool can
// serve, derives the grid-size options and difficulty chips from that answer,
// seeds a selection, re-validates it when the geometry changes, pushes the
// settings screen from a header gear, and fails visibly if the pool cannot be
// read.
//
// COPY-ADAPTED from Splendid's `SelectionScreen` / `_SelectionScreenState` (its
// app/lib/main.dart, 2627-3264 at e73e5c3) per docs/TRANSFER_MANIFEST.md's
// copy-clean mechanism, and grounded on docs/SELECTION_SCREEN_DESIGN.md — §2.1
// (mount), §2.2 (mount failure), §3 (the loader's home), §4.1-4.2 (state, and
// what renders before the pool answers), §4.3-4.4 (the seed and the one
// preference rule), §5.1-5.2 (the derived lists and re-validation) and §7
// (layout).
//
// ⚠️ THE GEAR IS THE ONE BEHAVIOUR WITH NO § BEHIND IT. No
// SETTINGS_SCREEN_DESIGN.md exists and no section of SELECTION_SCREEN_DESIGN.md
// covers a settings entry point — §7 records only that Splendid's three-icon
// header row does not port. Its reasoning is at the gear itself and in
// `ff8bf27`'s message, which is the whole of its anchoring.
//
// ⭐ PLAY IS LIVE: `_onPlay` guards against re-entrancy, resolves the stored
// game settings, serves from the held loader, discharges the non-null-solution
// seam and pushes `GameScreen` — with `push`, never `pushReplacement`, so the
// platform's back gesture stays the exit from a finished game. The button is
// AVAILABILITY-GATED rather than merely re-entrancy-gated: disabled until the
// pool answers and the selected pair is one the pool can serve.
//
// ══════════════════════════════════════════════════════════════════════════
// ⭐ THE BODY IS WRAPPED IN `AppBackground`, WHICH IS §7's CHAIN AS DESIGNED:
// `AppBackground` → `SafeArea` → `Padding(24)` → `Column`. It was deferred
// while no wallpaper JPG shipped — a non-`none` `appWallpaperNotifier` would
// have made `AppBackground` call `Image.asset` on a missing file — and the
// appearance rung shipped the images and the `assets/wallpapers/` pubspec
// entry, which is what closed that gap.
//
// ⛔ AND IT IS NOT DECORATION: `AppBackground` ALSO SUPPLIES THIS SCREEN'S
// SYSTEM-BAR OVERLAY STYLE. Its `AnnotatedRegion` covers screens WITHOUT an
// `AppBar`, which this is, and it wraps the no-wallpaper branch too — so
// removing the wrap would not merely stop painting a photo, it would leave the
// status and navigation bars unstyled, which is the shipped bug Splendid's
// `appOverlayStyle` doc comment records. **A screen that later grows an
// `AppBar` inherits the opposite obligation** and must pass `appOverlayStyle`
// to it directly, as `SettingsScreen` does.
//
// ⚠️ `widget_test.dart` SETS `appWallpaperNotifier.value` TO A REAL WALLPAPER
// AT THREE SITES AND PUMPS `SudokuApp`, so those tests now render an actual
// JPG through this screen rather than selecting a theme against a screen that
// painted nothing. That is the intended consequence, not a side effect.
// ══════════════════════════════════════════════════════════════════════════

// `visibleForTesting` arrives via material.dart's foundation re-export; a
// separate foundation import fires `unnecessary_import`.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import '../app_background.dart';
import '../app_identity.dart';
import '../auth/auth_service.dart';
import '../auth/feature_gate.dart';
import '../auth/user_scope.dart';
import '../difficulty_label.dart';
import '../persistence/saved_game.dart';
import '../persistence/saved_game_store.dart';
import '../pool/asset_pack_source.dart';
import '../pool/seen_state_store_prefs.dart';
import '../settings/game_settings_store.dart';
import 'game_screen.dart';
import 'selection_controls.dart';
import 'settings_screen.dart';
import 'statistics_screen.dart';

/// The home screen: pick a grid size and a difficulty, then play.
class SelectionScreen extends StatefulWidget {
  const SelectionScreen({
    super.key,
    this.loader,
    this.userScope,
    this.accountEmail,
  });

  /// The account whose saved game this screen offers to resume. **Tests only** —
  /// production passes nothing and the scope resolves through
  /// `currentUserScope()`.
  ///
  /// ⭐ THE SAME OPTIONAL-NULLABLE SHAPE AS [loader], and for the same reason:
  /// supplied means test, null means production. ⛔ OPTIONAL, NOT REQUIRED — a
  /// required parameter would force edits at construction sites that never
  /// mount and so never resolve a scope.
  final String? userScope;

  /// The signed-in account's email, threaded into the [SettingsScreen] push.
  /// **Tests only** — production passes nothing and it resolves through
  /// [AuthService].
  ///
  /// ⛔ IT EXISTS BECAUSE THE GEAR PUSHES A SCREEN THAT RESOLVES AN IDENTITY.
  /// `SettingsScreen.initState` reads `AuthService().currentUser`, which throws
  /// under `flutter_test`, so a test that taps the gear mounts a screen it never
  /// constructed and cannot supply a seam to. Threading it from here is the same
  /// fix [userScope] already applies to the `GameScreen` and `StatisticsScreen`
  /// pushes.
  ///
  /// ⛔ BUT IT IS CONSUMED AT THE PUSH, NOT AT MOUNT, AND THAT ASYMMETRY WITH
  /// [userScope] IS THE POINT RATHER THAN AN INCONSISTENCY. [userScope] is used
  /// during `initState` (the saved-game read), so it resolves there. This is
  /// used only when the gear is tapped, so it resolves there. **Resolving it at
  /// mount was tried and was wrong**: this screen never displays, stores or
  /// reads the email, so a mount-time read made every unrelated pump of this
  /// screen depend on Firebase and broke a launch test that has nothing to do
  /// with settings.
  ///
  /// ⭐ THE RULE THAT GENERALISES: resolve an identity WHERE IT IS USED, as
  /// early as that path allows, and never inside something that swallows. Not
  /// "resolve everything at mount".
  ///
  /// ⚠️ THIS IS THE SECOND IDENTITY VALUE THREADED THROUGH THESE PUSHES, both
  /// sourced from `FirebaseAuth.currentUser`. A third would justify collapsing
  /// them into one identity object; two does not, and inventing one inside a
  /// port commit would be scope creep. **Recorded so the consolidation point is
  /// recognised when it arrives rather than discovered.**
  final String? accountEmail;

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

class _SelectionScreenState extends State<SelectionScreen>
    with WidgetsBindingObserver {
  // ── §4.1's inventory — COMPLETE AS OF S2a, every field with a reader ──────
  //
  // ⚠️ THE FIELDS ARRIVED WITH THEIR READERS, ONE COMMIT AT A TIME. Dart reports
  // a private field that is never read (`unused_field`), which is a warning and
  // therefore an analyze-0 failure, so the inventory could not be front-loaded
  // whole. S2a is where the last two land: `_starting` is written by `_onPlay`
  // and read by Play's enablement, and `_loader` finally gets its first reader.
  //
  // ⚠️ AN IGNORE THAT SHOULD GO LOOKS EXACTLY LIKE ONE THAT SHOULD STAY, AND
  // THAT IS WHY THE DELETION RODE IN THE SAME COMMIT AS THE READER. An
  // UNNECESSARY ignore is SILENT in analyze — it does not fail, it rots as false
  // documentation, and nothing mechanical would have caught it. `_buckets` lost
  // its ignore at S1c the moment the derived rows read it; `_loader` loses its
  // here, for the same reason and in the same breath.

  /// The one loader, built at mount and kept for this screen's life (§3).
  ///
  /// ⛔ NOT CONSTRUCT-PER-TAP. The screen must already hold a loader at mount
  /// because that is what answers `availableBuckets()`; building a SECOND one
  /// per tap while this one is still alive would be stranger, not simpler.
  ///
  /// ⭐ `_onPlay` IS THIS FIELD'S FIRST READER, as of S2a — and it serves every
  /// game through this exact instance, which is what makes a repeat game in the
  /// same tier cost ~0 ms instead of re-reading up to 81 packs.
  PoolLoader? _loader;

  /// What the pool can serve — the whole availability guard (§4.2).
  ///
  /// Null until `_init` lands. The screen renders nothing selectable while it
  /// is null, which at 0.9 ms after the store load is a state gone before or
  /// during the first frame.
  ///
  /// ⭐ ITS READERS ARRIVED AT S1c AND THE `// ignore: unused_field` WENT WITH
  /// THEM: the size options come from its keys and the chips from
  /// `_buckets[_config]`, so it is read on every build. ⭐ THE THIRD READER THIS
  /// COMMENT PREDICTED HAS LANDED — Play's enablement guard (S2a), which is what
  /// makes the button availability-aware rather than merely re-entrancy-aware.
  Map<GridConfig, Set<Difficulty>>? _buckets;

  /// The chosen geometry — ⛔ a `GridConfig`, never Splendid's `int _gridSize`.
  ///
  /// That type change is `AVAILABLE_BUCKETS_DESIGN.md` §1.2 landing: the Map is
  /// keyed by `GridConfig` and `serve` takes one, so the
  /// `_gridSize == 9 ? classic9() : six()` construction Splendid performs at two
  /// sites disappears entirely. Keeping an `int` would reintroduce geometry
  /// arithmetic in widget code, which invariant #4 exists to prevent.
  ///
  /// Null until the seeding runs (§4.3) — ⛔ never a field initialiser.
  GridConfig? _config;

  /// The chosen tier. Null until the seeding runs (§4.3), for the same reason.
  Difficulty? _tier;

  /// A tap is in flight — the re-entrancy guard (§2.3).
  ///
  /// ⭐ WRITTEN AND READ IN TWO PLACES THAT MUST AGREE: `_onPlay` sets it before
  /// its first await and clears it on BOTH exits, and Play's enablement reads it
  /// so the button greys while a serve is running. ⛔ The greying is the
  /// COSMETIC half — the guard that actually prevents a double-tap is the
  /// `if (_starting) return;` at the top of `_onPlay`, because a second tap
  /// dispatched before the frame rebuilds still reaches the handler.
  bool _starting = false;

  /// A mount failure, held and rendered rather than swallowed (§2.2).
  ///
  /// ⛔ IT DOES NOT, AND MUST NOT, COVER A MISSING SCOPE. [_scope] is resolved
  /// before `_init()` runs precisely so a scope failure escapes this surface
  /// instead of being rendered as one. A scope that cannot be resolved is a
  /// programming error at the call site, not a runtime condition the player can
  /// be shown.
  Object? _initError;

  /// The account this screen's saved-game reads and clears are scoped to.
  ///
  /// ⛔ RESOLVED IN `initState` BEFORE `_init()`, AND HELD — deliberately NOT a
  /// getter re-evaluated per call, which is the port source's shape. Two
  /// reasons, both specific:
  ///
  ///   OBSERVABILITY  see the ordering note in `initState` and [_initError]: a
  ///                  scope resolved inside `_init`'s try would be absorbed into
  ///                  a rendered error surface with the suite still green.
  ///   CORRECTNESS    signing out does not unmount this screen for the 400ms of
  ///                  `AuthGate`'s crossfade, and `currentUser` is already null
  ///                  in that window. A re-evaluated getter would return
  ///                  `kGuestScope` mid-session and clear the WRONG account's
  ///                  saved game. *(`user_scope.dart` records the same hazard
  ///                  from the other end: do not resolve a scope for a teardown
  ///                  that runs after the Auth user is gone.)*
  late final String _scope;

  /// The seen-state store, kept so the lifecycle handler can flush it.
  ///
  /// ⛔ NULL WHENEVER A LOADER IS INJECTED. `_init` builds this only on the
  /// production branch; a test that supplies `widget.loader` skips the store
  /// entirely, which is what makes those tests independent of
  /// `shared_preferences`. The flush is therefore null-guarded, not asserted.
  PrefsSeenStateStore? _seenStore;

  /// The resumable save, or null when there is none.
  ///
  /// ⚠️ NULL ALSO MEANS "CORRUPT". `SavedGameStore.load()` returns null on both
  /// absent and unreadable, clearing the key in the second case — so this screen
  /// needs no parse-failure branch. Splendid's `_onResume` has one only because
  /// its difficulty arrives as a String.
  SavedGame? _savedGame;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // ⛔ RESOLVED FIRST, AND THE ORDER RELATIVE TO `_init()` IS THE WHOLE POINT.
    // `_init` ends in a bare `catch` that routes any throw into `_initError` and
    // renders a terminal surface. A scope resolved INSIDE that try would be
    // absorbed by it: the suite would stay green while the screen silently
    // showed an error, which is the exact silent-degradation this must not have.
    // Resolved here it throws synchronously out of `initState`, `pumpWidget`
    // rethrows, and no `catch` in this file can swallow it. See [_scope].
    // ⛔ AND `accountEmail` IS DELIBERATELY *NOT* RESOLVED HERE. It briefly was,
    // and that was a read at the wrong layer: this screen never displays, stores
    // or reads the email — it only hands it to a push that may never happen — so
    // resolving it at mount made every unrelated pump of this screen depend on
    // Firebase. It resolves in the gear's builder instead. See [accountEmail].
    _scope = widget.userScope ?? currentUserScope();
    _reloadSavedGame();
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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Flushes the seen-state store when the app backgrounds.
  ///
  /// ⭐ THIS IS THE FLUSH DEFERRED FROM COMMIT 3, WIRED WHERE THE STORE ACTUALLY
  /// LIVES. `PrefsSeenStateStore.flush`'s own doc asks for "a Phase 4 lifecycle
  /// handler to call on `AppLifecycleState.paused`" — but `GameScreen` does not
  /// own the store, this screen does, which is why the observer went here rather
  /// than being bolted onto the game's handler.
  ///
  /// ⚠️ `paused` ONLY, UNLIKE `GameScreen`'s SPLIT. There is nothing to save on
  /// `inactive` here: the store debounces its own writes and `flush` is about
  /// getting the last stamps down before the process can be killed.
  ///
  /// ⚠️ AND IT IS NULL-TOLERANT BY DESIGN — see [_seenStore]. A test-injected
  /// loader means no store exists, and that must be a no-op rather than a throw.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      final store = _seenStore;
      if (store != null) unawaited(store.flush());
    }
  }

  /// Re-reads the saved game, driving the Resume affordance.
  ///
  /// ⛔ FIRE-AND-FORGET WITH A `mounted` GUARD, WHICH IS SPLENDID'S IDIOM
  /// (`_reloadSavedGame`, its main.dart:2721) AND THE ONE THIS SCREEN ALREADY
  /// USES FOR `_init`. A `FutureBuilder` would own nothing this screen does not
  /// already hold as a field.
  void _reloadSavedGame() {
    SavedGameStore(_scope).load().then((s) {
      if (mounted) setState(() => _savedGame = s);
    });
  }

  /// Resolve the store, the loader and the availability Map (§2.1).
  ///
  /// ⚠️ NO `WidgetsFlutterBinding.ensureInitialized()` HERE, unlike
  /// `main_measure.dart`. That runs its work BEFORE `runApp`; this runs in
  /// `initState`, after, where `runApp` has already brought the binding up.
  /// Named because the files read as inconsistent otherwise.
  ///
  /// ⛔ AND NO TIMEOUT, unlike that one — the asymmetry is deliberate. An
  /// unbounded await before `runApp` is the black-screen-before-first-frame
  /// hazard, which is why it bounds its own. This screen has ALREADY PAINTED: a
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
        // Held so [didChangeAppLifecycleState] can flush it — see [_seenStore].
        _seenStore = store;
        loader = PoolLoader(source: AssetPackSource(), seen: store);
      }

      final buckets = await loader.availableBuckets();

      // ⛔ AFTER THE AWAIT, BEFORE THE `setState` — and the analyzer wants the
      // same line correctness does. A `setState` on a disposed State throws.
      if (!mounted) return;
      setState(() {
        _loader = loader;
        _buckets = buckets;
        // ── §4.3 — THE INITIAL SELECTION, SEEDED FROM THE MAP ──────────────
        //
        // ⛔ NOT FIELD INITIALISERS. Splendid defaults `_gridSize = 9` and
        // `_difficulty = Difficulty.medium` before it knows anything, and a
        // default chosen before the Map is in hand presumes an availability
        // nothing has confirmed. §4.2 renders nothing selectable anyway, so
        // there is no window in which a pre-seeded value would be visible — it
        // buys nothing and risks a selection the pool cannot serve.
        final config = _seedConfig(buckets);
        _config = config;
        _tier = _preferred(buckets[config]!, Difficulty.medium);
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
    // ⭐ `AppBackground` WRAPS THE BODY — see the note at the top of this file
    // for what it paints and for the system-bar style it carries.
    //
    // ⚠️ IT SITS INSIDE THE `Scaffold` AND OUTSIDE THE `SafeArea`, WHICH IS THE
    // ONLY ORDER THAT WORKS. The wallpaper must reach the physical screen edges
    // — under the status bar and the gesture pill — while the CONTENT stays
    // inside the insets. Swapping them would inset the photo and leave bands of
    // scaffold colour at top and bottom.
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _initError != null
                ? _MountErrorSurface(error: _initError!)
                : _body(context, cs),
          ),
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
  Widget _body(BuildContext context, ColorScheme cs) {
    // ⚠️ READ ONCE INTO A LOCAL, so the two derived rows cannot disagree about
    // whether the Map has landed and the null gate is expressed in one place.
    // A `null` here is §4.2's pre-resolve state: both rows are simply ABSENT,
    // which is the honest form of it — not a spinner, and not an empty box.
    final buckets = _buckets;

    // ── §4.2 + AVAILABLE_BUCKETS_DESIGN.md §8 — PLAY'S ENABLEMENT ────────────
    //
    // ⛔ NOT `_starting ? null : _onPlay`, WHICH IS WHAT SPLENDID WRITES AND WHAT
    // THIS FILE USED TO PROMISE. That form enables Play on the PRE-RESOLVE
    // FRAME, where `_starting` is false and there is nothing to play yet — §4.2
    // requires Play "present and disabled" there, and T1 asserts exactly that.
    //
    // ⭐ THIS IS `_buckets`' THIRD READER, the one its own doc predicted, and it
    // is availability-aware because `AVAILABLE_BUCKETS_DESIGN.md` §8 says Play
    // is "enabled only when the current pair is in the Map".
    //
    // ⚠️ IT DOES NOT MAKE `_onPlay`'s OWN CHECK REDUNDANT. §6.1 calls that one
    // belt-and-braces BEHIND the chip list; both read the same Map, so they can
    // only ever be wrong together, and neither is a type-level guarantee.
    final config = _config;
    final tier = _tier;
    final canPlay = !_starting &&
        buckets != null &&
        config != null &&
        tier != null &&
        (buckets[config]?.contains(tier) ?? false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        // TODO(amit): the wordmark and subtitle strings are PLACEHOLDERS. The
        // real copy is a product call (SELECTION_SCREEN_DESIGN.md §7) and must
        // not gate the build; the SHAPE below is what ports.
        //
        // ⛔ SPLENDID'S HEADER ICON ROW STILL DOES NOT PORT WHOLE — RULES DOES
        // NOT EXIST HERE. ⚠️ THIS READ "Rules and Statistics do not exist here"
        // AND IS NARROWED RATHER THAN DELETED: ST5 added Statistics, so half the
        // claim went stale and the other half did not. Deleting the whole
        // comment to fix the stale half would discard a live constraint, which
        // is the failure mode this project names as its widest surface.
        //
        // What ports is STATISTICS AND SETTINGS, in Splendid's own order
        // (its row runs Rules, Statistics, Settings), so the wordmark shares a
        // TWO-ACTION `Row` rather than Splendid's three-icon one: the wordmark
        // takes the `Expanded` so it keeps every pixel left of the actions, and
        // `CrossAxisAlignment.center` sits it against their 40pt boxes. The
        // `FittedBox` stays, now inside that `Expanded`: its job is scaling a
        // long wordmark down on a narrow phone, which is independent of the
        // icons and survives whatever copy Amit lands on.
        //
        // ⏸ AND THAT JOB IS NOW LOAD-BEARING RATHER THAN SPARE, WHICH IS OWED A
        // DEVICE CHECK. A second action takes another 40pt off the wordmark's
        // available width. The `FittedBox` absorbs it BY DESIGN — but that is
        // reasoning, not a measurement, and the narrow-phone pass has not been
        // run. ⛔ Recorded as OWED, not asserted green; it is not a gate on this
        // commit, and it belongs with the on-device items this project already
        // carries.
        //
        // ⚠️ THE GEAR IS THE ONLY SETTINGS ENTRY POINT, AND `GameScreen`
        // DELIBERATELY HAS NONE. That screen reads all five settings at
        // CONSTRUCTION (`_onPlay` threads them in), so a mid-game write could
        // not reach the live board — Splendid's screen takes an `inGame` flag
        // and greys its budget dropdowns for exactly that reason, and offering
        // the surface only where it can take effect is the same rule without
        // the flag.
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  // ⭐ THE CONST, NOT A LITERAL, AS OF A7. Both wordmarks the
                  // player can see — this one and the login screen's — now
                  // resolve from `app_identity.dart`, so the pending rename is
                  // one edit. The `TODO(amit)` above still stands: the NAME is
                  // undecided, only its single source is settled.
                  kAppDisplayName,
                  maxLines: 1,
                  style: TextStyle(
                    // ⭐ THE WORDMARK FACE (P5), matching Splendid's selection
                    // header. Bundled at weight 700 only — see `pubspec.yaml`.
                    fontFamily: 'Fraunces',
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
            // ⭐ STATISTICS SITS BEFORE SETTINGS, WHICH IS SPLENDID'S OWN ORDER
            // — its header runs Rules, Statistics, Settings, and dropping the
            // one Killer does not have leaves this pair in the same sequence.
            //
            // ⚠️ THE VOCABULARY IS THE GEAR'S, MATCHED FIELD FOR FIELD, and the
            // gear's is `game_screen.dart`'s pause button. A third member of one
            // vocabulary rather than a second style.
            //
            // ⛔ UNGATED BY `_buckets` AND BY `_starting`, LIKE THE GEAR — the
            // button is always enabled. ⚠️ BUT THE HANDLER GUARDS ON THE LOADER,
            // AND THAT IS NOT THE SAME THING AS GATING THE BUTTON. `_loader` and
            // `_buckets` are assigned in ONE `setState` in `_init`, so "before
            // the pool answers" is exactly "before there is a loader to hand
            // over" — and `StatisticsScreen` takes a NON-NULL one. A tap inside
            // that window is a no-op rather than a disabled control, which keeps
            // the enablement identical to the gear's while staying type-safe.
            //
            // ⚠️ THE GUARD IS UNTESTED, AND THE REASON IS MEASURED. The window
            // is one `availableBuckets()` call — sub-frame at M2's 0.9 ms — and
            // narrower than a `flutter_test` frame: `pumpWidget`'s own await
            // flushes the microtasks `_init` resolves on, so a tap dispatched
            // afterwards already finds a loader. `selection_screen_test.dart`
            // asserts the ENABLEMENT on the pre-resolve frame and records why it
            // cannot assert the no-op. The guard stays because the field is
            // nullable and `StatisticsScreen` takes a non-null loader — a type
            // obligation, not a defensive habit.
            //
            // ⭐ IT HANDS OVER THE LOADER THIS SCREEN ALREADY HOLDS. That is
            // §3's one-loader decision reaching a second consumer rather than
            // being re-opened: no second loader is built, and the statistics
            // screen answers from a manifest this one has already parsed.
            IconButton(
              icon: const Icon(Icons.bar_chart_rounded),
              color: cs.onSurfaceVariant,
              iconSize: 24,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              tooltip: 'Statistics',
              onPressed: _onStatistics,
            ),
            IconButton(
              icon: const Icon(Icons.settings_rounded),
              color: cs.onSurfaceVariant,
              iconSize: 24,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              tooltip: 'Settings',
              // ⚠️ `push`, AND THE ROUTE IS NAMED, matching `_onPlay`'s
              // `name: 'game'`. Popping back returns to a live selection
              // screen, which is also what lets the next Play tap read what the
              // settings screen just wrote — `GameSettingsStore` is
              // construct-and-discard, so `_onPlay`'s own `load()` sees it with
              // no invalidation wiring anywhere.
              //
              // ⛔ UNGATED BY `_buckets`, UNLIKE PLAY — the settings are
              // readable and writable whether or not the pool ever answered.
              // ⚠️ And on the mount-failure path the gear cannot render at all:
              // `build` swaps the WHOLE body for `_MountErrorSurface`, and the
              // gear lives in `_body`, which is the branch not taken.
              //
              // ⚠️ UNGATED BY `_starting` TOO, WHICH LEAVES ONE ORDERING WORTH
              // KNOWING RATHER THAN ONE ARGUED SAFE: tapping the gear while a
              // serve is in flight pushes settings, and the serve then pushes
              // the game ON TOP of it — selection → settings → game, so popping
              // the game lands on settings rather than here. Nothing is
              // corrupted, and the window is essentially one serve, which
              // SELECTION_SCREEN_DESIGN.md §1.1 measures under 50 ms on iOS
              // (Android is measured-owed, its §1.3). It is behaviour, not an
              // impossibility.
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  settings: const RouteSettings(name: 'settings'),
                  // ⛔ RESOLVED HERE, AT THE PUSH, NOT AT MOUNT — and the
                  // difference is not stylistic. This is the ONLY path that
                  // needs the email, so resolving it in `initState` made every
                  // pump of this screen reach `FirebaseAuth` for a value it
                  // never uses, breaking tests that have nothing to do with
                  // settings. `??` short-circuits, so a supplied email never
                  // touches `AuthService`.
                  //
                  // ⚠️ AN UNSEAMED TAP STILL FAILS LOUDLY: there is no
                  // `try`/`catch` on this path, so the throw reaches the
                  // framework and the test sees it. The failure moves from
                  // mount-time to tap-time; it does not go quiet.
                  builder: (_) => SettingsScreen(
                    accountEmail:
                        widget.accountEmail ?? AuthService().currentUser?.email,
                  ),
                ),
              ),
            ),
          ],
        ),
        Text(
          'Choose your puzzle',
          style: TextStyle(fontSize: 17, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 36),
        _SectionLabel(text: 'GRID SIZE', color: cs.onSurfaceVariant),
        const SizedBox(height: 12),
        if (buckets != null) _sizeOptions(buckets),
        const SizedBox(height: 36),
        _SectionLabel(text: 'DIFFICULTY', color: cs.onSurfaceVariant),
        const SizedBox(height: 12),
        if (buckets != null) _difficultyChips(buckets),
        const Spacer(),
        // ── THE RESUME AFFORDANCE — ABOVE PLAY, PRESENT ONLY WITH A SAVE ──────
        //
        // ⛔ AN ACCEPTED CORNER, RECORDED RATHER THAN FIXED: this button lives in
        // `_body`, and a mount failure swaps the WHOLE body for
        // `_MountErrorSurface` — so a resumable save is unreachable while the
        // pool cannot be read, even though `resumeFrom` carries its own puzzle
        // and would not need the pool. That is accepted, not overlooked. Everything
        // reaching that surface is a BUILD DEFECT (its own doc says so and forbids
        // growing it into a designed error experience), and widening it to host a
        // Resume button would be exactly that growth.
        if (_savedGame != null) ...[
          SizedBox(
            width: double.infinity,
            height: 56,
            child: _ResumeButton(
              saved: _savedGame!,
              onPressed: _starting ? null : _onResume,
            ),
          ),
          const SizedBox(height: 12),
        ],
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            // ⭐ LIVE AS OF S2a. The derivation and the reason it is not
            // Splendid's `_starting ? null : _onPlay` are at the top of this
            // method. ⚠️ PLAY SERVES BUT GOES NOWHERE: the solution seam and the
            // push are S2b, so a successful tap consumes a puzzle and shows
            // nothing. Deliberate, and named in S2a's commit message.
            onPressed: canPlay ? _onPlay : null,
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

  /// §5.1's first derived list — one option per geometry the pool carries.
  ///
  /// ⛔ FROM THE MAP'S KEYS, NEVER A HARDCODED PAIR. Splendid writes
  /// `_SizeOption(size: 6, …)` and `_SizeOption(size: 9, …)` literally into a
  /// `Row`; deriving from the keys is what stops the screen re-declaring half of
  /// what it just derived (`AVAILABLE_BUCKETS_DESIGN.md` §8).
  ///
  /// ⚠️ A `Row` of `Expanded`s is right for the two geometries the pool ships
  /// and would read badly past about three. Stated so a third geometry is a
  /// layout decision someone makes, not a silent cramping.
  Widget _sizeOptions(Map<GridConfig, Set<Difficulty>> buckets) {
    final configs = buckets.keys.toList()
      ..sort((a, b) => a.size.compareTo(b.size));
    return Row(
      children: [
        for (final (index, config) in configs.indexed) ...[
          if (index != 0) const SizedBox(width: 12),
          Expanded(
            child: SizeOption(
              config: config,
              // Value equality on (boxRows, boxCols) — `GridConfig` defines
              // `operator ==`, which is also what makes it a legal Map key.
              selected: config == _config,
              onTap: () => _onGridSizeChanged(config),
            ),
          ),
        ],
      ],
    );
  }

  /// §5.1's second derived list — the tiers this geometry can serve.
  ///
  /// ⭐ `buckets[_config]` IS THE SINGLE LINE THAT REPLACES `_difficulties9x9`
  /// AND `_difficulties6x6`.
  ///
  /// ⚠️ THE SORT IS THE CALLER'S JOB BY DESIGN. `availableBuckets()` returns a
  /// `Set<Difficulty>`, unordered because the manifest's entry order is a build
  /// artifact rather than a difficulty ranking; `tier_table.dart` documents the
  /// enum's ordinal as meaningful (easiest → hardest), so the ordinal is what
  /// the chips are sorted on. Returning a `List` from the engine to fake an
  /// order the manifest does not carry was rejected there for this reason.
  Widget _difficultyChips(Map<GridConfig, Set<Difficulty>> buckets) {
    final tiers = (buckets[_config] ?? const <Difficulty>{}).toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final tier in tiers)
          DifficultyChip(
            difficulty: tier,
            selected: tier == _tier,
            onTap: () => setState(() => _tier = tier),
          ),
      ],
    );
  }

  /// The grid-size tap — sets the geometry and RE-VALIDATES the tier (§5.2).
  ///
  /// ⛔ SPLENDID'S 6×6-EXPERT FIXUP IS DEAD AND MUST NOT PORT. Its
  /// `_onGridSizeChanged` demotes a selected Expert to Hard when the player
  /// switches to 6×6 — a second expression of a rule its `_difficulties6x6` list
  /// already expressed by omission. Under a derived list Expert is never offered
  /// on either geometry, so the fixup has nothing to correct. ⭐ WHAT REPLACES
  /// IT IS THE LINE BELOW, AND IT IS A DIFFERENT JOB: asking the Map whether the
  /// CURRENT tier survives the NEW geometry, whatever either is.
  ///
  /// ⚠️ THREE NULL-ASSERTIONS, EACH JUSTIFIED BY REACHABILITY RATHER THAN BY
  /// FLOW ANALYSIS — Dart never promotes an instance field, so sitting inside
  /// the closure buys nothing. `_buckets!`: written ONCE, null → non-null, and a
  /// `SizeOption` exists only on a frame `_body` built under `buckets != null`,
  /// so no tap reaches here before the Map lands. `[next]!`: `next` came from
  /// `buckets.keys` and `GridConfig`'s value equality is what makes the lookup
  /// hit — ⛔ NOT `?? const {}`, which would turn a guaranteed-present key into a
  /// silent wrong answer, since `_preferred` deliberately has no empty branch.
  /// `_tier!`: seeded in the same `setState` as `_buckets`, and the chip tap's
  /// only other write is non-null.
  void _onGridSizeChanged(GridConfig next) {
    setState(() {
      _config = next;
      // ⭐ `_preferred`'s SECOND CALL SITE — the reason the rule is stated once
      // and this handler was written as a named method rather than a closure.
      _tier = _preferred(_buckets![next]!, _tier!);
    });
  }

  /// The Play tap — §2.3 end to end: guard, settings, serve, seam, push.
  ///
  /// ⚠️ EVERY TAP STAMPS THE SEEN-STATE STORE. `serve` records the puzzle as
  /// served before returning (`docs/STEP8_POOL_LOADER.md` Component 2 — the
  /// stamp is what advances next-unseen), so a tap consumes a puzzle out of the
  /// tier whether or not the player finishes it. ⭐ That is the LRS design
  /// working as specified rather than a leak: the event being recorded is that
  /// the player SAW it, which is the only thing "does this feel like a repeat"
  /// turns on, so solved, abandoned and skipped all stamp identically.
  /// Opens the statistics screen, or prompts for the access it needs.
  ///
  /// ⛔ THE **VIEW** IS GATED AND **RECORDING** IS NOT. `GameScreen` keeps
  /// calling `StatsStore(_scope).recordGameStarted` / `recordGameCompleted`
  /// untouched, so a guest's games are counted under `kGuestScope` exactly as
  /// before — they simply cannot open the screen that displays them. Gating the
  /// write instead would silently discard a guest's whole history, and there is
  /// no migration on sign-in either: new games record under the uid from then
  /// on, and the guest bucket stays where it is.
  ///
  /// ⛔ ACCESS IS RE-RESOLVED AFTER THE PROMPT RATHER THAN READ OFF ITS RETURN
  /// VALUE. The two prompts report success differently — the verify prompt pops
  /// true from its recheck, while the sign-in prompt can end with a signed-in
  /// but UNVERIFIED user, which is not access. Asking the resolver again is the
  /// one question that is correct after either path.
  ///
  /// ⚠️ A DIALOG, NOT AN INLINE ROW, UNLIKE THE WALLPAPER GATE — this entry
  /// point is a single header icon with nowhere to put explanatory copy, so the
  /// prompt has to carry it.
  Future<void> _onStatistics() async {
    // ⛔ THE NULL-LOADER GUARD STAYS FIRST AND IS UNCHANGED — see the tooltip
    // site's own note: `StatisticsScreen` takes a non-null loader, so this is a
    // type obligation, not a defensive habit.
    final loader = _loader;
    if (loader == null) return;

    if (resolveFeatureAccess() != FeatureAccess.allowed) {
      await promptForFeatureAccess(
        context,
        access: resolveFeatureAccess(),
        featureLabel: 'statistics',
      );
      if (!mounted) return;
      if (resolveFeatureAccess() != FeatureAccess.allowed) return;
    }
    if (!mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'statistics'),
        // ⛔ THE SCOPE IS THREADED, NOT RE-RESOLVED. A pushed screen that
        // called `currentUserScope()` itself would be a second resolution site,
        // free to disagree with this one during the sign-out window, and
        // unreachable from a test that injected a scope here. Same rule as the
        // two GameScreen pushes.
        //
        // ⚠️ SO A GUEST WHO SIGNS IN THROUGH THE PROMPT SEES THE **GUEST**
        // BUCKET FOR THE REST OF THIS SCREEN'S LIFE, because `_scope` was
        // resolved in `initState` and is deliberately not re-evaluated. That is
        // the correct trade rather than an oversight: a getter that re-resolved
        // would write a live game into the wrong bucket mid-session, which is
        // the hazard `_scope`'s own declaration exists to prevent. The next
        // launch reads the signed-in bucket.
        builder: (_) => StatisticsScreen(loader: loader, userScope: _scope),
      ),
    );
  }

  Future<void> _onPlay() async {
    // ⛔ THE RE-ENTRANCY GUARD, AND IT WORKS BECAUSE OF WHERE IT SITS. Dart is
    // single-threaded, so a second tap's callback cannot begin until this one
    // yields at its first `await` — the check PLUS the `setState` below, both
    // BEFORE that await, are what actually prevent a double-tap, independent of
    // whether the button has visually re-rendered as disabled.
    if (_starting) return;

    // §2.3's local captures. ⭐ LOCALS PROMOTE WHERE INSTANCE FIELDS NEVER DO,
    // so this handler carries zero null-assertions — no `!` anywhere in it.
    final buckets = _buckets;
    final config = _config;
    final tier = _tier;
    final loader = _loader;
    if (buckets == null || config == null || tier == null || loader == null) {
      return;
    }

    // ⚠️ §6.1's BELT-AND-BRACES CHECK — a RUNTIME guard, and NOT the button's
    // enablement; the two are different things that both live in this commit.
    // ⛔ It does not make `serve`'s `StateError` unreachable: nothing stops a
    // caller passing an unlisted pair, and this reads the same Map the chip list
    // came from, so both guards can only be wrong together. The guard is the
    // screen's discipline, never a type-level guarantee.
    if (!(buckets[config]?.contains(tier) ?? false)) return;

    // ⛔ A FRESH GAME DISCARDS ANY RESUMABLE SAVE, AND THIS IS THE LINE THAT
    // STOPS A GHOST. Without it, starting a new puzzle would leave the previous
    // game's save on disk and the Resume button would offer a board the player
    // has already walked away from. Splendid clears at the same point, before
    // `_starting` (its main.dart:2746).
    //
    // ⚠️ `unawaited` DELIBERATELY: the clear must not delay the serve, and the
    // save is re-read after the push returns anyway.
    unawaited(SavedGameStore(_scope).clear());
    setState(() {
      _starting = true;
      // Drop the affordance immediately — the save it points at is being
      // deleted on the line above, so leaving it up for a frame would offer a
      // Resume that could not work.
      _savedGame = null;
    });
    try {
      // ── SET2 — THE SETTINGS RESOLVE, AND IT GOES BEFORE THE SERVE ──────────
      //
      // ⛔ THE ORDER IS ABOUT THE SIDE EFFECT, NOT THE COST. `serve` STAMPS the
      // seen-state store before it returns (this method's doc comment above), so
      // a tap that serves and THEN fails has consumed a puzzle out of the tier
      // for nothing. Resolving the settings first means a settings failure costs
      // the player nothing at all. ⚠️ THE COST ARGUMENT IS A WASH AND MUST NOT
      // BE CITED AS THE REASON: `_init` has already awaited
      // `PrefsSeenStateStore.load()`, so `SharedPreferences.getInstance()` is
      // resolved process-wide and this is three map reads off an already
      // complete future.
      //
      // ⛔ CONSTRUCT-AND-DISCARD, PER TAP — deliberately NOT a `State` field
      // like `_loader`, and the asymmetry is the design rather than an
      // oversight. `_loader` is held because it MEMOISES (the manifest, and a
      // tier's id list); `GameSettingsStore` is stateless, and its own header
      // records that the per-call read is what makes every `load()` see what was
      // last saved — so a settings screen that writes mid-session needs no
      // invalidation wiring anywhere.
      //
      // ⛔ AND NO `Future.wait` PAIRING IT WITH THE SERVE. It buys nothing
      // measurable against an already-warm read, muddies which future's throw
      // the catch sees, and leaves the other future unawaited on a rejection.
      final settings = await GameSettingsStore().load();

      // ⚠️ NO `mounted` CHECK BETWEEN THAT AWAIT AND THE SERVE, AND THAT IS A
      // DECISION RATHER THAN A GAP. An unmount here would let the serve stamp a
      // puzzle onto a disposed screen — but this screen is `main.dart`'s
      // `home:` and is not disposed in normal operation
      // (SELECTION_SCREEN_DESIGN.md §3.1), and the cost if it ever happened is
      // ONE stamp: one puzzle served twice, exactly the magnitude §3.1 already
      // accepts for the unbuilt lifecycle flush. The check correctness and the
      // analyzer both need is the one below — after the serve, before any
      // `setState` or `context` use.
      final served =
          await loader.serve(config: config, tier: tier, now: DateTime.now());

      // ── §5.3 — THE NON-NULL SOLUTION SEAM, DISCHARGED ONCE, HERE ───────────
      //
      // ⛔ NOT A BARE `!`. `KillerPuzzle.solution` stays nullable on the TYPE —
      // the generator legitimately produces puzzles without one — while
      // `PoolLoader._decode` REQUIRES the record's `s` and throws rather than
      // serving a solution-less puzzle. So a null here is a VIOLATED LOADER
      // GUARANTEE and not a puzzle without an answer, and the throw is what says
      // so; a `!` would report the same failure as an anonymous crash.
      //
      // ⭐ DISCHARGED ONCE, AT THIS SEAM, which is precisely what lets
      // `GameScreen` carry no nullable-solution path anywhere
      // (GAME_SCREEN_DESIGN.md §4.1(iii)).
      final solution = served.puzzle.solution ??
          (throw StateError(
            'served puzzle ${served.id} arrived without a solution — '
            "PoolLoader._decode requires the record's `s` and throws rather "
            'than serving one without it, so this is a violated loader '
            'guarantee rather than a servable puzzle',
          ));

      // ⛔ THE CLEAR IS REQUIRED ON ITS OWN MERITS, NOT AS THE PUSH'S BAGGAGE:
      // without it, one successful tap leaves `_starting` true and Play never
      // re-enables. ⭐ AND THE PUSH FOLLOWS IT DELIBERATELY — `Navigator.push`'s
      // future does not complete until the player comes BACK, so clearing after
      // the push would leave Play disabled for the entire game.
      if (!mounted) return;
      setState(() => _starting = false);

      // ⛔ `push`, NEVER `pushReplacement`, AND NO `replace:` PARAMETER.
      // Splendid needs the replacing form only to swap out its loading screen,
      // which Killer does not have.
      //
      // ⭐ THE CONSTRAINT RESTS ON TWO REASONS NOW, AND TERMINAL NAVIGATION
      // STRENGTHENED IT RATHER THAN RETIRING IT. (1) The platform exit —
      // Android's back gesture, iOS's edge swipe — requires this screen to still
      // be underneath. (2) The win dialog's "New Game" calls
      // `popUntil(isFirst)`, which requires a first route that is NOT the game
      // screen; under `pushReplacement` that button would silently degrade to a
      // dialog-dismiss and go nowhere. ⛔ Both reasons want the same line, and
      // losing either still strands the player on a finished board.
      //
      // ⚠️ THIS READ "terminal navigation out of a finished game is DEFERRED
      // (SELECTION_SCREEN_DESIGN.md §10 boundary #1), and that deferral is safe
      // ONLY because the platform supplies the exit" — DISCHARGED for the WIN
      // dialog, which now leads here; the game-over dialog still offers replay
      // and dismiss only. T9 guards reason (1), T13 guards reason (2).
      //
      // ⚠️ AND THE PUSH SITS INSIDE THE `try` DELIBERATELY: a `GameScreen` mount
      // failure — `validatePerimeter` on a bad partition, say — is a build defect
      // of exactly the kind §6.2 already treats, so it surfaces as the same
      // SnackBar rather than as an uncaught crash.
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'game'),
          builder: (_) => GameScreen(
            puzzle: served.puzzle,
            solution: solution,
            difficulty: tier,
            // ⭐ SET2 — RESOLVED HERE, NEVER READ INSIDE `GameScreen`. That
            // screen's `initState` seeds `_hintsRemaining` from `hintBudget`
            // SYNCHRONOUSLY, so a load inside it would race its own fresh-init
            // — which is Splendid's stated reason for making these three
            // parameters at all, and the whole shape of GAME_SCREEN_DESIGN.md
            // §10 items 3 and 4.
            showErrors: settings.showErrors,
            timerVisible: settings.timerVisible,
            sameNumberHighlight: settings.sameNumberHighlight,
            mistakeLimit: settings.mistakeLimit,
            hintBudget: settings.hintBudget,
            // ⛔ THREADED, NOT RE-RESOLVED — see the StatisticsScreen push.
            userScope: _scope,
          ),
        ),
      );
      // ⭐ AFTER THE RETURN, NOT BEFORE — `Navigator.push`'s future completes
      // when the player comes BACK, so this re-reads whatever the game left
      // behind: a save if it was abandoned mid-play, nothing if it was won,
      // lost or replayed. That is what makes the Resume button appear on the
      // way back without any signal from `GameScreen`.
      //
      // ⚠️ THE "NOTHING IF IT WAS WON, LOST" HALF WAS FALSE WHEN WRITTEN AND IS
      // TRUE ONLY SINCE P1 — recorded because the sentence read as a settled
      // property while a real bug sat under it. `_persist`'s terminal guard
      // stops the terminal MOVE writing a save, but the previous move's save
      // survived it, so a won or lost game did leave a resumable position here.
      // `_checkWin` and `_checkLoss` now clear it explicitly, which is what
      // makes the claim above hold rather than merely sound right.
      if (mounted) _reloadSavedGame();
    } catch (error) {
      // ⛔ THE CLEAR HERE IS LOAD-BEARING, NOT TIDINESS: a throw that leaves
      // `_starting` true BRICKS the screen — Play never re-enables and the
      // player's only recovery is killing the app. It costs one line.
      //
      // ⚠️ AND THE `mounted` GUARD IS ANALYZER-ENFORCED RATHER THAN DECORATIVE:
      // the SnackBar touches `context` after an await, which is exactly what
      // `use_build_context_synchronously` fires on. Correctness and the lint
      // want the same line.
      if (!mounted) return;
      setState(() => _starting = false);
      // ⚠️ ONE TREATMENT FOR EVERY THROW ON THIS PATH (§6.2). `serve`'s three —
      // `StateError`, `PackNotFoundException` and `FormatException` — differ in
      // cause and not in what the player can do about them, which is nothing;
      // distinguishing them would be inventing three error experiences for three
      // build defects.
      //
      // ⛔ AND A CATCH COVERS THROWS, WHICH IS NARROWER THAN "COVERS FAILURE" —
      // MEASURED, NOT REASONED. SET2's `load()` adds little throw surface at
      // all: SET1's decode is tolerant PER FIELD, so corrupt or legacy prefs
      // cost one default rather than a throw. What it DOES add is a second await
      // on `SharedPreferences.getInstance()`, and A WEDGED PLATFORM CHANNEL
      // MAKES THAT NEITHER RESOLVE NOR THROW. The tap then parks on the await
      // with `_starting` true and Play permanently disabled — the bricked screen
      // the clear above exists to prevent — and NOTHING IN THIS BLOCK RUNS,
      // because there is no exception to catch.
      //
      // Demonstrated under `flutter test` with the settings mock removed: T7
      // came back with zero SnackBars, and with that assertion disabled it came
      // back with `play.onPressed == null`. ⚠️ THAT IS A MISSING-PLUGIN
      // CONDITION AND IS NOT EVIDENCE OF A DEVICE DEFECT — on a real build the
      // plugin is registered. It establishes the SHAPE of the failure, not its
      // reachability.
      //
      // ⛔ THE EXPOSURE IS INHERITED RATHER THAN INTRODUCED, AND IS DELIBERATELY
      // NOT FIXED HERE. `_init` already awaits the same `getInstance()` through
      // `PrefsSeenStateStore.load()`, and SELECTION_SCREEN_DESIGN.md §2.1 chose
      // NO TIMEOUT there, on the grounds that a wedged channel degrades to "the
      // controls never arrive" — a state §4.2 already describes. SET2 extends
      // that await to the PER-TAP path, where the degraded state is instead
      // "Play never re-enables", which §2.3 treats as the worst outcome this
      // path can produce. ⚠️ THE TWO TOLERANCES THEREFORE DISAGREE, and whether
      // §2.1 should be revisited is a DESIGN question owed to its own pass: a
      // bounded `load()` falling back to `GameSettings()` defaults is one
      // option, and it reverses a decision this commit has no business
      // reversing.
      // ⛔ NO RETRY LOOP AND NO FALLBACK PUZZLE OR TIER: silently serving
      // something else would mask a build defect behind a working-looking app,
      // which is the invisible-drift class this project hunts everywhere else.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not start a game: $error')),
      );
    }
  }

  /// The Resume tap — push the saved game back onto its own screen.
  ///
  /// ⛔ IT SERVES NOTHING AND TOUCHES NO LOADER, WHICH IS THE WHOLE DIFFERENCE
  /// FROM [_onPlay]. The snapshot carries its own puzzle, so resuming consumes
  /// no puzzle out of the tier and stamps no seen-state. A resume that went
  /// through `serve` would silently burn a puzzle every time the player came
  /// back to a game they had already started.
  ///
  /// ⛔ AND NO SETTINGS RESOLVE EITHER. `_restoreFromSnapshot` takes
  /// `hintsRemaining` from the snapshot, so a resumed game keeps the budget it
  /// STARTED with — reading current settings here would silently re-budget a
  /// game in progress. `showErrors` / `timerVisible` / `sameNumberHighlight` are
  /// display-only and are read fresh, matching [_onPlay].
  ///
  /// ⚠️ NO DIFFICULTY PARSE, UNLIKE SPLENDID'S `_onResume` (its main.dart:2900).
  /// Its snapshot stores the tier as a String and can fail to parse, so it
  /// clears and bails. Killer's `SavedGame.difficulty` is already a `Difficulty`
  /// and `SavedGameStore.load()` has already rejected anything unreadable, so
  /// there is no failure branch left to write.
  Future<void> _onResume() async {
    if (_starting) return;
    final saved = _savedGame;
    if (saved == null) return;

    // ⛔ THE SAME NON-NULL-SOLUTION SEAM `_onPlay` DISCHARGES, FOR THE SAME
    // REASON. `KillerPuzzle.solution` stays nullable on the type; the loader
    // guarantees it on the serve path and the envelope round-trips it. A null
    // here is a violated guarantee, not a puzzle without an answer.
    final solution = saved.puzzle.solution ??
        (throw StateError(
          'a saved game was restored without a solution — SavedGame nests '
          "KillerPuzzle's own JSON, which round-trips `solution`, so this is a "
          'corrupt save that SavedGameStore.load should already have rejected',
        ));

    final settings = await GameSettingsStore().load();
    if (!mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        // ⭐ THE SAME `'game'` ROUTE NAME AS THE FRESH PUSH. Splendid records
        // why: resume lands the player on the same screen, and splitting the
        // name would fragment the funnel.
        settings: const RouteSettings(name: 'game'),
        builder: (_) => GameScreen(
          puzzle: saved.puzzle,
          solution: solution,
          difficulty: saved.difficulty,
          resumeFrom: saved,
          showErrors: settings.showErrors,
          timerVisible: settings.timerVisible,
          sameNumberHighlight: settings.sameNumberHighlight,
          // ⚠️ THREADED BUT IGNORED ON THIS PATH — `_restoreFromSnapshot`
          // overwrites `_hintsRemaining` from the snapshot. They are passed
          // because the parameters are required-by-default and because a failed
          // restore falls back to `_initFresh`, which DOES read them.
          mistakeLimit: settings.mistakeLimit,
          hintBudget: settings.hintBudget,
          // ⛔ THREADED, NOT RE-RESOLVED — see the StatisticsScreen push.
          userScope: _scope,
        ),
      ),
    );
    if (mounted) _reloadSavedGame();
  }
}

/// The Resume affordance, labelled with the saved puzzle's geometry and tier.
///
/// ⛔ STACKED — `Resume` OVER `9x9 Easy` — AND THAT SHAPE IS A MEASUREMENT, NOT
/// A PREFERENCE. A single `'Resume 9x9 Easy'` line at the old 21pt does NOT fit:
/// the button's text slot is **264pt** at a 360pt viewport and **224pt** at 320
/// (312/272 wide, less M3's 24pt padding each side), against a natural string
/// width of **316.5pt** for the shortest real label and **358.7pt** for
/// `Resume 9x9 Medium`. It wrapped to two lines at every font size down to 18pt,
/// and at 21pt the wrapped text measured exactly 56.0pt — flush to the button's
/// own height, with nothing left for a larger text scale.
///
/// ⛔ `FittedBox` WAS MEASURED AND REJECTED. It holds one line and never clips,
/// but scales `Resume 9x9 Medium` to **13.1pt at 320** — below this screen's own
/// 14pt body text, and beside a 21pt Play button. Legible, and a broken
/// hierarchy.
///
/// ⭐ STACKED AT 19/14 FITS EVERYWHERE WITH ROOM: **47pt of the 56pt button** at
/// 430, 360 and 320 alike, the widest detail string measuring 169.2pt against
/// 224pt available — so neither line wraps, nothing shrinks, and nothing clips.
///
/// ⚠️ IF THIS EVER BECOMES ONE LINE AGAIN, RE-MEASURE RATHER THAN RE-REASON.
/// The numbers above came from a throwaway widget-test instrument reading real
/// `RenderParagraph` intrinsics; an estimate is what put a row outside the
/// built extent in P1's first gate.
class _ResumeButton extends StatelessWidget {
  const _ResumeButton({required this.saved, required this.onPressed});

  final SavedGame saved;

  /// Null while a serve is in flight — the enablement rule the old inline
  /// button carried, unchanged.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // ⛔ GEOMETRY OFF THE NESTED PUZZLE, NOT A FLAT FIELD. Killer's envelope
    // nests `KillerPuzzle` whole and has no `gridSize` int (Splendid's does), so
    // `config.size` IS the geometry — and it is the same value `_onResume`
    // rebuilds the game from, so the label cannot disagree with what resumes.
    //
    // ⚠️ PLAIN `x`, NOT `×`. The multiplication sign is this app's PROSE form;
    // chips and buttons use the ASCII one, matching `selection_controls.dart`.
    final size = saved.puzzle.config.size;
    return OutlinedButton(
      // ⚠️ OUTLINED, NOT ELEVATED — Splendid's shape (its main.dart:3132), so
      // Resume reads as the secondary action and Play stays the primary one.
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        side: BorderSide(color: cs.primary, width: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Resume',
            maxLines: 1,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
          ),
          Text(
            // ⭐ THE TIER THROUGH THE SHARED HELPER — the third call site, and
            // the one that earned the extraction.
            '${size}x$size ${saved.difficulty.label}',
            maxLines: 1,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: cs.primary,
            ),
          ),
        ],
      ),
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
        // ⭐ SELECTABLE: you cannot copy from a device console, and the asset key
        // inside a PackNotFoundException IS the diagnosis.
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

/// §4.3's geometry seed: the flagship if the pool carries it, else the smallest.
///
/// ⭐ THE ONE `GridConfig` CONSTRUCTED IN THIS FILE, AND IT IS A PROBE AGAINST
/// THE MAP'S KEYS — never the source of an option. Splendid's default is 9×9 and
/// Killer's flagship is 9×9, but it is CHECKED rather than assumed: a pool
/// without 9×9 clamps to the smallest geometry present instead of seeding a
/// selection the Map cannot serve.
///
/// ⚠️ AN EMPTY MAP THROWS, AND THAT IS A FOURTH ENTRY ON §2.2's LIST RATHER THAN
/// A NEW BEHAVIOUR. `availableBuckets()` returns an empty Map for a manifest
/// listing no packs, which is a BUILD DEFECT of exactly the kind §2.2 already
/// covers — so it throws with a sentence, inside `_init`'s `try`, and lands on
/// the same terminal surface. ⛔ Without this the next line would throw `Bad
/// state: No element`, which says nothing to whoever has to fix it.
GridConfig _seedConfig(Map<GridConfig, Set<Difficulty>> buckets) {
  if (buckets.isEmpty) {
    throw StateError(
      'the manifest lists no packs, so the pool can serve nothing — a build '
      'defect rather than a runtime condition',
    );
  }
  final flagship = GridConfig.classic9();
  if (buckets.containsKey(flagship)) return flagship;
  final configs = buckets.keys.toList()
    ..sort((a, b) => a.size.compareTo(b.size));
  return configs.first;
}

/// §4.4's ONE preference rule, stated ONCE here and used TWICE.
///
/// ```
/// preferred(available, want) =
///     want if available contains want,
///     else the member of `available` minimising |index - want.index|,
///     ties broken toward the EASIER member (lower index)
/// ```
///
/// Its call sites are the §4.3 seeding (S1c) and §5.2's re-validation on a
/// geometry change (S1d). ⛔ ONE RULE, TWO CALL SITES — two rules that agree
/// until they don't are the defect this shape exists to prevent, the same
/// discipline `STEP8_POOL_LOADER.md`'s ORDERING section applies to its own
/// comparison rule.
///
/// **Ties break toward the easier side** because serving a HARDER puzzle than
/// the player selected is the worse error — the one direction the player cannot
/// recover from without noticing mid-game — and because that is what Splendid's
/// now-dead 6×6 Expert→Hard fixup did.
///
/// ⛔ THE MINIMISING BRANCH CANNOT FIRE AGAINST THE SHIPPED POOL, SO NEITHER IT
/// NOR THE TIE-BREAK IS VALIDATED BY ANYTHING THAT SHIPS. The six buckets are
/// symmetric — every tier the pool carries is carried on BOTH geometries — so
/// `available` always contains `want` and this returns at its first clause every
/// time. The branch is reached only by a synthetic manifest.
/// ⚠️ IT IS THEREFORE CHOSEN ON PRINCIPLE, NOT MEASURED OR OBSERVED. If a future
/// pool is ever asymmetric, this clause decides what the player gets and will be
/// firing for the first time. ⛔ A passing test proves the clamp HAPPENS, not
/// that easier-on-a-tie is the behaviour a player wants.
///
/// ⭐ NO EMPTY BRANCH, AND THAT IS SAFE BY CONSTRUCTION RATHER THAN BY AN
/// ASSUMPTION ABOUT THE POOL: `availableBuckets()` creates a Map key only in the
/// same expression that adds a difficulty to it, so no key can map to an empty
/// set.
Difficulty _preferred(Set<Difficulty> available, Difficulty want) {
  if (available.contains(want)) return want;
  final candidates = available.toList()
    ..sort((a, b) => a.index.compareTo(b.index));
  var best = candidates.first;
  for (final candidate in candidates) {
    // ⭐ ASCENDING ORDER PLUS A STRICT `<` IS THE TIE-BREAK, expressed as a
    // property of the loop rather than as a second rule: an equal distance never
    // displaces the incumbent, and the incumbent is always the lower index.
    if ((candidate.index - want.index).abs() <
        (best.index - want.index).abs()) {
      best = candidate;
    }
  }
  return best;
}
