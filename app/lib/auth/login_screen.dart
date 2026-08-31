import 'package:flutter/material.dart';

import '../app_background.dart';
import '../app_identity.dart';
import 'auth_service.dart';
import 'profile_service.dart';

// ═══════════════════════════════════════════════════════════════════════════
// LOGIN SCREEN — copy-adapt from Splendid's lib/auth/login_screen.dart.
//
// ⛔ IT IS THE FIRST SCREEN A SIGNED-OUT PLAYER SEES. There is no pre-login
// welcome and no splash ahead of it: AuthGate (A4) renders it directly for
// AuthStatus.signedOut. The WelcomeScreen in this directory comes AFTER
// sign-in, not before it.
//
// TWO ADAPTATIONS, BOTH DECIDED BEFORE THIS FILE WAS WRITTEN:
//
//   FONT      ⭐ RETIRED AT P5 — KILLER SHIPS FRAUNCES NOW, and this wordmark
//             sets it. ⚠️ THIS ADAPTATION READ: *"Splendid's wordmark sets
//             `fontFamily: 'Fraunces'`. Killer ships no custom font and its
//             selection-screen wordmark already drops that one line, so the
//             wordmark here matches the screen the player reaches next."*
//             ⛔ ITS REASONING WAS NEVER "Fraunces is wrong for Killer" — it
//             was "match the neighbouring screen", and that constraint is what
//             P5 satisfied in the other direction: the TTF is bundled
//             (`pubspec.yaml`, weight 700 only) and all three display strings
//             — this wordmark, the selection header's, and the welcome
//             greeting — now set it together. **The adaptation is reversed, not
//             violated.**
//   WORDMARK  the literal 'Splendid Sudoku' becomes [kAppDisplayName], because
//             the final app name is an open product question. The const is the
//             one-line rename point; the string it currently holds is a
//             placeholder, not a decision.
//
// ⚠️ SIGNUP COLLECTS THE PROFILE INLINE, WHICH IS WHY THIS SCREEN IMPORTS
// ProfileService. The create-account mode adds first name, last name and region
// to the form and writes users/{uid} straight after the Auth account exists.
// AuthGate's separate profile-completion screen (A4) is the RECOVERY path for
// when that write fails, not the normal one.
// ═══════════════════════════════════════════════════════════════════════════

enum _Mode { signIn, createAccount }

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.onSignedIn});

  /// Called once auth has succeeded, for a [LoginScreen] that was PUSHED.
  ///
  /// ⛔ IT EXISTS BECAUSE THIS SCREEN HAS NO SUCCESS EXIT OF ITS OWN, AND NEVER
  /// DID. Its only exit was indirect: `signIn()` moves `authStatusNotifier`,
  /// and `AuthGate` swapped this screen out from underneath. `requireAuth =
  /// false` disabled exactly that — the gate returns `SelectionScreen` before
  /// its `ValueListenableBuilder` is ever built — so a pushed instance would
  /// sign the user in successfully and then just sit there.
  ///
  /// ⭐ NULL MEANS THE ROOT USAGE AND IS BYTE-IDENTICAL TO THE OLD BEHAVIOUR:
  /// no pop, no callback, nothing but the spinner clearing. That path is
  /// currently unreachable (the gate no longer renders this screen) but is kept
  /// working so flipping `requireAuth` back is still a one-line change.
  ///
  /// ⚠️ IT FIRES ON AUTH SUCCESS, NOT ON VERIFICATION. A create-account flow
  /// invokes it with an unverified user, which is correct: an account is usable
  /// while unverified, and only individual gated features prompt to verify.
  final VoidCallback? onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  Region? _selectedRegion;
  _Mode _mode = _Mode.signIn;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    super.dispose();
  }

  bool get _canSubmit {
    if (_loading) return false;
    if (_emailController.text.trim().isEmpty) return false;
    if (_passwordController.text.isEmpty) return false;
    if (_mode == _Mode.createAccount) {
      if (_firstNameController.text.trim().isEmpty) return false;
      if (_lastNameController.text.trim().isEmpty) return false;
      if (_selectedRegion == null) return false;
    }
    return true;
  }

  void _toggleMode() {
    setState(() {
      _mode = _mode == _Mode.signIn ? _Mode.createAccount : _Mode.signIn;
      _error = null;
      _passwordController.clear();
      _firstNameController.clear();
      _lastNameController.clear();
      _selectedRegion = null;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    // ⛔ A FLAG RATHER THAN TWO INLINE `onSignedIn` CALLS, AND THE REASON IS THE
    // `finally` BELOW. The callback pops this route, so invoking it inside the
    // try would run the `finally`'s `setState` against an unmounted State. Set
    // at BOTH success points; invoked once, after the spinner has been cleared.
    var succeeded = false;
    try {
      if (_mode == _Mode.signIn) {
        await AuthService().signIn(email: email, password: password);
        succeeded = true;
      } else {
        final credential = await AuthService().signUp(
          email: email,
          password: password,
        );
        final user = credential.user;
        if (user != null) {
          // Best-effort: not testable against the emulator (no real email
          // sent) — wired now so the real-project swap gets it for free.
          //
          // ⚠️ THIS IS THE ONLY AUTOMATIC SEND. A returning UNVERIFIED user
          // signing in gets no resend: AuthGate's verification screen (A4) shows
          // them a manual "Resend email" button instead. Deliberate, and it is
          // why that button exists.
          try {
            await user.sendEmailVerification();
          } catch (_) {
            // Deliberately ignored — see comment above.
          }
          try {
            await ProfileService().writeProfile(
              uid: user.uid,
              email: email,
              firstName: _firstNameController.text.trim(),
              lastName: _lastNameController.text.trim(),
              region: _selectedRegion!,
            );
          } catch (e, st) {
            // Auth already succeeded — don't block the user on a profile write
            // failure. AuthGate is the recovery path: it re-checks profile
            // completeness on next launch. Log the real error though, so a
            // genuine write failure isn't invisible.
            debugPrint('Profile write failed after signup: $e\n$st');
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    "Account created, but we couldn't save your profile. "
                    "We'll ask again next time you sign in.",
                  ),
                ),
              );
            }
          }
        }
        // ⭐ THE SECOND SUCCESS POINT. Set AFTER the profile write, but NOT
        // conditional on it: `writeProfile`'s own catch already decided that a
        // failed profile write must not block a user whose Auth account exists.
        // Gating this on it would re-introduce exactly that block.
        //
        // ⚠️ THE USER IS UNVERIFIED HERE, AND THAT IS CORRECT. An account is
        // usable while unverified; only individual gated features prompt.
        succeeded = true;
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
    // ⛔ AFTER THE `finally`, AND `mounted`-GUARDED. Null (the AuthGate root
    // usage) leaves this a no-op, which is byte-for-byte the old behaviour.
    if (succeeded && mounted) widget.onSignedIn?.call();
  }

  Future<void> _forgotPassword() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'Enter your email above first.');
      return;
    }
    // Enumeration-safe: show the same confirmation whether or not an
    // account exists for this email, same principle as AuthService's
    // collapsed sign-in error mapping.
    try {
      await AuthService().sendPasswordReset(email: email);
    } on AuthFailure catch (_) {
      // Deliberately ignored — see comment above.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'If an account exists for that email, a reset link has been sent.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isSignIn = _mode == _Mode.signIn;
    // In wallpaper mode the dropdown popup surface is translucent, so the form
    // shows through the open region list. Give it an opaque dark menu there;
    // light/dark keep their default (null). Same idiom as the settings
    // screen's dropdown and both terminal dialogs.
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
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        kAppDisplayName,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          // ⭐ THE WORDMARK FACE (P5) — see the FONT note in
                          // this file's header, and `pubspec.yaml` for the
                          // weight-700-only caveat.
                          fontFamily: 'Fraunces',
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isSignIn ? 'Sign In' : 'Create Account',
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
                            controller: _emailController,
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            enabled: !_loading,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) =>
                                FocusScope.of(context).nextFocus(),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _passwordController,
                            obscureText: true,
                            enabled: !_loading,
                            textInputAction: isSignIn
                                ? TextInputAction.done
                                : TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Password',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) {
                              if (isSignIn) {
                                if (_canSubmit) _submit();
                              } else {
                                FocusScope.of(context).nextFocus();
                              }
                            },
                          ),
                          if (!isSignIn) ...[
                            const SizedBox(height: 16),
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
                                  : (r) =>
                                        setState(() => _selectedRegion = r),
                            ),
                          ],
                          if (isSignIn)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _loading ? null : _forgotPassword,
                                child: const Text('Forgot password?'),
                              ),
                            )
                          else
                            const SizedBox(height: 8),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                _error!,
                                style: const TextStyle(
                                  color: Color(0xFFD32F2F),
                                  fontSize: 14,
                                ),
                              ),
                            ),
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
                                : Text(isSignIn ? 'Sign In' : 'Create Account'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _loading ? null : _toggleMode,
                      child: Text(
                        isSignIn
                            ? "Don't have an account? Create one"
                            : 'Already have an account? Sign in',
                      ),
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
