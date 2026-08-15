import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

// ═══════════════════════════════════════════════════════════════════════════
// AUTH STATE — copy-clean from Splendid's lib/auth/auth_state.dart.
//
// ⚠️ VERBATIM, AND THAT IS THE POINT. This file imports firebase_auth and
// foundation and nothing else — no Firestore, no screens, no Killer types — so
// there was nothing for the port to adapt. A future reader diffing it against
// Splendid should find it identical; if it has drifted, that drift is a bug
// rather than a Killer-specific decision.
//
// ⚠️ IT LANDS IN A1 RATHER THAN A2 BECAUSE main() CALLS initAuthState(), and
// A1's scope is the Firebase init plus that call. It is NOT gated on the
// shared-users/{uid} question that holds A2: nothing here touches Firestore.
// ═══════════════════════════════════════════════════════════════════════════

enum AuthStatus { unknown, signedIn, signedOut }

final authStatusNotifier = ValueNotifier<AuthStatus>(AuthStatus.unknown);

// True when the current signed-in session began with a sign-in during THIS app
// run; false when it was restored from disk at launch. Drives the welcome
// screen's "Welcome {name}" vs "Welcome back" — nothing else, and it is not a
// security signal.
//
// Auth state alone cannot tell the two apart: a restored session and a fresh
// sign-in both surface as signedIn. It is tracked here rather than in
// LoginScreen because sign-in has two call sites (sign in AND sign up), and a
// flag set in one of them would silently miss the other.
bool authFreshSignIn = false;

bool _initialized = false;
// authStateChanges() replays the RESTORED session (or absence of one) as its
// first emission, so a user present there was already signed in before launch.
// Only a later signedOut → signedIn transition is a real sign-in.
bool _sawFirstEmission = false;
StreamSubscription<User?>? _authStateSubscription;

// Must be called after Firebase.initializeApp() (and useAuthEmulator, in
// dev) has completed — authStateChanges() throws if Firebase isn't
// initialized yet. Idempotent: safe to call more than once.
void initAuthState() {
  if (_initialized) return;
  _initialized = true;
  _authStateSubscription = FirebaseAuth.instance.authStateChanges().listen((
    user,
  ) {
    if (user == null) {
      // Signing out clears it, so a sign-in later in the same run is correctly
      // read as fresh.
      authFreshSignIn = false;
    } else if (_sawFirstEmission &&
        authStatusNotifier.value != AuthStatus.signedIn) {
      authFreshSignIn = true;
    }
    _sawFirstEmission = true;
    authStatusNotifier.value = user == null
        ? AuthStatus.signedOut
        : AuthStatus.signedIn;
  });
}

void disposeAuthState() {
  _authStateSubscription?.cancel();
  _authStateSubscription = null;
  _initialized = false;
  _sawFirstEmission = false;
  authFreshSignIn = false;
}
