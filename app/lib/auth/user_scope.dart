import 'package:firebase_auth/firebase_auth.dart';

// ═══════════════════════════════════════════════════════════════════════════
// USER SCOPE — copy-clean from Splendid's lib/user_scope.dart.
//
// ⚠️ THE CODE HAS DIVERGED FROM THE PORT SOURCE, AND THIS IS WHERE. It read
// *"THE CODE IS VERBATIM; ONLY THE PATH AND THE NAMES IN THE COMMENTS MOVED"* —
// true until the compliance flip, which wrapped the resolution below in a
// try/catch that Splendid has no need for (its own gate is still mandatory).
// A future reader diffing the two files should expect that one difference and
// no other. Splendid keeps this at its lib root; Killer files it under auth/
// with the rest of the auth surface, and the repositories it names are Killer's
// stores.
// ═══════════════════════════════════════════════════════════════════════════

// Namespace for the no-signed-in-user case.
//
// ⭐ IT IS NOW AN ORDINARY, REACHABLE STATE RATHER THAN A HEDGE. This read
// *"requireAuth (landing with AuthGate at A4) is true, so a uid always exists;
// this keeps the key construction total rather than nullable if it is ever
// flipped"* — it HAS been flipped (auth/auth_gate.dart), so every guest's
// stats and saved game live under this literal. The totality that clause
// bought in advance is what made the flip a one-line change.
//
// Firebase uids are 28 alphanumeric characters, so a real uid can never collide
// with this literal.
const kGuestScope = 'guest';

// The single place that knows about BOTH Firebase Auth and the sentinel.
//
// ⛔ WHEN A STORE TAKES A SCOPE, IT TAKES IT AS A CONSTRUCTOR ARGUMENT AND NEVER
// IMPORTS firebase_auth ITSELF — that is what keeps `StatsStore` and
// `SavedGameStore` auth-agnostic and testable (construct them with any uid
// string), and it is the seam A5's whole prediction doc is barred on.
//
// ⛔ IT IS TOTAL: NO FIREBASE APP AND NO SIGNED-IN USER BOTH RESOLVE TO
// kGuestScope, AND IT THROWS FOR NEITHER. This read *"THIS THROWS WITH NO
// FIREBASE APP INITIALIZED, which is exactly why A5 needs an injected test
// scope"*, and that guarantee is deliberately REVERSED — the throw was a
// scope-correctness guard while `AuthGate` stood in front of everything, and
// `requireAuth = false` turned it into a launch crash.
//
// ⚠️ THE REASON IS STRUCTURAL, NOT DEFENSIVE HABIT. Under `requireAuth = false`
// the gate returns `SelectionScreen` immediately, so that screen's `initState`
// calls this on EVERY launch — including one where `Firebase.initializeApp`
// failed, which `main()` deliberately treats as non-fatal. Previously such a
// launch parked harmlessly on the gate's blank `_AuthSplash` and this was never
// reached; now an uncaught throw here is a red screen at first frame.
//
// ⛔ THE REAL-USER PATH IS UNCHANGED, AND THAT IS THE LINE THE catch MUST NOT
// CROSS. A live Firebase app with a signed-in user still resolves to that
// user's uid; only the no-app and no-user cases reach the sentinel. The catch
// is deliberately bare rather than `on FirebaseException` — the failure being
// bounded is "the plugin is not there", which surfaces differently under
// `flutter_test`, on a cold platform channel, and on a genuine init failure.
//
// ⚠️ A GUEST-SCOPED WRITE IS NOW A REACHABLE STATE RATHER THAN A BUG. What the
// old throw actually bought was a loud failure for an UNSCOPED TEST MOUNT; the
// suite keeps that coverage by asserting the sentinel directly
// (`test/auth/user_scope_seam_test.dart`), which is a stronger claim than
// "something threw".
//
// Do NOT call this to scope a teardown that runs after the Auth user is gone
// (e.g. account deletion): currentUser is null by then and this would return
// kGuestScope. Capture the uid before the delete and pass it explicitly.
String currentUserScope() {
  try {
    return FirebaseAuth.instance.currentUser?.uid ?? kGuestScope;
  } catch (_) {
    // No Firebase app — see the header. A guest namespace is the honest answer
    // here, and it is the same one a signed-out player gets.
    return kGuestScope;
  }
}
