// The settings screen: the GAMEPLAY section, and nothing else.
//
// COPY-ADAPTED from Splendid's `SettingsScreen` / `_SettingsScreenState` (its
// app/lib/settings_screen.dart) per docs/TRANSFER_MANIFEST.md's copy-clean
// mechanism. The shape ports — a `ListView` of tiles, one `_update` per change,
// the null guard while the store answers — and the four tile widgets come over
// with it; the entity names and the excluded sections do not.
//
// ⛔ GAMEPLAY ONLY, AND EVERY OMISSION IS A DECISION RATHER THAN A STUB.
// ⚠️ THIS BLOCK LISTED SIX SECTIONS AS OUT, AND THREE OF THEM HAVE SINCE
// LANDED. It read that Splendid "also carries APPEARANCE (dark mode),
// WALLPAPER, a 'Sound & vibration' tile, CURRENT GAME, ACCOUNT and PRIVACY",
// each out for its own reason, "and Killer has no auth, no IAP and no UMP
// consent to hang the remaining sections off". APPEARANCE and WALLPAPER shipped
// with the appearance rung; ACCOUNT shipped at A6, because auth landed.
//
// ⛔ WHAT IS STILL OUT, AND WHY EACH IS OUT FOR A DIFFERENT REASON:
//
//   Sound & vibration  `GameSettings` has no `soundEnabled` field. The applause
//                      rung shipped win audio with NO toggle deliberately: the
//                      phone's mute switch is the control.
//   CURRENT GAME       structurally inapplicable, not skipped. Its "Reset
//                      current game" row is gated on settings opened MID-GAME,
//                      and Killer has no mid-game entry point (see below).
//   PRIVACY            UMP consent, which is monetisation-chunk work.
//   Remove Ads /       likewise monetisation. Splendid hangs both off its
//   Restore Purchases  ACCOUNT section; Killer's carries only the identity rows.
//
// ⭐ AND `Delete Account` HAS LANDED (D1). This read "⏸ AND `Delete Account` IS
// HELD, NOT OMITTED — see the ACCOUNT section below." The product decision it
// was held on was made, and the confirmation copy carries it: ONE ACCOUNT spans
// both apps, so deleting it here removes access to both. ⛔ The copy names the
// two APPS and no COMPANY — see [_TypedDeleteDialog], which records why.
// ⚠️ A tile whose setting has no consumer is exactly the stub `GameSettings`'
// own header forbids, which is why none of the above is stubbed in early.
//
// ⭐ THE `inGame` FLAG IS BACK (P4a), AND IT CAME BACK THE WAY THIS BLOCK SAID
// IT WOULD HAVE TO: the flag, the gate and the notice TOGETHER, in one commit.
//
// ⚠️ THIS READ: *"⛔ NO `inGame` FLAG, AND THAT IS WHY THE DROPDOWNS ARE ALWAYS
// LIVE. Splendid's screen is reachable MID-GAME, so it takes an `inGame` flag,
// disables both budget dropdowns on it, and renders a 'Finish or abandon your
// game to change these.' notice underneath. Killer's entry point is the
// SELECTION screen only — `GameScreen` reads all five settings at CONSTRUCTION
// (`SelectionScreen._onPlay` threads them in), so a mid-game write could not
// reach the live board and offering one would be the misleading control that
// gate exists to prevent. With no game running there is nothing to disable, so
// the flag, the gate and the notice all go together rather than one of them
// surviving as dead wiring."*
//
// ⛔ EVERY WORD OF ITS REASONING SURVIVES; ONLY ITS PREMISE CHANGED. The
// construction-time read is still why a mid-game budget write cannot reach the
// board — which is now the reason the dropdowns are LOCKED rather than the
// reason the flag was absent. **The one-commit rule it stated is why this
// commit carries all four pieces** (flag, `enabled`, notice, CURRENT GAME
// section) instead of landing them separately.
//
// ⚠️ NO CALLER PASSES `inGame: true` YET — P4b adds the game-screen gear. That
// is the commit boundary, not an oversight: this file is reviewable on its own,
// and the suite stays green because every existing mount takes the default.
//
// ⭐ AND IT WRAPS `AppBackground`, WITH SPLENDID'S FOUR-PART APPBAR MACHINERY
// INTACT: `extendBodyBehindAppBar: true`, a transparent `AppBar`, an explicit
// `systemOverlayStyle`, and the manual `Padding(top: kToolbarHeight)`. Those
// are ONE mechanism, not four choices — they let the wallpaper draw behind a
// transparent bar and then put the list back below it. ⛔ Do not "simplify" any
// one of them away: an `AppBar` with no explicit style derives one from its
// background colour, and a TRANSPARENT background estimates as dark (alpha is
// ignored), asking for light glyphs on a white screen.
//
// ⚠️ THIS SCREEN NEEDS THE STYLE RE-DERIVED MORE THAN ANY OTHER, and Splendid
// says why: it is the one screen where the wallpaper can change WHILE IT IS
// OPEN — the picker is right there. `_update` calls `setState`, so this whole
// build re-runs on a selection and the style cannot go stale behind it. That is
// why the picker and this bar had to land together.

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
// ⛔ UMP LIVES INSIDE `google_mobile_ads`, WHICH IS WHY A SETTINGS SCREEN IMPORTS
// AN ADS PACKAGE AND CONSTRUCTS NO AD. `ConsentForm`, `ConsentInformation`,
// `ConsentStatus` and `PrivacyOptionsRequirementStatus` all ship in it — the
// same reason `main()` imports it for the launch-time consent resolve.
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../analytics/analytics_service.dart';
import '../app_background.dart';
import '../app_theme.dart';
import '../auth/auth_service.dart';
import '../auth/feature_gate.dart';
import '../auth/profile_service.dart';
import '../iap/iap_service.dart';
import '../persistence/saved_game_store.dart';
import '../settings/game_settings_store.dart';
import '../stats/stats_store.dart';
import 'rules_screen.dart';

/// The gameplay settings, editable between games.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.accountEmail,
    this.inGame = false,
    this.onResetGame,
    this.privacyOptionsStatusLoad,
  });

  /// True only when this screen was opened from inside a live game.
  ///
  /// ⛔ IT LOCKS THE TWO BUDGET DROPDOWNS, AND THAT IS ITS WHOLE JOB. `GameScreen`
  /// reads `mistakeLimit` and `hintBudget` at CONSTRUCTION, so a mid-game write
  /// could not reach the running board — offering the control anyway would be a
  /// setting that silently does nothing until the next game.
  ///
  /// ⛔ AN EXPLICIT FLAG, DELIBERATELY NOT DERIVED FROM [onResetGame]. Settings
  /// never reads game state, and two callers could legitimately want one without
  /// the other. *(Splendid states the same rule at its own field.)*
  ///
  /// ⚠️ THE THREE DISPLAY SETTINGS ARE NOT LOCKED — error highlighting, the
  /// timer and same-number highlighting stay live mid-game, because P4b makes
  /// `GameScreen` re-read exactly those three on return. The freeze is about
  /// what CANNOT take effect, not about what is a setting.
  final bool inGame;

  /// Resets the live board to its starting position. Non-null ONLY when opened
  /// from `GameScreen`, which is what makes the CURRENT GAME section appear.
  ///
  /// ⚠️ THE CALLBACK IS THE GATE — a null one hides the section entirely rather
  /// than showing a dead row, which is why the section is expressed as a
  /// collection-`if` on it rather than on [inGame].
  final VoidCallback? onResetGame;

  /// The signed-in account's email, for the ACCOUNT section's read-only row.
  /// **Tests only** — production passes nothing and it resolves through
  /// [AuthService].
  ///
  /// ⛔ IT EXISTS FOR THE SAME REASON `userScope` DOES (A5), AND IT IS THE SAME
  /// SHAPE: reading `FirebaseAuth.instance` under `flutter_test` throws, so a
  /// screen that resolves an identity in `build` is unmountable in a suite that
  /// has no Firebase app. Optional-nullable, supplied means test, null means
  /// production.
  ///
  /// ⚠️ NULL IS NOT A TESTABLE VALUE HERE. A test cannot use this to simulate a
  /// signed-in user who has NO email, because null means "resolve it for real".
  /// That case is unreachable today anyway (email/password is the only
  /// provider), and the row is hidden when the email is absent or empty.
  final String? accountEmail;

  /// Test seam for the UMP privacy-options requirement status (M1).
  ///
  /// ⛔ A LOAD FUNCTION, NOT A NULLABLE STATUS, AND THE DISTINCTION IS THE WHOLE
  /// POINT. A nullable status would overload null as "resolve for real" the way
  /// [accountEmail] does, and that would make the UNRESOLVED case untestable —
  /// the one case that decides whether a failed read hides the row or crashes
  /// the screen. A function keeps null-the-RETURN drivable: a fake returns null
  /// to stand for a status read that threw or never resolved. Null-the-
  /// PARAMETER still means production, resolved through the real plugin.
  ///
  /// Same idiom, and same reason, as [applyConsent]'s overrides and
  /// `restoreAppearance`'s `load`.
  final Future<PrivacyOptionsRequirementStatus?> Function()?
      privacyOptionsStatusLoad;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// The loaded settings, or null until the store answers.
  ///
  /// ⚠️ THE NULL IS A REAL STATE AND IT GETS A SPINNER, unlike
  /// `SelectionScreen`'s pre-resolve frame, which renders an ABSENCE. The
  /// difference is what the screen would otherwise show: that screen has a
  /// header and two section labels to render meanwhile, whereas every row here
  /// is a control whose VALUE is the thing being waited on — a switch cannot be
  /// drawn "not yet". Splendid draws the same line at this screen.
  GameSettings? _settings;

  /// The account's email, resolved ONCE at mount.
  ///
  /// ⛔ RESOLVED IN `initState`, NOT IN `build`, AND THAT IS THE A5 LESSON
  /// APPLIED RATHER THAN RE-LEARNED. The port source reads
  /// `FirebaseAuth.instance.currentUser` inside `build` (its
  /// settings_screen.dart:271). Here that would re-read an identity on every
  /// rebuild — every switch toggle — and, worse, would throw from `build`
  /// rather than from mount, where a test can see it plainly.
  /// ⚠️ NO LONGER `late final` — [_signIn] REASSIGNS IT. It was final because
  /// the identity could not change while this screen was mounted; the `Sign in`
  /// row makes it change, so a once-only read would leave a freshly signed-in
  /// player with the Email row still hidden. Still resolved ONCE at mount and
  /// then only on a SUCCESSFUL sign-in — never per build, which is the A6
  /// lesson this field's header records and which still stands.
  String? _accountEmail;

  /// Whether UMP wants a "Manage consent" entry point, or null until the read
  /// returns — and null is also where a FAILED read leaves it.
  ///
  /// ⛔ THE ROW IS HIDDEN UNLESS THIS IS `required`, so null is the safe state
  /// rather than an unhandled one. Read from UMP's own cached state, populated
  /// by the launch-time `requestConsentInfoUpdate` in `main()` — there is no
  /// parallel store, and this screen never resolves consent itself.
  PrivacyOptionsRequirementStatus? _privacyOptionsStatus;

  @override
  void initState() {
    super.initState();
    // ⛔ `??` SHORT-CIRCUITS, so a supplied email means [AuthService] is never
    // touched. That is what keeps this screen mountable in a suite with no
    // Firebase app, and it is why the parameter is nullable rather than
    // defaulted.
    _accountEmail = widget.accountEmail ?? AuthService().currentUser?.email;
    GameSettingsStore().load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
    // ⛔ THE `??` DEFAULT IS AN `async` CLOSURE, NOT A TEAR-OFF. The plugin
    // returns a NON-nullable `Future<PrivacyOptionsRequirementStatus>` and the
    // seam is widened to nullable so a fake can drive the unresolved case; a
    // bare tear-off does not satisfy the nullable-return type.
    final load = widget.privacyOptionsStatusLoad ??
        () async =>
            ConsentInformation.instance.getPrivacyOptionsRequirementStatus();
    load().then((status) {
      if (mounted) setState(() => _privacyOptionsStatus = status);
    }).catchError((Object _) {
      // ⛔ A FAILED STATUS READ LEAVES IT NULL: row hidden, screen still mounts.
      // This is M1's null case on the PRODUCTION side — the seam makes the same
      // state drivable from a test, and this keeps it true on a device where
      // the plugin is missing or the native call throws.
    });
  }

  /// Confirms, signs out, and returns to the gate.
  ///
  /// ⛔ IT TOUCHES NO STORAGE, AND THE OMISSION IS THE DECISION. Statistics, the
  /// saved game and settings all stay on the device: a logged-out player is the
  /// same person signing back in, and their data is waiting under their uid when
  /// they do. **Only account DELETION clears anything.** *(Splendid draws the
  /// identical line.)*
  ///
  /// ⛔ AND IT DOES NOT ROUTE TO THE LOGIN SCREEN. `signOut` flips
  /// `authStatusNotifier`, so `AuthGate` has already swapped its child
  /// underneath; `popUntil` only clears the routes pushed ABOVE the gate (this
  /// screen, and the game screen when in play). Pushing `LoginScreen` here would
  /// put a second one on top of the gate's.
  /// Whether there is no signed-in account at all.
  ///
  /// ⚠️ READ PER BUILD, DELIBERATELY, UNLIKE [_accountEmail]. It is cheap and
  /// total — no Firebase round trip, no throw — which is exactly why the gate
  /// was built as a plain synchronous resolver.
  ///
  /// ⛔ ITS STATED REASON IS NOW WRONG IN SCOPE, AND THE CORRECTION MATTERS
  /// BECAUSE THE PROPERTY SURVIVED THE REASON. This read: *"It HAS to be: the
  /// `Sign in` row can CHANGE this while the screen is mounted, so a value
  /// resolved once at mount would leave a freshly signed-in player still
  /// looking at a disabled `Log out`."* That justification is dead — the whole
  /// ACCOUNT section is now hidden while this is true, so there is no `Sign in`
  /// row to tap and no disabled `Log out` to be stranded at.
  ///
  /// ⭐ PER-BUILD IS STILL RIGHT, FOR A DIFFERENT AND WEAKER REASON: this getter
  /// decides whether a whole section renders, so it must be read wherever
  /// `build` runs rather than captured once. The mid-session transition it used
  /// to guard against now happens on the WALLPAPER and STATISTICS gates, which
  /// call `resolveFeatureAccess` themselves and re-resolve after their prompts.
  ///
  /// ⚠️ AND IN THE SHIPPING CONFIGURATION THIS IS ALWAYS FALSE: the
  /// `!requireAuth` short-circuit in `resolveFeatureAccess` returns `allowed`
  /// for everyone, so the ACCOUNT section renders for every player. It becomes
  /// live again the moment `requireAuth` (auth/auth_config.dart) is flipped.
  bool get _isGuest => resolveFeatureAccess() == FeatureAccess.guest;

  /// Sends a guest to the login screen and re-reads the identity on the way
  /// back.
  ///
  /// ⭐ THROUGH `pushSignIn`, THE APP'S ONE SIGN-IN ROUTE — the same push, with
  /// the same `onSignedIn` wiring, that the wallpaper and statistics gates use.
  /// This row deliberately does NOT go through `promptForFeatureAccess`: that
  /// function opens a dialog asking whether the player wants to sign in, which
  /// is the question a row labelled `Sign in` has just been answered.
  ///
  /// ⛔ `_accountEmail` IS RE-RESOLVED ONLY ON SUCCESS, AND THAT ORDERING IS
  /// LOAD-BEARING FOR THE TEST SUITE AS WELL AS FOR CORRECTNESS. `AuthService()
  /// .currentUser` throws with no Firebase app, so re-reading it after a
  /// CANCELLED sign-in would throw on every guest who backed out — including
  /// under `flutter_test`, where signing in is impossible and cancelling is the
  /// only outcome.
  Future<void> _signIn() async {
    final signedIn = await pushSignIn(context);
    if (!mounted) return;
    if (signedIn) {
      _accountEmail = widget.accountEmail ?? AuthService().currentUser?.email;
    }
    // ⛔ UNCONDITIONAL — `_isGuest` is read in `build`, so the rows only
    // re-evaluate if something asks for a frame.
    setState(() {});
  }

  Future<void> _logout() async {
    final confirmed = await _confirmLogout();
    if (confirmed != true) return;
    if (!mounted) return;
    // Captured BEFORE the await so no `BuildContext` is reached through an async
    // gap. The `mounted` check above covers the dialog await, so every context
    // access is immediately preceded by one with no await in between.
    final navigator = Navigator.of(context);
    await AuthService().signOut();
    if (!mounted) return;
    navigator.popUntil((r) => r.isFirst);
  }

  /// ⚠️ THE OPAQUE CARD IS REQUIRED, NOT COSMETIC. M3 takes `AlertDialog`'s
  /// default background from `surfaceContainerHigh`, which is 15% alpha in the
  /// wallpaper theme — an unfixed dialog renders as text over the dimmed screen
  /// with no card at all. Same idiom as the two terminal dialogs and the
  /// wallpaper dropdown.
  Future<bool?> _confirmLogout() {
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Log out?',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: const Text("You'll need to sign in again."),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFD32F2F),
            ),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
  }

  /// Confirms twice, deletes the account, wipes what that account owned on this
  /// device, and returns to the gate.
  ///
  /// ⛔ IT DELIBERATELY BREAKS [_logout]'s "touch no storage" line, AND THE
  /// DIVERGENCE IS THE DECISION RATHER THAN AN INCONSISTENCY. A logged-out
  /// player is the same person signing back in, so their data waits for them; a
  /// DELETED account has no owner to return to, so its statistics and its saved
  /// game go with it. *(Splendid draws the line in exactly the same place.)*
  ///
  /// ⛔ TWO CLEARS, NOT SPLENDID'S THREE. Its third is `PuzzlePool().clear()`,
  /// and Killer's nearest thing — `PrefsSeenStateStore` — is the one store whose
  /// own `storageKey` comment forbids this: seen-state records "has this DEVICE
  /// shown this puzzle", not "has this person solved it", so it survives a
  /// deletion on purpose. `GameSettingsStore` is device-global for the same
  /// reason and is likewise untouched. **The absent third clear is a decision
  /// already recorded elsewhere, not an omission to fix here.**
  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _TypedDeleteDialog(),
    );
    if (confirmed != true) return;
    if (!mounted) return;

    // ⛔ RE-AUTH IS UNCONDITIONAL, NEVER A `requires-recent-login` RECOVERY.
    // Prompting only after a delete has already failed makes the password box
    // arrive as an error; asking first makes it part of the deliberate act.
    // Errors and retries live INSIDE the dialog — it pops true only on success.
    final reauthed = await showDialog<bool>(
      context: context,
      builder: (_) => const _ReauthDialog(),
    );
    if (reauthed != true) return;
    if (!mounted) return;

    // ⛔ THE uid IS CAPTURED HERE, BEFORE ANYTHING IS DELETED, AND BOTH CLEARS
    // BELOW USE THIS LOCAL RATHER THAN RE-RESOLVING. `currentUserScope()` reads
    // `FirebaseAuth.instance.currentUser`, which is NULL once `deleteAccount()`
    // has run — so a teardown scoped through it would resolve to `kGuestScope`,
    // wipe the guest bucket, and orphan the deleted account's data on this
    // device forever. `user_scope.dart`'s own declaration warns about this path
    // in the same words, and Splendid hit it.
    //
    // ⚠️ THROUGH [AuthService], NOT `FirebaseAuth` DIRECTLY. This screen has no
    // `firebase_auth` import and does not acquire one here: the identity comes
    // off the same service `_logout` and `initState` already use.
    final user = AuthService().currentUser;
    if (user == null) return;
    final uid = user.uid;

    // Both captured BEFORE the async gaps below, so no `BuildContext` is reached
    // through one — `_logout`'s rule, applied to a longer chain.
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      // ⛔ THE DOCUMENT GOES FIRST, AND THE ORDER IS LOAD-BEARING RATHER THAN
      // ARBITRARY. The owner-lock rule (`request.auth.uid == uid`) permits the
      // Firestore delete only while still authenticated, so Auth-first would
      // strand a document nobody — not even its former owner — could ever
      // remove. Failing BETWEEN the two leaves an orphaned AUTH account, which
      // is harmless and re-deletable; the reverse order leaves orphaned USER
      // DATA, which is neither.
      await ProfileService().deleteProfile(uid);
      await AuthService().deleteAccount();
    } catch (error, stack) {
      debugPrint('Account deletion failed: $error\n$stack');
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text("Couldn't complete deletion. Please try again."),
        ),
      );
      return;
    }

    // ⚠️ OUTSIDE THE `try`, WHICH IS THE PORT SOURCE'S ASYMMETRY KEPT RATHER
    // THAN TIDIED AWAY. That catch exists to tell the player the account was NOT
    // deleted; by this line it HAS been, irreversibly, and a prefs failure here
    // is neither recoverable nor something that message would describe
    // truthfully. Widening the `try` would report a successful deletion as a
    // failure and invite a retry against an account that no longer exists.
    await SavedGameStore(uid).clear();
    await StatsStore(uid).clearAll();

    if (!mounted) return;
    // Same shape as `_logout`, for the same reason: `deleteAccount` has already
    // flipped `authStatusNotifier`, so `AuthGate` has swapped its child to the
    // login screen underneath. `popUntil` clears only the routes pushed ABOVE
    // the gate — it does not route anywhere itself.
    navigator.popUntil((r) => r.isFirst);
  }

  /// Confirms, closes this screen, and resets the live board.
  ///
  /// ⛔ IT POPS SETTINGS BEFORE CALLING BACK, WHICH IS SPLENDID'S ORDER AND NOT
  /// A DETAIL. The reset acts on the screen UNDERNEATH this one; leaving
  /// settings up would reset a board the player cannot see and land them on a
  /// dead settings page over a game that silently changed.
  ///
  /// ⛔ THE COPY NAMES THE BEST-TIME CONSEQUENCE, AND THAT IS THE PRODUCT
  /// DECISION MADE VISIBLE. A reset run can never set a record — Killer diverges
  /// from Splendid here, whose reset stays eligible — so a player who resets to
  /// escape a bad start is giving something up. **Copy that said only "your
  /// progress will be lost" (Splendid's) would hide the half that is
  /// irreversible.**
  ///
  /// ⚠️ THE OPAQUE CARD IS REQUIRED, NOT COSMETIC — the same idiom as
  /// [_confirmLogout] and the delete dialogs. M3 takes `AlertDialog`'s default
  /// background from `surfaceContainerHigh`, which is 15% alpha in the wallpaper
  /// theme.
  void _confirmReset() {
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Reset this puzzle?',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: const Text(
          'The board goes back to how it started, and everything you have '
          'entered is lost. You keep the same puzzle and your mistakes and '
          'hints start over. A reset puzzle can no longer set a best time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFD32F2F),
            ),
            child: const Text('Reset'),
          ),
        ],
      ),
    ).then((confirmed) {
      // ⚠️ `mounted` GUARDS THE DIALOG AWAIT, and the callback is read off
      // `widget` AFTER it — a `!` is safe here only because the row that calls
      // this is itself gated on the callback being non-null.
      if (confirmed == true && mounted) {
        Navigator.of(context).pop();
        widget.onResetGame!();
      }
    });
  }

  /// Persists [updated], THEN reflects it.
  ///
  /// ⛔ THE STORE LEADS AND THE UI FOLLOWS — Splendid's order, and it is the one
  /// that cannot leave a toggle showing a value that was never written. The
  /// screen is therefore momentarily behind the player's tap rather than
  /// momentarily ahead of storage.
  ///
  /// ⚠️ [GameSettingsStore.save] WRITES ALL FIVE KEYS, not the one that changed.
  /// That is its shape rather than an inefficiency here: `copyWith` hands it a
  /// complete `GameSettings` either way, and a per-field write path would be a
  /// second way to reach storage.
  ///
  /// ⭐ NO INVALIDATION WIRING ANYWHERE, and that is what makes a write from
  /// this screen take effect: `GameSettingsStore` is stateless and
  /// construct-and-discard, so `SelectionScreen._onPlay`'s own `load()` on the
  /// next Play tap reads what was last saved.
  Future<void> _update(GameSettings updated) async {
    await GameSettingsStore().save(updated);
    if (mounted) setState(() => _settings = updated);
  }

  /// The telemetry-consent flip: persist FIRST, then apply to the live session.
  ///
  /// ⛔ THAT ORDER IS THE DECISION. The stored value is the durable one and is
  /// what H4 reads before `runApp`; the live call is a convenience so a revoke
  /// takes effect THIS session rather than at the next launch. Applying first
  /// would risk a session whose telemetry state disagrees with what is on disk.
  ///
  /// ⛔ THE CATCH IS REQUIRED AND IS NOT DEFENSIVE PADDING.
  /// [applyConsent] reads `FirebaseCrashlytics.instance` and
  /// `FirebaseAnalytics.instance`, both of which throw when Firebase never
  /// initialized — and this screen stays reachable in exactly that case, since
  /// `main()` treats a failed init as non-fatal. Without the catch, a player
  /// whose Firebase init failed would get a thrown exception out of a switch.
  /// ⚠️ The write above has already landed by then, so the preference survives
  /// a telemetry failure and the next launch applies it.
  ///
  /// ⚠️ IT IS ALSO WHAT LETS THE WIDGET TESTS TAP THIS ROW AT ALL — no Firebase
  /// app exists under `flutter_test`. That is a consequence of the guard, never
  /// its justification: the production reason above stands on its own.
  ///
  /// ⛔ THIS SWITCH IS THE SOLE WRITER OF THE TELEMETRY CONSENT, AND IT RESOLVES
  /// NO AD CONSENT OF ITS OWN. The two ad values are read back from the gate's
  /// retained inputs, so changing the telemetry answer PRESERVES whatever UMP
  /// and ATT resolved at launch instead of re-running a UMP round trip from a
  /// settings tap. Re-resolving here would put a network fetch behind a toggle
  /// and would let a settings action silently change the AD consent too.
  Future<void> _onTelemetryConsentChanged(GameSettings s, bool granted) async {
    await _update(s.copyWith(telemetryConsent: granted));
    try {
      await applyConsent(
        telemetryConsent: granted,
        adConsentGranted: lastAdConsentGranted,
        attGranted: lastAttGranted,
      );
    } catch (error, stackTrace) {
      debugPrint('Telemetry consent apply failed (non-fatal): '
          '$error\n$stackTrace');
    }
  }

  /// Dispatches the Remove-Ads purchase and returns. The entitlement flips
  /// later via purchaseStream -> _onPurchaseUpdates -> _applyEntitlement, which
  /// updates removeAdsEntitledListenable and rebuilds the row. Touches no
  /// context and no setState, so no mounted guard (the _manageConsent shape).
  void _removeAds() {
    iap.buyRemoveAds();
  }

  /// Dispatches a restore and shows a neutral acknowledgement when the call
  /// returns — never gated on an entitlement that may or may not arrive later
  /// (the IapService contract). Touches context (SnackBar), so it guards on
  /// mounted (the _confirmReset shape, not _manageConsent's no-guard clause).
  void _restorePurchases() {
    iap.restorePurchases().then((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Restore complete')),
      );
    });
  }

  /// Re-opens the UMP privacy-options form. On dismissal the AD consent is
  /// re-derived and re-applied, so a REVOKE takes effect this session rather
  /// than next launch.
  ///
  /// ⛔ IT PASSES `telemetryConsent: lastTelemetryConsent` UNTOUCHED, AND THAT
  /// BARE READ IS THE POINT. A UMP form asks about ADVERTISING, so dismissing
  /// one is not an answer about analytics — deriving the telemetry value from
  /// anything here would overwrite the player's *Share usage data* answer and
  /// falsify the live policy page. Only [adConsentGranted] is re-derived;
  /// [attGranted] is re-read from ATT on iOS. This is the THIRD instance of the
  /// retained-getter re-apply shape — `main()`'s ATT upgrade and
  /// [_onTelemetryConsentChanged] are the other two, and each changes exactly
  /// one axis.
  ///
  /// ⚠️ `void`, NOT `async`: [_ActionTile.onTap] is a `VoidCallback`, and the
  /// async work belongs to the form's own dismissal callback. It touches no
  /// `context` and calls no `setState`, so it needs no `mounted` guard — the
  /// row's visibility is resolved once at mount and deliberately not refreshed.
  void _manageConsent() {
    ConsentForm.showPrivacyOptionsForm((FormError? error) async {
      if (error != null) {
        debugPrint('Privacy options form error: ${error.message}');
        return;
      }
      final status = await ConsentInformation.instance.getConsentStatus();
      final adConsentGranted = status == ConsentStatus.obtained;
      var attGranted = defaultTargetPlatform != TargetPlatform.iOS;
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        attGranted =
            await AppTrackingTransparency.trackingAuthorizationStatus ==
                TrackingStatus.authorized;
      }
      await applyConsent(
        telemetryConsent: lastTelemetryConsent,
        adConsentGranted: adConsentGranted,
        attGranted: attGranted,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = _settings;
    // ⛔ ONE `Scaffold`, BRANCHING AT THE BODY RATHER THAN TWO BRANCHING AT THE
    // ROOT. The chrome — bar, background, insets — is identical either side of
    // the load, so expressing it once is what stops the two from drifting, and
    // it is what keeps the bar from appearing a frame late.
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: _appBar(context, cs),
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: s == null
                ? const Center(child: CircularProgressIndicator())
                : _list(s, cs),
          ),
        ),
      ),
    );
  }

  /// The Email row and its divider, or null when there is no email to show.
  ///
  /// ⛔ A HELPER RATHER THAN AN INLINE CONDITION, AND THE REASON IS TYPE
  /// PROMOTION. [_accountEmail] stopped being `final` when [_signIn] gained the
  /// ability to reassign it, and Dart does not promote a non-final field — so
  /// the previous `if (_accountEmail != null && _accountEmail.isNotEmpty)`
  /// no longer compiles. A local inside a method promotes; `_list` is
  /// expression-bodied, so this is where a local can exist without reindenting
  /// the entire list.
  ///
  /// ⚠️ THE BEHAVIOUR IS UNCHANGED: hidden rather than shown as a placeholder
  /// when there is no email. Unreachable for a signed-in user today
  /// (email/password is the only provider), and a row reading "Email: -" is
  /// worse than no row.
  List<Widget>? _emailRows() {
    final email = _accountEmail;
    if (email == null || email.isEmpty) return null;
    return [_InfoTile(label: 'Email', value: email), _Divider()];
  }

  Widget _list(GameSettings s, ColorScheme cs) => ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // ── APPEARANCE ────────────────────────────────────────────────────
          //
          // ⛔ BOTH ROWS WRITE TWICE, AND BOTH WRITES ARE REQUIRED. `_update`
          // persists so the choice survives a relaunch; the notifier assignment
          // applies it to the LIVE app, which nothing else would do — the
          // restore that reads the store runs once, before `runApp`.
          //
          // ⚠️ A DIRECT NOTIFIER WRITE, DELIBERATELY UNLIKE SPLENDID, which
          // calls back up through `onThemeModeChanged` / `onWallpaperChanged`.
          // Its notifiers are private to `main.dart`; Killer's are public and
          // live beside the layers they drive, and `app_theme.dart`'s own
          // declaration records that as a deliberate reversal. Porting the
          // callback would re-introduce the asymmetry that reversal removed.
          // ── HELP (P3) ─────────────────────────────────────────────────────
          //
          // ⛔ FIRST, AND NOT IN THE SELECTION HEADER, WHICH IS A MEASURED
          // DECISION RATHER THAN A PREFERENCE. Splendid reaches its rules from a
          // third header `IconButton`; here that button costs the wordmark
          // 40pt, and `'Killer Sudoku'` at 28pt is ALREADY `FittedBox`-scaled on
          // every phone — a third action drops it to **12.8pt at a 360pt
          // viewport and 9.8pt at 320**, below this screen's own body text.
          // Measured, not estimated. The settings row costs the header nothing.
          //
          // ⚠️ FIRST RATHER THAN LAST because it is the row a NEW player wants
          // and the only one here that is not a setting; putting reference
          // content under the controls it explains reads backwards.
          //
          // ⚠️ THE SECTION IS `HELP` AND THE ROW IS `How to play` — the row
          // matches the destination's own AppBar title, which is the house
          // voice for this content (Splendid titles the screen the same way and
          // labels only its tooltip 'Rules').
          const _SectionHeader('HELP'),
          _ActionTile(
            label: 'How to play',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                // ⚠️ NAMED, matching every other push in this app — an unnamed
                // route logs nothing to a future `NavigatorObserver`.
                settings: const RouteSettings(name: 'rules'),
                builder: (_) => const RulesScreen(),
              ),
            ),
          ),
          const SizedBox(height: 24),
          const _SectionHeader('APPEARANCE'),
          _SwitchTile(
            label: 'Dark Mode',
            subtitle: 'Use a dark color theme',
            value: s.darkMode,
            onChanged: (v) {
              _update(s.copyWith(darkMode: v));
              themeModeNotifier.value = v ? ThemeMode.dark : ThemeMode.light;
            },
          ),
          const SizedBox(height: 24),
          // ── WALLPAPER ─────────────────────────────────────────────────────
          //
          // ⚠️ FED `AppWallpaper.values`, SO `none` IS A CELL RATHER THAN AN
          // ABSENCE — it is how a player turns the wallpaper OFF, and a grid
          // that omitted it would be one-way.
          const _SectionHeader('WALLPAPER'),
          // ⛔ GATED: WALLPAPERS ARE A SIGNED-IN-AND-VERIFIED FEATURE. Resolved
          // in `build` rather than at mount ON PURPOSE, and it is the one place
          // in this file that departs from A6's resolve-at-mount lesson: the
          // verify prompt can END with the user gaining access, and `_recheck`
          // pops with true, so the row has to be able to become the grid
          // without a remount. `resolveFeatureAccess` is a cheap, total,
          // synchronous read — no Firebase round trip, no throw.
          if (resolveFeatureAccess() == FeatureAccess.allowed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _WallpaperGrid(
                wallpapers: AppWallpaper.values,
                current: AppWallpaper.fromStorageKey(s.wallpaper),
                onSelect: (w) {
                  _update(s.copyWith(wallpaper: w.storageKey));
                  appWallpaperNotifier.value = w;
                },
              ),
            )
          else
            _LockedWallpaperRow(
              access: resolveFeatureAccess(),
              onGranted: () {
                // ⭐ THE ROW BECOMES THE GRID WITHOUT A REMOUNT. A `setState`
                // is all that is needed because the branch above re-resolves.
                if (mounted) setState(() {});
              },
            ),
          const SizedBox(height: 24),
          const _SectionHeader('GAMEPLAY'),
          // ⚠️ NO `_Divider` BETWEEN THE TWO DROPDOWNS — Splendid's order
          // exactly. The dividers separate the switches; the budget pair reads
          // as one block.
          _BudgetDropdown(
            label: 'Number of hints',
            value: s.hintBudget,
            enabled: !widget.inGame,
            onChanged: (v) => _update(s.copyWith(hintBudget: v)),
          ),
          _BudgetDropdown(
            label: 'Number of mistakes allowed',
            value: s.mistakeLimit,
            enabled: !widget.inGame,
            onChanged: (v) => _update(s.copyWith(mistakeLimit: v)),
          ),
          // ⚠️ THE NOTICE EXPLAINS THE GREY, AND SHIPS WITH IT RATHER THAN
          // AFTER IT. A disabled control with no reason beside it reads as a
          // bug; this is the sentence that makes the freeze legible, and it is
          // why the flag and the notice were deleted together and return
          // together.
          if (widget.inGame)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
              child: Text(
                'Finish or abandon your game to change these.',
                style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
              ),
            ),
          _Divider(),
          _SwitchTile(
            label: 'Error highlighting',
            subtitle: 'Show conflicting digits in red',
            value: s.showErrors,
            onChanged: (v) => _update(s.copyWith(showErrors: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Timer',
            subtitle: 'Show elapsed time during play',
            value: s.timerVisible,
            onChanged: (v) => _update(s.copyWith(timerVisible: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Same-number highlighting',
            subtitle: 'Tint matching digits when a cell is selected',
            value: s.sameNumberHighlight,
            onChanged: (v) => _update(s.copyWith(sameNumberHighlight: v)),
          ),
          // ── CURRENT GAME (P4a) ────────────────────────────────────────────
          //
          // ⛔ GATED ON THE CALLBACK, NOT ON `inGame`, AND THE TWO ARE NOT
          // INTERCHANGEABLE. `onResetGame` is what makes the row DO anything;
          // gating on `inGame` would let a caller pass the flag without the
          // callback and render a row whose tap throws. *(Splendid gates the
          // same section the same way.)*
          //
          // ⚠️ THIS SECTION IS STRUCTURALLY ABSENT FROM THE SELECTION-SCREEN
          // ENTRY POINT, which passes neither — so between games there is no
          // game to reset and no row offering to.
          if (widget.onResetGame != null) ...[
            const SizedBox(height: 24),
            const _SectionHeader('CURRENT GAME'),
            // ⚠️ DESTRUCTIVE-RED, WHICH ALSO SUPPRESSES THE CHEVRON — the same
            // coupling `_ActionTile` documents and `Log out` / `Delete Account`
            // already rely on. Reset does not navigate onward; it acts.
            _ActionTile(
              label: 'Reset current game',
              labelColor: const Color(0xFFD32F2F),
              onTap: _confirmReset,
            ),
          ],
          // ⛔ THE WHOLE SECTION IS HIDDEN FROM A GUEST, HEADER AND SPACER
          // INCLUDED — not merely its rows disabled. Sign-in is optional
          // (`requireAuth` is false), so a player who never signs in has no
          // account for this section to be about, and a header over a row of
          // greyed controls advertises a feature rather than withholding one.
          //
          // ⚠️ THE SIGNAL IS [_isGuest], WHICH IS `resolveFeatureAccess() ==
          // FeatureAccess.guest` AND NOTHING ELSE — the same total, synchronous,
          // Firebase-safe resolver the rows inside already read, and the same
          // one the wallpaper and statistics gates use. No new flag, no
          // `requireAuth` read: this file does not import `auth_gate.dart` and
          // must not start, because `auth_gate` → `selection_screen` →
          // `settings_screen` would close an import cycle.
          //
          // ⚠️ `unverified` IS A SIGNED-IN STATE AND STILL SEES THE SECTION.
          // An unverified account is a real account and must stay deletable.
          //
          // ⚠️ THE TRAILING SPACER IS DELIBERATELY OUTSIDE THIS BLOCK, so the
          // gap above PRIVACY survives when the section does not — the leading
          // one is inside, and exactly one of the two renders either way.
          if (!_isGuest) ...[
            const SizedBox(height: 24),
            // ── ACCOUNT (A6) ────────────────────────────────────────────────
            //
            // ⭐ NO LONGER NARROWER THAN THE PORT SOURCE'S — THIS CLAUSE IS
            // INVERTED RATHER THAN DELETED. It read "⛔ NARROWER THAN THE PORT
            // SOURCE'S, AND EVERY OMISSION IS A LATER CHUNK RATHER THAN AN
            // OVERSIGHT. Splendid's ACCOUNT section also carries `Remove Ads`
            // and `Restore Purchases` (both stub dialogs); both are
            // monetisation and land with that chunk." ⚠️ AND THE COMPARISON
            // INVERTS WITH IT — Splendid's pair are `_stubDialog` placeholders;
            // Killer's route through the real `IapService`, and the entitlement
            // they produce is written by the single `_applyEntitlement`.
            //
            // ⚠️ THIS CLAUSE ALSO ASSIGNED THE WHOLE PRIVACY SECTION TO THAT
            // CHUNK, AND H3 TOOK PART OF THE SLOT. It read: *"and a PRIVACY
            // section holding `Manage consent`. All three are monetisation and
            // land with that chunk."* ⭐ A PRIVACY section now exists below,
            // holding the telemetry-consent row AND, as of commit 6
            // (`488d95a`), the UMP `Manage consent` row — which calls
            // `ConsentForm.showPrivacyOptionsForm`, so the "nothing here for it
            // to open yet" this clause used to end on is FALSE: it has a caller.
            // ⭐ `Remove Ads` AND `Restore Purchases` LANDED AT IAP COMMIT 2,
            // AND THIS CLAUSE IS INVERTED RATHER THAN DELETED. It read "⛔ What
            // is still monetisation-absent here is `Remove Ads` and `Restore
            // Purchases` — the IAP, unbuilt." The seam landed at commit 1 and
            // the rows at commit 2, so nothing in this section is
            // monetisation-absent any longer.
            //
            // ⚠️ ITS `CURRENT GAME > Reset current game` ROW IS STRUCTURALLY
            // INAPPLICABLE HERE, not merely skipped: that row is gated on
            // `onResetGame != null`, i.e. settings opened DURING a game. ⭐ THIS
            // CLAUSE IS INVERTED, NOT DELETED. It read "Killer's settings is
            // reachable only from `SelectionScreen`, because `GameScreen`
            // deliberately has no gear." The in-game gear landed at P4b
            // (`_openSettings`, `SettingsScreen(inGame: true)`), so settings is
            // now reachable from both. The construction-time read that clause
            // cited is stated at [SettingsScreen.inGame], where it is live.
            //
            // ⭐ `Delete Account` LANDED AT D1, AND THIS CLAUSE IS INVERTED
            // RATHER THAN DELETED. It read "⏸ `Delete Account` IS DELIBERATELY
            // ABSENT AND IS NOT FORGOTTEN. It is held pending a product
            // decision: Killer shares one Sarus account with Splendid, so
            // deleting it removes access to BOTH apps, and the confirmation
            // copy has to say so." The decision was made and the copy says so —
            // the condition this clause set is the condition
            // [_TypedDeleteDialog] now meets.
            const _SectionHeader('ACCOUNT'),
            // Hidden rather than shown as a placeholder when there is no email.
            // Unreachable today (email/password is the only provider), and a
            // row reading "Email: -" is worse than no row.
            ...?_emailRows(),
            ValueListenableBuilder<bool>(
              valueListenable: removeAdsEntitledListenable,
              builder: (context, entitled, _) => entitled
                  ? const _InfoTile(label: 'Remove Ads', value: 'Purchased')
                  : _ActionTile(label: 'Remove Ads', onTap: _removeAds),
            ),
            _Divider(),
            _ActionTile(label: 'Restore Purchases', onTap: _restorePurchases),
            _Divider(),
            // ⛔ THIS ROW IS UNREACHABLE, AND IT IS KEPT DELIBERATELY RATHER
            // THAN DELETED. Its condition is `guest`, and it sits INSIDE the
            // enclosing `if (!_isGuest)` — the same predicate required to be
            // both true and false — so it renders for nobody, in any auth
            // state. Hiding the whole section superseded it: a guest with no
            // account now sees no ACCOUNT section at all, so there is nothing
            // for a `Sign in` row to sit beneath.
            //
            // ⚠️ KEPT BECAUSE DELETING IT IS A SEPARATE DECISION FROM HIDING
            // THE SECTION, and because it is the shortest path back if the
            // section is ever shown to guests again. `_signIn` and `pushSignIn`
            // are both still live and still used by the wallpaper and
            // statistics gates. Removing this row and its handler is its own
            // reviewed change, not a tidy-up.
            //
            // ⛔ ITS ORIGINAL RATIONALE IS PRESERVED BELOW BECAUSE IT RECORDS
            // WHY THE ROW EXISTED AT ALL, and that reasoning is what a future
            // un-hiding would have to answer again. It read: *"⛔ GATED ON THE
            // SIGNED-IN STATE, AND THE COMMENT THAT USED TO STAND HERE WAS
            // FALSIFIED BY THE COMPLIANCE FLIP … Under `requireAuth = false` a
            // GUEST reaches this screen, so 'unreachable while signed out' is
            // simply no longer true — the rows were offering a signed-out
            // player a log out and an account deletion with no account. ⛔ AND
            // THE OBJECTION IT RAISED IS ANSWERED, NOT WAIVED. The read is NOT
            // an identity read: `resolveFeatureAccess()` is the same total,
            // synchronous, Firebase-safe signal the wallpaper and statistics
            // gates use … ⚠️ GUEST IS `currentUser == null`, WHICH IS
            // `FeatureAccess.guest` AND NOTHING ELSE. `unverified` is a
            // SIGNED-IN state and must keep both rows live … ⛔ NOT GATED ON
            // `_accountEmail` — a signed-in user with no email string would
            // read as a guest and lose their own account controls."*
            //
            // ⭐ THE ONE CLAUSE FROM IT THAT IS STILL LOAD-BEARING: the section
            // gate is `guest` vs NOT-GUEST, never `allowed`. An `unverified`
            // account is a real account and must keep `Delete Account`.
            if (resolveFeatureAccess() == FeatureAccess.guest) ...[
              _ActionTile(label: 'Sign in', onTap: _signIn),
              _Divider(),
            ],
            _ActionTile(
              label: 'Log out',
              labelColor: const Color(0xFFD32F2F),
              // ⛔ NULL ⇒ DISABLED, AND THE NULL BRANCH IS NOW UNREACHABLE.
              // This read: *"Greyed and inert, never hidden: a guest who opens
              // ACCOUNT should still see what an account is for."* Both halves
              // are false now — the section is HIDDEN from a guest rather than
              // greyed, so a guest never opens ACCOUNT at all. Inside
              // `if (!_isGuest)` this ternary can only take the `_logout`
              // branch.
              //
              // ⚠️ THE TERNARY IS LEFT IN PLACE, NOT SIMPLIFIED TO `_logout`,
              // for the same reason the `Sign in` row above is kept: it is the
              // shortest path back if the section is ever shown to guests
              // again, and collapsing it would silently drop the not-guest
              // requirement from a destructive row. ⛔ The consequence to know
              // is that `_ActionTile`'s DISABLED rendering now has no reachable
              // call site anywhere in the app, and therefore no test coverage —
              // recorded in `settings_screen_test.dart`'s S10 header.
              onTap: _isGuest ? null : _logout,
            ),
            _Divider(),
            _ActionTile(
              label: 'Delete Account',
              labelColor: const Color(0xFFD32F2F),
              onTap: _isGuest ? null : _deleteAccount,
            ),
          ],
          const SizedBox(height: 24),
          // ── PRIVACY (H3) ──────────────────────────────────────────────────
          //
          // ⛔ THIS IS AN APP-OWNED TELEMETRY OPT-IN, NOT A GDPR CONSENT FORM,
          // AND THE DISTINCTION IS NOT A TECHNICALITY. A self-declared switch
          // does not satisfy EEA consent requirements; UMP does, and UMP ships
          // inside `google_mobile_ads` with the monetisation chunk. ⚠️ SO THIS
          // ROW IS NOT THE COMPLIANCE STORY AND MUST NOT BE MISTAKEN FOR IT —
          // shipping to the EEA still needs UMP before submission.
          //
          // ⭐ WHAT IT IS: the one surface that decides whether telemetry
          // collects at all, and the SOLE writer of the stored flag.
          //
          // ⚠️ THIS CLAUSE READ "When UMP lands it becomes the AUTHORITY
          // feeding this same value", AND UMP LANDING FALSIFIED IT. UMP resolves
          // the AD consent and never writes this field: outside the EEA its
          // status is `notRequired` rather than `obtained`, so letting it write
          // here would switch an opted-in player off on every launch, and an EEA
          // player who completed the ad form on. The gate did move — it is
          // `applyConsent` now — but it takes the two consents SEPARATELY.
          //
          // ⛔ UNGATED ON SIGN-IN STATE, matching `Log out` and `Delete Account`
          // directly above. The preference is device-global, so an identity
          // read here would buy nothing and would put one back into `build` —
          // A6's round-3 lesson.
          const _SectionHeader('PRIVACY'),
          _SwitchTile(
            label: 'Share usage data',
            subtitle: 'Send anonymous gameplay stats and crash reports',
            value: s.telemetryConsent,
            // ⚠️ NOT `_update` DIRECTLY, UNLIKE EVERY OTHER SWITCH ON THIS
            // SCREEN. This one has a second effect — applying the change to the
            // live session — and that effect can throw; see the handler.
            onChanged: (v) => _onTelemetryConsentChanged(s, v),
          ),
          // ⛔ THE CONDITIONAL WRAPS THE ROW, NEVER THE HEADER — the divergence
          // from the port source, whose PRIVACY section IS the conditional
          // (header and row appear together or not at all). Here the header
          // already earns its place from the switch above, so a second one
          // would render whenever UMP wanted a re-open path.
          //
          // ⚠️ SHOWN ONLY WHERE UMP REQUIRES A WITHDRAWAL PATH (EEA and other
          // regulated regions). Elsewhere the status is `notRequired` and the
          // row stays hidden; a null status — unresolved, or a read that threw
          // — hides it too.
          if (_privacyOptionsStatus ==
              PrivacyOptionsRequirementStatus.required) ...[
            _Divider(),
            _ActionTile(label: 'Manage consent', onTap: _manageConsent),
          ],
        ],
      );

  /// The transparent bar the body draws behind.
  ///
  /// ⛔ `backgroundColor: Colors.transparent` AND AN EXPLICIT
  /// `systemOverlayStyle` ARE ONE DECISION. A transparent bar with no style
  /// estimates its own from the background colour, and alpha is ignored — so
  /// `0x00000000` reads as black and Material asks for light glyphs over a
  /// white screen. That was the original bug in Splendid, and its
  /// `appOverlayStyle` is the single definition both apps route through.
  ///
  /// ⚠️ `darkBackgroundFor` IS NOT `brightness == dark`. A wallpaper is a dark
  /// photo under ANY theme, so a light-theme wallpaper user still needs light
  /// glyphs; the helper folds both in and the caller must not second-guess it.
  ///
  /// ⭐ RE-DERIVED ON EVERY BUILD, WHICH IS WHY IT CANNOT GO STALE HERE — the
  /// picker calls `setState`, so choosing a wallpaper re-runs this method in
  /// the same frame the background changes.
  PreferredSizeWidget _appBar(BuildContext context, ColorScheme cs) => AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: appOverlayStyle(
          darkBackground: darkBackgroundFor(context, appWallpaperNotifier.value),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Settings',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        centerTitle: true,
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: cs.onSurfaceVariant,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: cs.primary,
          ),
        ],
      ),
    );
  }
}

// Label-left / compact-dropdown-right row for the budget settings.
//
// ⭐ THE `enabled` FIELD IS BACK (P4a). ⚠️ THIS READ: *"⛔ NO `enabled` FIELD —
// see the `inGame` note in this file's header. Splendid takes one and greys the
// control via `onChanged: null`; with no in-game entry point there is nothing to
// disable, so the parameter goes rather than being passed a constant `true` at
// every call site."* There is an in-game entry point now, so the parameter has
// two real values instead of one.
//
// ⛔ THE GREY COMES FROM `onChanged: null`, NEVER FROM A COLOUR OVERRIDE — the
// mechanism named above, restored as named. Material derives the whole disabled
// appearance from a null callback, so the look and the behaviour cannot
// disagree; painting a grey while leaving the callback live would give a
// control that looks dead and still writes.
//
// ⛔ `dropdownColor` IS LIVE, AND WITHOUT IT THE MENU IS SEE-THROUGH. Under an
// active wallpaper the theme's surfaces are DELIBERATELY TRANSLUCENT —
// `AppTheme.wallpaper` sets `surface` and both `surfaceContainer` roles at
// 0x26 alpha so a photo reads through a card — and a `DropdownButtonFormField`
// with no explicit colour paints its menu from exactly those. The result is a
// 15%-opaque popup over a busy photo. Splendid's opaque opt-out is the fix and
// is restored verbatim.
//
// ⚠️ THIS COMMENT REPLACES ONE THAT WAS TRUE WHEN WRITTEN AND IS NOW FALSE. It
// argued the branch was structurally unreachable because no JPG shipped and no
// surface could change the notifier. The appearance rung falsified all three:
// the JPGs ship, `pubspec.yaml` declares them, and the picker below this file's
// GAMEPLAY section writes `appWallpaperNotifier` directly.
class _BudgetDropdown extends StatelessWidget {
  const _BudgetDropdown({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final int value;

  /// ⚠️ REQUIRED, NOT DEFAULTED — both call sites state their intent. A default
  /// would let a future third dropdown be live mid-game by omission.
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    // ⛔ DERIVED FROM THE STORE'S RANGE, NEVER A `[3, 4, 5, 6]` LITERAL.
    // `GameSettings.minBudget`/`maxBudget` is the ONE definition of what a
    // budget may be, and its doc comment names Splendid's private
    // `_options` list as the duplication to avoid: that literal and the
    // repository's clamp are two statements of one range, free to disagree.
    // Deriving here means the dropdown cannot offer a value `load()` would
    // reject.
    final options = [
      for (var n = GameSettings.minBudget; n <= GameSettings.maxBudget; n++) n,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 88,
            child: DropdownButtonFormField<int>(
              // `initialValue`, not the deprecated `value` param.
              initialValue: value,
              dropdownColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                isDense: true,
              ),
              items: [
                for (final n in options)
                  DropdownMenuItem(value: n, child: Text('$n')),
              ],
              onChanged: enabled
                  ? (n) {
                      if (n != null) onChanged(n);
                    }
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// What stands in for the picker when wallpapers are not available.
///
/// ⛔ AN INLINE ROW RATHER THAN A HIDDEN SECTION, AND THAT IS THE DECISION. A
/// `WALLPAPER` header with nothing under it reads as a broken screen, and
/// removing the header entirely would leave a signed-out player with no way to
/// discover that wallpapers exist at all. The row states the requirement and
/// offers the way to meet it.
///
/// ⚠️ IT IS A PROMPT, NOT A WALL. Tapping it opens a dialog with a "Not now"
/// action; nothing about gameplay or any other setting depends on the outcome.
class _LockedWallpaperRow extends StatelessWidget {
  const _LockedWallpaperRow({required this.access, required this.onGranted});

  /// Never [FeatureAccess.allowed] — the caller renders the grid for that.
  final FeatureAccess access;

  /// Called when the prompt ended with the user gaining access, so the caller
  /// can swap this row for the real picker.
  final VoidCallback onGranted;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = access == FeatureAccess.guest
        ? 'Sign in to use wallpapers'
        : 'Verify your email to use wallpapers';
    return InkWell(
      onTap: () async {
        final granted = await promptForFeatureAccess(
          context,
          access: access,
          featureLabel: 'wallpapers',
        );
        // ⚠️ `granted` IS NOT "THE USER SIGNED IN". The sign-in prompt returns
        // false even on a successful sign-in, because a brand-new account is
        // unverified and the feature is still gated — only the verify prompt's
        // recheck reports true. So this correctly does nothing after a sign-in
        // that has not yet cleared verification.
        if (granted) onGranted();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.lock_outline_rounded, color: cs.outline, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurface,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: cs.outline, size: 20),
          ],
        ),
      ),
    );
  }
}

// The wallpaper picker — a manual grid, three across.
//
// COPY-CLEAN from Splendid's `_WallpaperGrid` / `_WallpaperThumbnail` (its
// app/lib/settings_screen.dart:883-997). Namespace edits only; the layout, the
// selected border weights and the check badge are its.
//
// ⚠️ A MANUAL `Column` OF `Row`s, NOT A `GridView`, AND THAT IS THE PORT
// SOURCE'S CHOICE KEPT: this sits inside a scrolling `ListView`, where a
// `GridView` needs `shrinkWrap` plus its own scroll physics to behave. The
// ragged last row is filled with `SizedBox.shrink()` so the surviving cells
// keep their width instead of stretching.
class _WallpaperGrid extends StatelessWidget {
  const _WallpaperGrid({
    required this.wallpapers,
    required this.current,
    required this.onSelect,
  });

  static const _perRow = 3;

  final List<AppWallpaper> wallpapers;
  final AppWallpaper current;
  final ValueChanged<AppWallpaper> onSelect;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < wallpapers.length; i += _perRow) {
      final chunk = wallpapers.skip(i).take(_perRow).toList();
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = 0; j < _perRow; j++) ...[
              if (j > 0) const SizedBox(width: 12),
              Expanded(
                child: j < chunk.length
                    ? _WallpaperThumbnail(
                        wallpaper: chunk[j],
                        selected: current == chunk[j],
                        onTap: () => onSelect(chunk[j]),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

class _WallpaperThumbnail extends StatelessWidget {
  const _WallpaperThumbnail({
    required this.wallpaper,
    required this.selected,
    required this.onTap,
  });

  final AppWallpaper wallpaper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final asset = wallpaper.assetPath;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? cs.primary : cs.outline,
                  width: selected ? 3 : 1.5,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // ⚠️ `none` HAS NO ASSET AND RENDERS AN ICON. That is what
                  // makes turning the wallpaper off a tappable cell rather than
                  // a missing one.
                  asset != null
                      ? Image.asset(asset, fit: BoxFit.cover)
                      : Icon(
                          Icons.not_interested_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                  if (selected)
                    Container(
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.all(4),
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: cs.primary,
                        child: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: cs.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            wallpaper.displayName,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// A read-only label/value row: the label on the left, the value right-aligned
/// and ellipsised.
///
/// ⚠️ `Expanded` + `TextOverflow.ellipsis` ON THE VALUE, NOT THE LABEL. The
/// value is the unbounded one — an email can be arbitrarily long — and without
/// the ellipsis a long address overflows the row rather than truncating.
class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

/// A tappable row. [labelColor] marks it destructive.
///
/// ⭐ THE CHEVRON IS SUPPRESSED EXACTLY WHEN [labelColor] IS SET, AND THE
/// COUPLING IS DELIBERATE RATHER THAN INCIDENTAL. A chevron reads as
/// "navigates onward"; a destructive action does not navigate, it acts. So the
/// one flag that marks a row destructive is the same flag that removes the
/// affordance suggesting it is safe to explore. Ported as-is.
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.label,
    this.labelColor,
    required this.onTap,
  });

  final String label;
  final Color? labelColor;

  /// Null DISABLES the row — greyed and inert.
  ///
  /// ⛔ NULLABLE RATHER THAN AN `enabled` FLAG, AND THAT IS THIS FILE'S RULE
  /// APPLIED RATHER THAN A NEW ONE. `_BudgetDropdown`'s header states it: the
  /// grey comes from the NULL CALLBACK, never from a colour override, because
  /// Material derives the disabled appearance from the same value that
  /// disables the behaviour — so the look and the behaviour cannot disagree. An
  /// `enabled` bool would let `enabled: false` coexist with a live `onTap`,
  /// which is precisely the row that looks dead and still fires.
  ///
  /// ⚠️ THE FOUR PRE-EXISTING CALL SITES ALL PASS NON-NULL and are unchanged.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final disabled = onTap == null;
    return InkWell(
      // ⛔ THE NULL GOES STRAIGHT THROUGH. `InkWell` with a null `onTap` takes
      // no hit test and shows no ripple, so the row is genuinely inert rather
      // than merely painted to look it.
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  // ⛔ DISABLED WINS OVER `labelColor`, AND IT HAS TO. The two
                  // rows that can be disabled — `Log out` and `Delete Account`
                  // — both pass an explicit destructive red, so deferring to
                  // `labelColor` here would paint a dead row in the colour that
                  // most strongly signals it is live.
                  color: disabled
                      ? cs.outline
                      : (labelColor ?? cs.onSurface),
                ),
              ),
            ),
            if (labelColor == null)
              Icon(Icons.chevron_right_rounded, color: cs.outline, size: 20),
          ],
        ),
      ),
    );
  }
}

/// The typed confirmation: the destructive button stays disabled until the
/// player types `DELETE` exactly.
///
/// ⭐ STATEFUL BECAUSE THE BUTTON'S ENABLEMENT TRACKS THE FIELD — a bare
/// `showDialog` builder has no `setState` to rebuild on a keystroke, so the
/// gate could not exist in a stateless dialog. Structure ported from Splendid's
/// `_TypedDeleteDialog`; the body copy is the one thing that is not.
///
/// ⚠️ CASE-SENSITIVE, AND `TextCapitalization.characters` DOES NOT SOFTEN THAT.
/// That flag sets the keyboard's default shift state and nothing else — a
/// player who lowercases anyway gets a disabled button, never a lenient match.
///
/// ⛔ THE OPAQUE CARD IS REQUIRED, NOT COSMETIC — the same idiom as
/// `_confirmLogout`, the two terminal dialogs and the budget dropdown. M3 takes
/// `AlertDialog`'s default background from `surfaceContainerHigh`, which
/// `AppTheme.wallpaper` sets at 15% alpha so a photo reads through a card; an
/// unfixed dialog renders as text over the dimmed screen with no card at all.
class _TypedDeleteDialog extends StatefulWidget {
  const _TypedDeleteDialog();

  @override
  State<_TypedDeleteDialog> createState() => _TypedDeleteDialogState();
}

class _TypedDeleteDialogState extends State<_TypedDeleteDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _matches => _controller.text == 'DELETE';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return AlertDialog(
      backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text(
        'Delete account?',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ⛔ IT NAMES BOTH APPS, AND THAT IS THE ONE PLACE THIS DIALOG DEPARTS
          // FROM THE PORT SOURCE. Splendid's copy promises the account and the
          // profile; here ONE account spans Killer and Splendid, so a deletion
          // started in this app takes the other app's access with it. Copy that
          // stopped at "your account and profile" would be accurate about this
          // app and misleading about the consequence — which is the product
          // decision this rung was held on.
          //
          // ⭐ THE PUBLISHER IS CONFIRMED AND IS NAMED HERE: **The Golden Girl,
          // LLC** — verbatim, capital T, comma before LLC. **BASIS: both the
          // Apple and Google Play store accounts were created under that
          // entity, witnessed by Rohan at creation**, and the live web deletion
          // page (`sudoku-b934f.web.app`, Splendid repo `17ac1d3`) now states
          // it publicly. It is asserted by `settings_screen_test`'s S6 group.
          //
          // ⚠️ THE COMMENT THIS REPLACES FORBADE EXACTLY THIS EDIT, AND IT IS
          // QUOTED RATHER THAN ERASED BECAUSE ITS REASONING WAS RIGHT AT THE
          // TIME. It read: "⛔ IT NAMES NO COMPANY, AND THAT ABSENCE IS
          // DELIBERATE RATHER THAN AN OVERSIGHT — DO NOT 'FINISH' IT BY
          // INSERTING ONE. This sentence read 'your Sarus account'; Sarus is
          // the INTERNAL entity and no player has ever seen it. The published
          // name that should replace it is an OPEN ITEM: CLAUDE.md records a
          // live contradiction between 'The Golden Girl, LLC' (Splendid's
          // shipped privacy policy) and 'Splendid Films Incorporated, trade
          // name Splendid Media' (Killer's spec sheet), unresolved and Amit's
          // to settle." **The contradiction is resolved: the spec-sheet name is
          // the STALE half.** The prohibition lapsed with the open item; it was
          // not overridden while it stood.
          //
          // ⛔ SARUS IS STILL FORBIDDEN, AND THAT HALF DID NOT LAPSE — it is an
          // internal name, it has never been player-facing, and a `findsNothing`
          // guard still stands over it.
          //
          // ⚠️ ONE AUTHORITATIVE STATEMENT OF THE PUBLISHER, IN THE FIRST
          // SENTENCE ONLY — the web page draws the same line. Repeating it in
          // the bullet list or the success copy would be three places to keep
          // in step for no added clarity.
          const Text(
            'This permanently deletes your account with The Golden Girl, LLC. '
            'Your account works '
            'across Killer Sudoku and Splendid Sudoku, so deleting it here also '
            'removes your access to both apps. Your statistics, saved game, and '
            'progress will be erased. This cannot be undone.',
          ),
          const SizedBox(height: 16),
          Text(
            'Type DELETE to confirm.',
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          // ⚠️ `autocorrect` AND `enableSuggestions` ARE BOTH OFF BECAUSE THE
          // MATCH IS EXACT. An autocorrected or suggestion-completed `DELETE`
          // is a word the player did not type, and either could as easily
          // produce one they did not mean to.
          TextField(
            controller: _controller,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        // ⛔ `null` WHEN THE TEXT DOES NOT MATCH — a DISABLED button, not an
        // enabled one that validates on tap. The affordance and the rule are
        // the same expression, so they cannot disagree.
        TextButton(
          onPressed: _matches ? () => Navigator.of(context).pop(true) : null,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFD32F2F),
          ),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}

/// Password re-entry, the second of the two confirmations.
///
/// ⛔ THE RETRY LOOP LIVES HERE, NOT IN THE CALLER, AND THAT IS THE WHOLE REASON
/// THIS IS A WIDGET RATHER THAN A HELPER. A wrong password or a network failure
/// renders inline and the dialog STAYS OPEN, so the player retries in place; a
/// caller-side loop would dismiss and re-present the dialog for every typo.
/// **Only success pops true. Cancel pops null, and a failure pops nothing.**
///
/// ⚠️ SO `_deleteAccount` NEEDS NO ERROR BRANCH FOR RE-AUTH — its
/// `reauthed != true` guard covers cancel and dismissal alike, because a failed
/// attempt never leaves this dialog at all.
class _ReauthDialog extends StatefulWidget {
  const _ReauthDialog();

  @override
  State<_ReauthDialog> createState() => _ReauthDialogState();
}

class _ReauthDialogState extends State<_ReauthDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _canSubmit => !_busy && _controller.text.isNotEmpty;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    // Captured before the await, so no `BuildContext` is reached through the
    // gap — the same rule `_deleteAccount` applies to its own navigator.
    final navigator = Navigator.of(context);
    try {
      await AuthService().reauthenticate(_controller.text);
      if (!mounted) return;
      navigator.pop(true);
    } on AuthFailure catch (failure) {
      // [AuthService] has already mapped the Firebase code to something a
      // player can act on, and it collapses the wrong-password family into one
      // message on purpose. Show it as given rather than re-interpreting it.
      if (!mounted) return;
      setState(() {
        _error = failure.message;
        _busy = false;
      });
    } catch (error, stack) {
      // ⛔ THE BARE CATCH IS NOT BELT-AND-BRACES: a platform or plugin error is
      // not an `AuthFailure`, and without this it would escape `_submit` with
      // `_busy` still true — a spinner that never stops on a dialog that cannot
      // be cancelled while busy.
      debugPrint('Reauthentication failed: $error\n$stack');
      if (!mounted) return;
      setState(() {
        _error = 'Something went wrong. Please try again.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return AlertDialog(
      backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text(
        'Confirm your password',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'For your security, re-enter your password to delete your account.',
            style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            obscureText: true,
            enabled: !_busy,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Password',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (_canSubmit) _submit();
            },
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: Color(0xFFD32F2F),
                  fontSize: 14,
                ),
              ),
            ),
        ],
      ),
      actions: [
        // ⚠️ DISABLED WHILE BUSY, DELIBERATELY. Cancelling mid-flight would pop
        // the dialog while a `reauthenticate` is still in the air, and the
        // `mounted` guard in `_submit` would then swallow a SUCCESS — leaving
        // the player re-authenticated with nothing to show for it.
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _canSubmit ? _submit : null,
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFD32F2F),
          ),
          child: _busy
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Delete account'),
        ),
      ],
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
    );
  }
}
