import 'package:cloud_firestore/cloud_firestore.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PROFILE SERVICE — copy-adapt from Splendid's lib/auth/profile_service.dart.
//
// ⛔ THE `users` COLLECTION IS SHARED WITH SPLENDID, BY DECISION, NOT BY
// ACCIDENT. Killer is registered into the SAME Firebase project (sudoku-b934f),
// so this writes the SAME users/{uid} documents Splendid writes: one Sarus
// account across both apps, one profile, one owner-locked doc. Confirmed with
// Rohan before this file was written.
//
// ⛔ AND IT IS IDENTITY, NOT SYNC. Decision 6 removed cloud sync from scope
// permanently: accounts and email verification live in Firebase, and game data
// — boards, settings, stats, seen-state — stays ON-DEVICE. Nothing in this file
// may ever grow a game-state field.
//
// ⚠️ TWO PROPERTIES OF SPLENDID'S SIDE WERE VERIFIED BY READING BEFORE THE
// SHARED SCHEMA WAS TOUCHED, because the effect is on live production data:
//
//   RULES  Splendid's firestore.rules allows read/write on users/{uid} purely
//          on ownership (request.auth.uid == uid). There is no `hasOnly`, no
//          key allowlist and no field validation, so the extra field written
//          below is accepted. ⚠️ That is the REPO copy; the deployed console
//          rules cannot be proven from a repo and were confirmed separately.
//   READ   Splendid's fetchProfile pulls exactly firstName/lastName/region off
//          the map and ignores every other key, degrading a missing field to ''
//          rather than throwing. An unknown field is invisible to it and cannot
//          crash its gate.
// ═══════════════════════════════════════════════════════════════════════════

/// Marks which app CREATED the account, written once at signup.
///
/// ⛔ A STABLE DATA VALUE, NOT A DISPLAY NAME. It is deliberately NOT threaded
/// through the app's display-name const: the app's marketing name is an open
/// product question, and repointing this at it would split the stored data into
/// two values meaning the same thing, with no way to tell them apart after the
/// fact. **If the app is renamed, this literal does not move.**
const kSignupApp = 'killer';

enum Region {
  africa,
  asia,
  europe,
  northAmerica,
  southAmerica,
  oceania;

  String get displayName {
    switch (this) {
      case Region.africa:
        return 'Africa';
      case Region.asia:
        return 'Asia';
      case Region.europe:
        return 'Europe';
      case Region.northAmerica:
        return 'North America';
      case Region.southAmerica:
        return 'South America';
      case Region.oceania:
        return 'Oceania';
    }
  }
}

class ProfileService {
  /// Writes the profile document, replacing any existing one.
  ///
  /// ⛔ `.set()` WITHOUT `SetOptions(merge: true)` IS A FULL REPLACE, AND IT IS
  /// KEPT FAITHFUL TO THE PORT SOURCE DELIBERATELY. The consequence on a SHARED
  /// collection was traced rather than assumed: a later Splendid write to the
  /// same uid would drop [kSignupApp]. Splendid calls its own writeProfile at
  /// exactly two sites — signup (a brand-new uid, nothing to lose) and its
  /// profile-completion recovery screen, which is reachable only when the doc is
  /// missing or incomplete. A Killer-signed-up user has a COMPLETE profile, so
  /// Splendid's gate routes them past it without writing. **The wipe path is
  /// therefore effectively unreachable**, and switching to a merge write would
  /// change replace semantics for every field to remove a risk that is not
  /// there.
  Future<void> writeProfile({
    required String uid,
    required String email,
    required String firstName,
    required String lastName,
    required Region region,
  }) {
    return FirebaseFirestore.instance.collection('users').doc(uid).set({
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'region': region.name,
      // ⛔ THIS MARKS ACCOUNTS CREATED IN KILLER. IT DOES NOT MARK USERS WHO
      // PLAY KILLER, AND IT MUST NEVER BE READ AS A USAGE METRIC.
      //
      // This is the ONLY Killer-side addition to a schema shared with Splendid.
      // It is written at SIGNUP and nowhere else, which bounds exactly what it
      // can answer:
      //
      //   present ('killer')  the account was CREATED through this app.
      //   absent              the account was created in Splendid, or predates
      //                       the field entirely.
      //
      // ⚠️ THE UNDERCOUNT IS BY DESIGN AND IS NOT A BUG TO FIX HERE. A user who
      // signed up in Splendid and later installs Killer signs IN, never UP — the
      // gate finds a complete profile and never writes — so they play Killer and
      // carry no marker. A `signupApp == 'killer'` query therefore UNDERCOUNTS
      // Killer players, and answering "who plays Killer" instead would need a
      // write on the sign-in path: new behaviour, its own scoped decision, and
      // deliberately not built here.
      'signupApp': kSignupApp,
    });
  }

  // Deletes the profile doc. Account deletion calls this BEFORE deleting the
  // Auth user, while the owner-lock rule (request.auth.uid == uid) still
  // permits the write — the reverse order would strand a doc no one can ever
  // delete. Idempotent: Firestore treats deleting a missing doc as success,
  // so retrying after a partial failure is safe.
  //
  // ⚠️ ON A SHARED COLLECTION THIS DELETES THE SARUS ACCOUNT'S PROFILE, not a
  // Killer-only record — the same doc Splendid reads. That is what "one account
  // across both apps" means, and it is the intended behaviour of deleting an
  // account rather than a Killer-specific side effect.
  Future<void> deleteProfile(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid).delete();

  // Superseded isProfileComplete(): AuthGate needs the completeness answer AND
  // the welcome screen needs firstName, and both come off the same document —
  // so this is one read serving both, not two reads racing each other.
  //
  // A missing doc returns null (the partial-failure recovery case — AuthGate
  // routes those users back to profile completion). Missing individual fields
  // degrade to '' rather than throwing, so a half-written doc reads as
  // incomplete instead of crashing the gate.
  //
  // ⚠️ IT DELIBERATELY DOES NOT READ signupApp. That field is write-only from
  // the app's point of view — a query-side marker — and reading it would invite
  // a routing decision keyed on which app created the account, which is exactly
  // what a shared single account is not.
  Future<UserProfile?> fetchProfile(String uid) async {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get();
    final data = doc.data();
    if (data == null) return null;
    return UserProfile(
      firstName: (data['firstName'] as String?) ?? '',
      lastName: (data['lastName'] as String?) ?? '',
      region: (data['region'] as String?) ?? '',
    );
  }
}

class UserProfile {
  const UserProfile({
    required this.firstName,
    required this.lastName,
    required this.region,
  });

  final String firstName;
  final String lastName;
  final String region;

  // "Complete" = all three fields present and non-empty — the same rule the old
  // isProfileComplete() applied, moved onto the data it describes.
  bool get isComplete =>
      firstName.isNotEmpty && lastName.isNotEmpty && region.isNotEmpty;
}
