import 'package:firebase_auth/firebase_auth.dart';
// ⚠️ `visibleForTesting` COMES THROUGH material.dart, UNLIKE `kDebugMode` —
// material re-exports foundation SELECTIVELY, which is why `main.dart` needs an
// explicit foundation import and this file does not. Adding one here is an
// `unnecessary_import` analyzer error, not a harmless duplicate.
import 'package:flutter/material.dart';

import '../app_background.dart';
// ⛔ THE LEAF, NEVER `auth_gate.dart`. That file imports
// `../screens/selection_screen.dart`, which imports `settings_screen.dart`,
// which imports THIS file — so reading `requireAuth` through the gate would
// close a cycle. `auth_config.dart` imports nothing, so this costs no
// transitive dependency at all.
import 'auth_config.dart';
import 'auth_service.dart';
import 'login_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// FEATURE GATE — the three-state resolver behind the logged-in-only features.
//
// ⛔ IT GATES A FEATURE. IT DOES NOT GATE THE APP, AND IT NEVER FORCES
// VERIFICATION. `requireAuth = false` (auth_gate.dart) makes gameplay reachable
// without an account, and an account is USABLE while unverified — nothing in
// this file may grow into a blocking wall in front of either. What it does is
// answer, for ONE feature at a time, whether the current user may use it, and
// offer them the way forward if not.
//
// ⚠️ WHY VERIFICATION IS A PROMPT AND NOT AN ENFORCED STEP. `_SignedInGate` used
// to hold every signed-in user at a verification screen until they clicked the
// link; it is unreachable while `requireAuth` is false, and it was deliberately
// NOT resurrected. So an unverified account is a normal, long-lived state, and
// a gated feature has to be able to explain itself to one — which is what the
// UNVERIFIED prompt is for, resend button included.
//
// ⛔ TWO CONSUMERS, AND THE SECOND IS THE REASON THIS IS A FILE AND NOT A
// PRIVATE HELPER: the wallpaper picker (settings_screen.dart) and the
// statistics entry point (selection_screen.dart). Both need the same three
// states and the same two prompts; a second copy would be free to drift on the
// question of what "allowed" means.
// ═══════════════════════════════════════════════════════════════════════════

/// Whether the current user may use a logged-in-only feature.
enum FeatureAccess {
  /// No signed-in user at all.
  guest,

  /// Signed in, but the email address has not been confirmed.
  unverified,

  /// Signed in and verified — the feature is available.
  allowed,
}

/// Test seam for [resolveFeatureAccess].
///
/// ⛔ A MODULE-LEVEL OVERRIDE RATHER THAN A THREADED PARAMETER, AND THE REASON
/// IS REACH: [resolveFeatureAccess] is called from `main()`'s restore, from a
/// settings row builder and from a header button's `onPressed`. Threading a
/// resolver through all three would put an auth concept into three widget APIs
/// that otherwise have no business knowing about one.
///
/// ⛔ AND WITHOUT IT THE ONLY TESTABLE STATE IS `guest`. `FirebaseAuth.instance`
/// is unreachable under `flutter_test` — the same fact `widget_test.dart` and
/// `user_scope.dart` both record — so the catch below answers `guest` for every
/// test, and neither `unverified` nor `allowed` could ever be exercised.
///
/// ⚠️ IT IS GLOBAL STATE AND MUST BE RESET IN `tearDown`, exactly like
/// `appWallpaperNotifier` and `authStatusNotifier`. A test that leaves it set
/// makes the next one read as an auth bug.
@visibleForTesting
FeatureAccess Function()? debugFeatureAccessOverride;

/// Resolves the current user's access to a gated feature.
///
/// ⛔ TOTAL, AND NEVER THROWS — the same contract, for the same reason, as
/// `currentUserScope()`. It is called during `restoreAppearance`, before the
/// first frame, on a launch where `Firebase.initializeApp` may legitimately
/// have failed (`main()` treats that as non-fatal). A throw here would be a red
/// screen at launch.
///
/// ⚠️ NO FIREBASE APP RESOLVES TO `guest`, WHICH IS THE FAIL-CLOSED DIRECTION
/// FOR A GATED FEATURE: it withholds the feature rather than granting it, and
/// it costs the user nothing they can see beyond a prompt.
FeatureAccess resolveFeatureAccess() {
  final override = debugFeatureAccessOverride;
  if (override != null) return override();
  // ⛔ THE AUTH-BYPASS SHORT-CIRCUIT, AND WITHOUT IT THE GATED FEATURES ARE
  // DEAD. While `requireAuth` is false nothing on the boot path signs anyone
  // in, so EVERY user resolves to `guest` — and `guest` is not `allowed`, so
  // the wallpaper picker and the statistics view become unreachable for the
  // entire user population. It mirrors `AuthGate.build`'s own
  // `if (!requireAuth)` short-circuit: one flag, one meaning, both readers.
  //
  // ⛔ IT WIDENS WHAT `allowed` MEANS, AND THE NEXT GATE AUTHOR MUST KNOW IT:
  // `allowed` now reads "verified, **OR** auth is switched off" — it is no
  // longer a claim that a signed-in, verified `User` exists. So a future gate
  // on something genuinely ACCOUNT-BOUND — a profile edit, a deletion,
  // anything that dereferences `currentUser` — MUST NOT gate on `allowed`
  // alone; it needs its own not-guest check, the way the settings ACCOUNT
  // section already does. `allowed` is a FEATURE-ACCESS answer, not proof of
  // identity.
  //
  // ⚠️ IT SITS BELOW THE TEST OVERRIDE DELIBERATELY, so every existing test
  // that drives a specific tier keeps driving it. Above the override, the
  // three-tier behaviour would be untestable while the flag is false.
  if (!requireAuth) return FeatureAccess.allowed;
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return FeatureAccess.guest;
    return user.emailVerified
        ? FeatureAccess.allowed
        : FeatureAccess.unverified;
  } catch (_) {
    return FeatureAccess.guest;
  }
}

/// The wallpaper that may actually be DISPLAYED for [storageKey].
///
/// ⭐ THE ONE PLACE THE WALLPAPER GATE IS EXPRESSED, so the launch path and the
/// auth-transition listener cannot disagree about it. Both call this.
///
/// ⛔ IT READS THE STORED KEY AND NEVER WRITES IT. A guest's or an unverified
/// user's stored choice is PRESERVED and merely not shown, which is what makes
/// the wallpaper come back on a verified sign-in instead of having to be picked
/// again. Anything here that called `GameSettingsStore().save` would destroy
/// that property silently.
AppWallpaper displayableWallpaper(String storageKey) =>
    resolveFeatureAccess() == FeatureAccess.allowed
        ? AppWallpaper.fromStorageKey(storageKey)
        : AppWallpaper.none;

/// Pushes the login screen and reports whether the user came back signed in.
///
/// ⭐ THE APP'S ONE SIGN-IN ROUTE. Extracted from [promptForFeatureAccess]'s
/// guest branch when the settings ACCOUNT section needed the same thing without
/// the dialog in front of it — a row already labelled "Sign in" asking "do you
/// want to sign in?" is a question the player has just answered. Both callers
/// push THIS, so the `onSignedIn` wiring exists once.
///
/// ⛔ IT REPORTS AUTH, NOT ACCESS. A brand-new account comes back signed in and
/// UNVERIFIED, so a caller gating a feature must re-resolve
/// [resolveFeatureAccess] afterwards rather than treating true as permission.
/// [promptForFeatureAccess] does exactly that.
Future<bool> pushSignIn(BuildContext context) async {
  final signedIn = await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      settings: const RouteSettings(name: 'login'),
      builder: (routeContext) => LoginScreen(
        // ⭐ THE EXIT THIS SCREEN OTHERWISE HAS NOT GOT — pops the pushed login
        // route with true, landing back where the player started.
        onSignedIn: () => Navigator.of(routeContext).pop(true),
      ),
    ),
  );
  return signedIn == true;
}

/// Shows the prompt appropriate to [access], or does nothing when the feature
/// is already [FeatureAccess.allowed].
///
/// [featureLabel] completes the sentence "Sign in to use ..." / "Verify your
/// email to use ..." — pass a lowercase noun phrase such as `'wallpapers'`.
///
/// Returns true when the prompt ended with the user gaining access, so a caller
/// can retry whatever the user was trying to do.
Future<bool> promptForFeatureAccess(
  BuildContext context, {
  required FeatureAccess access,
  required String featureLabel,
}) async {
  switch (access) {
    case FeatureAccess.allowed:
      return true;
    case FeatureAccess.guest:
      // ⛔ THE DIALOG ONLY ANSWERS "DO YOU WANT TO SIGN IN"; THE PUSH HAPPENS
      // HERE, AND THAT SPLIT IS LOAD-BEARING RATHER THAN TIDINESS. Pushing from
      // inside the dialog's own callback meant this Future completed the moment
      // the dialog popped — while the login screen was still open — so a caller
      // that awaited it and then re-checked access always re-checked too early
      // and concluded nothing had changed. Owning the push here makes the
      // returned Future mean "the whole flow is finished".
      //
      // ⚠️ AND IT KEEPS THE BARRIER OFF THE LOGIN FORM: the dialog is fully
      // closed before the route is pushed, rather than the form appearing under
      // a stacked modal barrier.
      final wantsSignIn = await showDialog<bool>(
            context: context,
            builder: (_) => _SignInPrompt(featureLabel: featureLabel),
          ) ??
          false;
      if (!wantsSignIn || !context.mounted) return false;
      if (!await pushSignIn(context)) return false;
      // ⛔ SIGNING IN IS NOT THE SAME AS GAINING ACCESS. A brand-new account is
      // unverified, so this re-resolves rather than returning true — the caller
      // is told whether the FEATURE is available, never merely whether auth
      // succeeded.
      return resolveFeatureAccess() == FeatureAccess.allowed;
    case FeatureAccess.unverified:
      return await showDialog<bool>(
            context: context,
            builder: (_) => _VerifyEmailPrompt(featureLabel: featureLabel),
          ) ??
          false;
  }
}

/// ⛔ THE OPAQUE CARD IS REQUIRED, NOT COSMETIC, AND THIS IS THE FOURTH SITE TO
/// NEED IT. M3 takes `AlertDialog`'s default background from
/// `surfaceContainerHigh`, which `AppTheme.wallpaper` sets at 15% alpha so a
/// photo reads through a card — an unfixed dialog renders as text over the
/// dimmed screen with no card at all. Same idiom as `_confirmLogout`,
/// `_confirmReset` and both terminal dialogs; the barrier is deliberately left
/// at the framework default.
Color? _dialogBackground() =>
    appWallpaperNotifier.value != AppWallpaper.none
        ? const Color(0xFF2A2A2A)
        : null;

class _SignInPrompt extends StatelessWidget {
  const _SignInPrompt({required this.featureLabel});

  final String featureLabel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _dialogBackground(),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('Sign in to use $featureLabel'),
      content: Text(
        'Create a free account or sign in to unlock $featureLabel. '
        'Your puzzles stay available either way.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          // ⛔ IT ONLY ANSWERS THE QUESTION — `promptForFeatureAccess` owns the
          // push. This used to push from here, which completed the caller's
          // Future before the login screen had even opened. See that function.
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Sign in'),
        ),
      ],
    );
  }
}

class _VerifyEmailPrompt extends StatefulWidget {
  const _VerifyEmailPrompt({required this.featureLabel});

  final String featureLabel;

  @override
  State<_VerifyEmailPrompt> createState() => _VerifyEmailPromptState();
}

/// ⭐ THE RESEND / RECHECK PAIR IS THE ONE FROM `_EmailVerificationScreen`,
/// REACHED THROUGH [AuthService] RATHER THAN COPIED. Both bodies moved to
/// `AuthService.sendVerificationEmail` and `AuthService.reloadAndCheckVerified`
/// when this became their second caller, and the gate screen now calls the same
/// two methods. There is one definition of each, not two.
class _VerifyEmailPromptState extends State<_VerifyEmailPrompt> {
  bool _busy = false;
  String? _message;

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await AuthService().sendVerificationEmail();
      if (mounted) setState(() => _message = 'Verification email sent.');
    } catch (_) {
      if (mounted) {
        setState(() => _message = "Couldn't send the email. Try again.");
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recheck() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final verified = await AuthService().reloadAndCheckVerified();
    if (!mounted) return;
    if (verified) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _message = 'Still not verified — check your inbox (and spam folder).';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      backgroundColor: _dialogBackground(),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('Verify your email to use ${widget.featureLabel}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'We sent a verification link to your email address. Open it, then '
            'tap "I\'ve verified".',
          ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _message!,
                style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        TextButton(
          onPressed: _busy ? null : _resend,
          child: const Text('Resend email'),
        ),
        FilledButton(
          onPressed: _busy ? null : _recheck,
          child: const Text("I've verified"),
        ),
      ],
    );
  }
}
