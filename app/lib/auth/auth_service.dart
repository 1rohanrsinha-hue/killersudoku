import 'package:firebase_auth/firebase_auth.dart';

// ═══════════════════════════════════════════════════════════════════════════
// AUTH SERVICE — copy-clean from Splendid's lib/auth/auth_service.dart.
//
// ⚠️ VERBATIM BELOW THIS HEADER. It imports firebase_auth and nothing else, and
// touches no Killer type, so there was nothing for the port to adapt. A future
// reader diffing it against Splendid should find it identical; drift is a bug
// rather than a Killer-specific decision.
//
// ⛔ EMAIL/PASSWORD, NOT EMAIL-LINK AND NOT OTP — createUserWithEmailAndPassword
// and signInWithEmailAndPassword. Verified by absence against the port source:
// no signInWithEmailLink, sendSignInLinkToEmail, oobCode or smsCode path exists
// anywhere in Splendid's auth. Email VERIFICATION is a separate thing and is a
// clickable link (sendEmailVerification), fired at signup by LoginScreen and
// re-fired manually from the verification screen; both land at A3/A4.
// ═══════════════════════════════════════════════════════════════════════════

class AuthFailure implements Exception {
  final String message;
  const AuthFailure(this.message);
}

class AuthService {
  User? get currentUser => FirebaseAuth.instance.currentUser;

  Stream<User?> authStateChanges() => FirebaseAuth.instance.authStateChanges();

  Future<UserCredential> signUp({
    required String email,
    required String password,
  }) async {
    try {
      return await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyMessage(e));
    }
  }

  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    try {
      return await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyMessage(e));
    }
  }

  Future<void> signOut() => FirebaseAuth.instance.signOut();

  // Re-verifies the signed-in user's password. Account deletion calls this
  // unconditionally rather than optimistically deleting and catching
  // requires-recent-login, so the password prompt is always deliberate.
  Future<void> reauthenticate(String password) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) {
      throw const AuthFailure('You are not signed in.');
    }
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email!, password: password),
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyMessage(e));
    }
  }

  Future<void> deleteAccount() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const AuthFailure('You are not signed in.');
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyMessage(e));
    }
  }

  /// Re-sends the verification link to the signed-in user.
  ///
  /// ⭐ RELOCATED HERE, NOT REINVENTED. This was
  /// `_EmailVerificationScreenState._resend`'s body in `auth_gate.dart`, which
  /// reached `FirebaseAuth.instance.currentUser!` directly. It moved because a
  /// SECOND caller appeared — the unverified prompt in `auth/feature_gate.dart`
  /// — and two screens hand-rolling the same call is how they drift.
  ///
  /// ⛔ NULL-SAFE WHERE THE ORIGINAL WAS NOT. The screen version force-unwrapped
  /// `currentUser`, which was safe there because the gate only ever built that
  /// screen for a signed-in user. The prompt has no such guarantee — it can be
  /// opened and left open across a sign-out — so this throws [AuthFailure] like
  /// every other method here rather than a null-check error.
  Future<void> sendVerificationEmail() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const AuthFailure('You are not signed in.');
    try {
      await user.sendEmailVerification();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyMessage(e));
    }
  }

  /// Re-reads the user from the server and reports whether the email is now
  /// verified.
  ///
  /// ⛔ A MANUAL, CALLER-TRIGGERED `reload()` IS THE ONLY DETECTION MECHANISM,
  /// AND THAT IS STRUCTURAL RATHER THAN AN OMISSION: `emailVerified` flipping
  /// does NOT emit on `authStateChanges()`, so `auth_state.dart`'s subscription
  /// cannot see it and no listener or poll exists anywhere. A button calling
  /// this is how verification is noticed. (Relocated from
  /// `_EmailVerificationScreenState._recheck`, whose comment said the same.)
  ///
  /// ⚠️ A FAILED RELOAD IS REPORTED AS "NOT VERIFIED", NEVER AS A THROW. The
  /// original swallowed the reload error and fell through to its
  /// not-yet-verified branch; that behaviour is preserved, because a network
  /// blip and an unverified account should both leave the caller telling the
  /// player to try again.
  Future<bool> reloadAndCheckVerified() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    try {
      await user.reload();
    } catch (_) {
      // Deliberately ignored — see above.
    }
    return FirebaseAuth.instance.currentUser?.emailVerified ?? false;
  }

  Future<void> sendPasswordReset({required String email}) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyMessage(e));
    }
  }

  // Collapses user-not-found/wrong-password/invalid-credential into one
  // message — production Firebase already collapses these three into
  // invalid-credential, but the emulator still emits them granularly, so
  // mapping all three the same way avoids leaking which case applies
  // (account-enumeration hygiene).
  String _friendlyMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'That email address looks invalid.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect email or password.';
      case 'email-already-in-use':
        return 'An account already exists for that email.';
      case 'weak-password':
        return 'Please choose a stronger password.';
      case 'operation-not-allowed':
        return 'Email/password sign-in is not enabled.';
      case 'requires-recent-login':
        return 'For your security, please sign in again before deleting your account.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'network-request-failed':
        return 'Network error. Check your connection and try again.';
      default:
        return 'Something went wrong. Please try again.';
    }
  }
}
