import 'package:firebase_auth/firebase_auth.dart';

// ═══════════════════════════════════════════════════════════════════════════
// USER SCOPE — copy-clean from Splendid's lib/user_scope.dart.
//
// ⚠️ THE CODE IS VERBATIM; ONLY THE PATH AND THE NAMES IN THE COMMENTS MOVED.
// Splendid keeps this at its lib root; Killer files it under auth/ with the
// rest of the auth surface, and the repositories it names are Killer's stores.
// ═══════════════════════════════════════════════════════════════════════════

// Namespace for the no-signed-in-user case. requireAuth (landing with AuthGate
// at A4) is true, so a uid always exists; this keeps the key construction total
// rather than nullable if it is ever flipped. Firebase uids are 28 alphanumeric
// characters, so a real uid can never collide with this literal.
const kGuestScope = 'guest';

// The single place that knows about BOTH Firebase Auth and the sentinel.
//
// ⏸ ITS CONSUMERS DO NOT EXIST YET, AND THAT IS THE COMMIT BOUNDARY RATHER THAN
// AN OVERSIGHT. `StatsStore` and `SavedGameStore` are still STATIC and
// DEVICE-GLOBAL; they become uid-carrying instances at A5, which is where this
// function acquires its call sites. It lands here because it is auth-layer code
// and belongs beside the service that resolves the uid.
//
// ⛔ WHEN THEY DO TAKE IT, THEY TAKE IT AS A CONSTRUCTOR ARGUMENT AND NEVER
// IMPORT firebase_auth THEMSELVES — that is what keeps them auth-agnostic and
// testable (construct them with any uid string), and it is the seam A5's whole
// prediction doc is barred on.
//
// ⛔ THIS THROWS WITH NO FIREBASE APP INITIALIZED, which is exactly why A5 needs
// an injected test scope: `FirebaseAuth.instance` is unreachable under
// `flutter_test`, so any store call that resolves scope through here would fail
// at mount rather than fall back to the sentinel.
//
// Do NOT call this to scope a teardown that runs after the Auth user is gone
// (e.g. account deletion): currentUser is null by then and this would return
// kGuestScope. Capture the uid before the delete and pass it explicitly.
String currentUserScope() =>
    FirebaseAuth.instance.currentUser?.uid ?? kGuestScope;
