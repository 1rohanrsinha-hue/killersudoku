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
