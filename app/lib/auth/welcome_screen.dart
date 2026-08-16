import 'dart:async';

import 'package:flutter/material.dart';

import '../app_background.dart';

// ═══════════════════════════════════════════════════════════════════════════
// WELCOME SCREEN — copy-adapt from Splendid's lib/auth/welcome_screen.dart.
//
// ⭐ THE ONE ADAPTATION IS RETIRED AT P5, AND IT WAS RETIRED ON THE EXACT TERMS
// IT SET FOR ITSELF. It read: *"⚠️ ONE ADAPTATION, AND IT IS THE FONT.
// Splendid's greeting sets `fontFamily: 'Fraunces'`, a real shipped font in
// that repo (fonts/Fraunces_72pt-Bold.ttf, declared in its pubspec). Killer
// ships NO custom font, and its selection-screen wordmark is already a
// byte-for-byte port of Splendid's minus exactly that line. Dropping it here
// keeps the auth screens consistent with the screen the player reaches next,
// which is what a player actually sees; strict visual fidelity to Splendid
// loses to internal consistency. Decided by Rohan; **do not re-add the family
// without shipping the font AND re-taking the selection-wordmark decision
// alongside it.**"*
//
// ⛔ BOTH CONDITIONS WERE MET, WHICH IS WHY THIS IS A REVERSAL AND NOT A DRIFT:
// the TTF is shipped (`app/fonts/`, declared in `pubspec.yaml` at weight 700),
// and the selection wordmark was re-decided in the SAME commit rather than left
// behind. The internal-consistency argument is untouched — it is now satisfied
// with Fraunces on all three display strings instead of none.
//
// ⚠️ THIS GREETING IS NOT A WORDMARK. It reads "Welcome" / "Welcome back", never
// the app name; it takes the face because Splendid dresses this same widget in
// it and because the login screen pushes straight here.
//
// ⛔ THERE IS NO ANIMATION IN THIS FILE, AND ITS ABSENCE IS THE PORT BEING
// FAITHFUL RATHER THAN THE PORT BEING LAZY. The 1.5s hold is a plain Timer:
// no AnimationController, no Tween, no implicit-animation widget. The crossfades
// that make this screen appear and disappear are two AnimatedSwitchers in
// AuthGate (A4), not anything here.
// ═══════════════════════════════════════════════════════════════════════════

// Wording is provisional (Amit may change it) — every user-visible welcome
// string lives here so a reword is a one-place edit.
const kWelcomeGeneric = 'Welcome';
const kWelcomeReturning = 'Welcome back';

// Held at least this long, so the screen reads as a greeting rather than a
// flash. Starts at MOUNT and is the screen's only timer — the greeting itself
// is fixed at construction and never changes while the screen is up.
const _kMinimumHold = Duration(milliseconds: 1500);

// Replaces the post-login spinner outright — it is never shown after one.
//
// The greeting is STATIC: whichever of the two strings applies is chosen in
// initState and rendered unchanged until the screen goes away. It used to open
// generic and swap to "Welcome {name}" when a Firestore read landed, which put
// a text change in the middle of a screen the user was already reading. The
// name is gone, and with it the read, its timeout, and the crossfade that hid
// the swap. [returning] is the only input, and it comes off authFreshSignIn —
// no network, no failure mode, nothing to time out.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.returning,
    required this.onMinimumHoldElapsed,
  });

  final bool returning;
  final VoidCallback onMinimumHoldElapsed;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late final String _greeting;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    _greeting = widget.returning ? kWelcomeReturning : kWelcomeGeneric;
    _holdTimer = Timer(_kMinimumHold, () {
      if (mounted) widget.onMinimumHoldElapsed();
    });
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                _greeting,
                textAlign: TextAlign.center,
                style: TextStyle(
                  // ⭐ FRAUNCES (P5), AND THIS ONE IS THE GREETING RATHER THAN
                  // THE WORDMARK — it reads "Welcome" / "Welcome back", never
                  // the app name. It is dressed the same because Splendid
                  // dresses ITS greeting in Fraunces at this exact widget, and
                  // because this screen is pushed straight off the login
                  // screen: two consecutive full-screen display strings in two
                  // different typefaces is a seam the player would see.
                  fontFamily: 'Fraunces',
                  fontSize: 32,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: cs.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
