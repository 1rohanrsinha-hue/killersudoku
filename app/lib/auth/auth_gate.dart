import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../app_background.dart';
import '../screens/selection_screen.dart';
import 'auth_service.dart';
import 'auth_state.dart';
import 'login_screen.dart';
import 'profile_service.dart';
import 'welcome_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// AUTH GATE — copy-adapt from Splendid's lib/auth/auth_gate.dart.
//
// ⚠️ ONE ADAPTATION, AND IT IS THE IMPORT. Splendid reaches SelectionScreen
// with `import '../main.dart' show SelectionScreen`, because its selection
// screen lives inside a 3,264-line main.dart. Killer's is its own file, so this
// imports '../screens/selection_screen.dart' directly. Everything else below is
// the port source.
//
// ⛔ THE GATE SWAPS ITS CHILD IN PLACE; IT DOES NOT PUSH A ROUTE. That is a
// structural property with consequences, not an implementation detail: a
// swapped-in screen is not a pushed route, so a NavigatorObserver never sees
// it, and popUntil((r) => r.isFirst) from a screen pushed ABOVE the gate lands
// back ON the gate rather than routing anywhere itself. A6's log-out and
// account-deletion flows both depend on exactly that.
// ═══════════════════════════════════════════════════════════════════════════

/// Whether the app requires a signed-in account to be playable.
///
/// ⭐ THE SINGLE NAMED CONST, AND THE ONE-LINE FLIP. Setting this to false
/// returns [SelectionScreen] straight from [AuthGate.build], bypassing every
/// auth screen below it, so making auth optional is one edit here and no edit
/// anywhere else.
///
/// ⛔ SHIPS **FALSE** — GAMEPLAY IS REACHABLE WITHOUT AN ACCOUNT. This read
/// *"Ships TRUE: auth is mandatory"*, and App Store guideline 5.1.1(v) is what
/// reversed it: an app may not require registration for features that do not
/// depend on an account, and the puzzle loop depends on none. Wallpapers and the
/// statistics VIEW remain gated, in their own screens.
///
/// ⚠️ THE WHOLE SIGNED-IN SUBTREE IS UNREACHABLE WHILE THIS IS FALSE, AND THAT
/// IS THE COST TO KNOW: [AuthGate.build] returns before its
/// `ValueListenableBuilder` is ever constructed, so `_SignedInGate` — and with
/// it the email-verification and profile-completion screens — is never mounted
/// by the gate. Sign-in reached from a pushed [LoginScreen] therefore has no
/// gate swapping underneath it; that path supplies its own exit.
///
/// ⚠️ IT IS ALSO WHY `kGuestScope` EXISTS (auth/user_scope.dart). This read
/// *"with auth mandatory a uid always exists"* — now false in the ordinary
/// case: a guest resolves to the sentinel, which is exactly the total,
/// never-nullable scope construction that clause anticipated.
const requireAuth = false;

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    if (!requireAuth) return const SelectionScreen();
    return ValueListenableBuilder<AuthStatus>(
      valueListenable: authStatusNotifier,
      builder: (context, status, _) {
        final Widget child;
        switch (status) {
          case AuthStatus.unknown:
            child = const _AuthSplash(key: ValueKey('splash'));
          case AuthStatus.signedOut:
            child = const LoginScreen(key: ValueKey('login'));
          case AuthStatus.signedIn:
            child = const _SignedInGate(key: ValueKey('signedIn'));
        }
        // Same treatment as _SignedInGate's own switcher, one level up. There
        // is no Navigator here either — AuthGate swaps LoginScreen for
        // _SignedInGate in place off authStatusNotifier, which used to hard-cut
        // straight into the welcome screen.
        //
        // This does NOT double-animate with the inner switcher: AnimatedSwitcher
        // adds its FIRST child with animate: false, so the _SignedInGate that
        // this one fades in does not also fade its own first child. The two
        // switchers are on different subtrees and never animate the same swap.
        // Same 400ms as the inner one and as the signup path's PageRouteBuilder,
        // so all three reveals are identical.
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: child,
        );
      },
    );
  }
}

class _SignedInGate extends StatefulWidget {
  const _SignedInGate({super.key});

  @override
  State<_SignedInGate> createState() => _SignedInGateState();
}

class _SignedInGateState extends State<_SignedInGate> {
  // Null until the profile read is issued. NOT assigned at mount: see build().
  Future<UserProfile?>? _profileCheck;
  // The welcome screen's 1.5s minimum hold. Routing needs BOTH this and the
  // profile read; whichever finishes second releases the gate.
  bool _welcomeHoldElapsed = false;

  void _recheckVerification() => setState(() {});

  @override
  Widget build(BuildContext context) {
    // NOT currentUser! — this used to be a safe force-unwrap because signing out
    // unmounted this gate instantly. It no longer does: AuthGate's switcher now
    // keeps the outgoing _SignedInGate alive for the 400ms of the crossfade,
    // during which currentUser is already null. Any rebuild in that window (the
    // hold timer's setState, a settling FutureBuilder) would throw on the bang.
    // _AuthSplash is a bare AppBackground with no content, so a rebuild caught
    // mid-fade-out renders as an empty background rather than crashing. It is a
    // safety net for a partly-transparent frame, not a screen anyone lands on.
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const _AuthSplash();
    // Verification is checked BEFORE profile completeness — a new,
    // unverified user must never skip the verify step just because a
    // profile happens to already exist.
    if (!user.emailVerified) {
      return _EmailVerificationScreen(onVerified: _recheckVerification);
    }
    // Issued lazily, on the first build where verification passes — NOT at
    // mount. At signup, signUp() signs the user in before writeProfile()
    // settles, so this State mounts while unverified AND doc-less; a read
    // issued in initState would complete false and stay pinned for the
    // session, routing a complete profile to _ProfileCompletionScreen after
    // "I've confirmed". The guard above must gate the READ, not just the
    // FutureBuilder it feeds.
    //
    // ??= is load-bearing beyond the fix: the read fires at most once per
    // session and is never re-issued on later rebuilds. Account deletion's
    // mid-failure edge depends on that — a doc deleted mid-session must not
    // hand control to _ProfileCompletionScreen. Do not reassign this field.
    final check = _profileCheck ??= ProfileService().fetchProfile(user.uid);
    return FutureBuilder<UserProfile?>(
      future: check,
      builder: (context, snapshot) {
        // hasData is NOT usable here: fetchProfile legitimately resolves to
        // null for a missing doc, and FutureBuilder reports hasData == false in
        // that case. Completion has to be read off connectionState instead.
        //
        // TODO: still no hasError recovery — a thrown read (offline /
        // permission-denied) holds this screen until restart. Deliberately NOT
        // routed on: an errored read tells us nothing about completeness, and
        // guessing "complete" would let a half-signed-up user skip the profile
        // form. What the user stares at while it hangs is the welcome screen,
        // not a spinner. Needs a design decision (retry? sign out?), not a
        // one-liner. Ported as-is, including the open question.
        final resolved =
            snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError;
        final Widget child;
        if (!resolved || !_welcomeHoldElapsed) {
          // The welcome screen REPLACES the spinner — it is never shown after
          // one. Its greeting is static and needs no network read of its own:
          // authFreshSignIn alone picks "Welcome" vs "Welcome back". The
          // profile read above still gates ROUTING (SelectionScreen vs profile
          // completion) — it just no longer feeds any text.
          child = WelcomeScreen(
            key: const ValueKey('welcome'),
            returning: !authFreshSignIn,
            onMinimumHoldElapsed: () {
              if (mounted) setState(() => _welcomeHoldElapsed = true);
            },
          );
        } else {
          child = snapshot.data?.isComplete == true
              ? const SelectionScreen(key: ValueKey('selection'))
              : const _ProfileCompletionScreen(key: ValueKey('profile'));
        }
        // There is no Navigator on this path — the gate swaps one widget for
        // another in place, which is why it used to hard-cut. AnimatedSwitcher
        // gives that swap a crossfade; its DEFAULT transitionBuilder is already
        // a FadeTransition, so this is a fade by construction, with no slide or
        // scale to accidentally introduce. It is a reveal, not a navigation.
        //
        // The keys are load-bearing: without them the switcher compares widget
        // types across a rebuild and can decide nothing changed. All three
        // branches are keyed, so all three crossfade identically.
        //
        // The welcome screen itself does NOT fade in on arrival: AnimatedSwitcher
        // adds its FIRST child with animate: false, so only the swap animates.
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          child: child,
        );
      },
    );
  }
}

// Shown only in the brief AuthStatus.unknown window at launch, where we do not
// yet know whether the user is signed in — so we cannot yet greet them, and
// must not (a signed-OUT user greeted with "Welcome back" then bounced to the
// login form would be a bug). Deliberately spinner-LESS: a spinner here would
// reintroduce exactly the spinner → welcome sequence this design removes.
class _AuthSplash extends StatelessWidget {
  const _AuthSplash({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: AppBackground(child: SizedBox.expand()));
  }
}

class _EmailVerificationScreen extends StatefulWidget {
  const _EmailVerificationScreen({required this.onVerified});

  final VoidCallback onVerified;

  @override
  State<_EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<_EmailVerificationScreen> {
  bool _busy = false;
  String? _message;

  Future<void> _resend() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      // ⭐ THROUGH [AuthService], NOT `FirebaseAuth` DIRECTLY. The body used to
      // live here as `currentUser!.sendEmailVerification()`; it moved to the
      // service when the unverified feature-gate prompt became a second caller,
      // so the two cannot drift. See `AuthService.sendVerificationEmail`.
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

  // ⛔ VERIFICATION IS DETECTED BY A MANUAL, USER-TRIGGERED reload() AND BY
  // NOTHING ELSE. There is no poll and no listener here, and that is structural
  // rather than an omission: emailVerified flipping does NOT emit on
  // authStateChanges(), so auth_state.dart's subscription cannot see it. This
  // button is the mechanism. (Verified by absence against the port source: no
  // Timer, no periodic, no dart:async import in this file.)
  Future<void> _recheck() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    // ⭐ THROUGH [AuthService], WHICH NOW OWNS THE reload()-AND-RE-READ PAIR —
    // including swallowing a failed reload into a plain "not verified", which
    // is the behaviour this method had inline. Second caller: the unverified
    // feature-gate prompt.
    final verified = await AuthService().reloadAndCheckVerified();
    if (!mounted) return;
    if (verified) {
      widget.onVerified();
      return;
    }
    setState(() {
      _busy = false;
      _message = 'Still not verified — check your inbox (and spam folder).';
    });
  }

  Future<void> _signOut() => AuthService().signOut();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 32,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Verify your email',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'We sent a verification link to $email.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_message != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Text(
                          _message!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    FilledButton(
                      onPressed: _busy ? null : _recheck,
                      child: _busy
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Text("I've confirmed"),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _busy ? null : _resend,
                      child: const Text('Resend email'),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _busy ? null : _signOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCompletionScreen extends StatefulWidget {
  const _ProfileCompletionScreen({super.key});

  @override
  State<_ProfileCompletionScreen> createState() =>
      _ProfileCompletionScreenState();
}

class _ProfileCompletionScreenState extends State<_ProfileCompletionScreen> {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  Region? _selectedRegion;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_loading &&
      _firstNameController.text.trim().isNotEmpty &&
      _lastNameController.text.trim().isNotEmpty &&
      _selectedRegion != null;

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final user = FirebaseAuth.instance.currentUser!;
    try {
      await ProfileService().writeProfile(
        uid: user.uid,
        email: user.email ?? '',
        firstName: _firstNameController.text.trim(),
        lastName: _lastNameController.text.trim(),
        region: _selectedRegion!,
      );
      if (mounted) {
        // This push REPLACES the gate rather than returning to it, so a new
        // signup would otherwise be the one sign-in path that never sees a
        // welcome.
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            // ⚠️ NAMED, THOUGH NOTHING READS IT YET. In Splendid this makes a
            // screen-view observer log the route; Killer has no analytics
            // layer (monetisation chunk), so the name is inert here and is
            // kept only so the route is not anonymous when one lands.
            settings: const RouteSettings(name: 'welcome'),
            builder: (_) => const _PostSignupWelcome(),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = "Couldn't save your profile. Please try again.",
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signOut() => AuthService().signOut();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // In wallpaper mode the dropdown popup surface is translucent, so the form
    // shows through the open region list. Give it an opaque dark menu there;
    // light/dark keep their default (null).
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                24,
                32,
                24,
                32 + MediaQuery.of(context).viewInsets.bottom,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Complete your profile',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        border: Border.all(color: cs.outline, width: 1),
                        borderRadius: BorderRadius.circular(12),
                        color: cs.surface,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _firstNameController,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.next,
                            enabled: !_loading,
                            decoration: const InputDecoration(
                              labelText: 'First name',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) =>
                                FocusScope.of(context).nextFocus(),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _lastNameController,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.done,
                            enabled: !_loading,
                            decoration: const InputDecoration(
                              labelText: 'Last name',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) =>
                                FocusScope.of(context).unfocus(),
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<Region>(
                            initialValue: _selectedRegion,
                            dropdownColor: wallpaperActive
                                ? const Color(0xFF2A2A2A)
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Region',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final r in Region.values)
                                DropdownMenuItem(
                                  value: r,
                                  child: Text(r.displayName),
                                ),
                            ],
                            onChanged: _loading
                                ? null
                                : (r) => setState(() => _selectedRegion = r),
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
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _canSubmit ? _submit : null,
                            child: _loading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Save and continue'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _loading ? null : _signOut,
                      child: const Text('Sign out'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// The just-completed-signup welcome. Same screen and same minimum hold as the
// gate's. returning: false is always right here — a signup is a fresh sign-in
// by definition.
class _PostSignupWelcome extends StatelessWidget {
  const _PostSignupWelcome();

  @override
  Widget build(BuildContext context) {
    return WelcomeScreen(
      returning: false,
      onMinimumHoldElapsed: () {
        if (!context.mounted) return;
        // This path DOES go through a Navigator, so unlike the gate it was
        // already animating — with the default platform push (a slide on iOS).
        // PageRouteBuilder replaces that with the same 400ms fade the gate now
        // uses, so a brand-new signup and a returning sign-in reveal the game
        // identically instead of one sliding and one crossfading.
        Navigator.of(context).pushReplacement(
          PageRouteBuilder<void>(
            transitionDuration: const Duration(milliseconds: 400),
            pageBuilder: (context, animation, secondaryAnimation) =>
                const SelectionScreen(),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) =>
                    FadeTransition(opacity: animation, child: child),
          ),
        );
      },
    );
  }
}
