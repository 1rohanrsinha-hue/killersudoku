// ═══════════════════════════════════════════════════════════════════════════
// APP IDENTITY — the app's player-facing name, in one place.
//
// ✅ THE NAME IS RESOLVED — 'Splendid Killer Sudoku', confirmed by Amit. This
// read *"⏸ THE NAME IS AN OPEN PRODUCT QUESTION ... is not yet made"*: the
// const exists because the auth screens needed a display string before there
// was a decided one, and routing it through a single const made the rename a
// ONE-LINE change instead of a hunt through screens. It did exactly that.
//
// ⛔ IT IS A DISPLAY STRING AND NOTHING ELSE. It may change freely, including
// after launch, because nothing is stored under it.
//
// ⛔ DO NOT REPOINT `kSignupApp` (auth/profile_service.dart) AT THIS. That one
// is a STABLE DATA VALUE written into shared Firestore documents: tying it to a
// display name would split the stored data into two values meaning the same
// thing the moment the app is renamed, with no way to tell them apart after the
// fact. The two look similar and are opposites. See its own doc comment.
//
// ⭐ IT IS NOW THE ONLY SITE, AND A RENAME IS GENUINELY ONE EDIT. This read
// *"NOT YET THE ONLY SITE ... `screens/selection_screen.dart` still carries its
// own 'Killer Sudoku' literal ... Until that lands, a rename is two edits, not
// one."* A7 landed it: the selection screen's wordmark reads this const, so the
// two user-visible wordmarks (the login screen's and the selection screen's)
// resolve from here.
//
// ⚠️ THE DEFERRAL WAS DELIBERATE AND IS WORTH KEEPING VISIBLE: the repoint was
// held out of A3 because that screen is shipped and device-verified, and a
// screen-PORTING commit had no business editing it. It landed in the docs
// pairing instead, where it is the only production line in the commit.
// ═══════════════════════════════════════════════════════════════════════════

/// The app's name as the player sees it.
///
/// ✅ CONFIRMED BY AMIT — no longer a placeholder, and the `TODO(amit)` that
/// stood here is discharged. It reads as the wordmark above the sign-in form
/// and in the selection header, so it is the first thing a new player sees.
const kAppDisplayName = 'Splendid Killer Sudoku';
