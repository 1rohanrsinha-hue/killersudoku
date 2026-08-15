// ═══════════════════════════════════════════════════════════════════════════
// APP IDENTITY — the app's player-facing name, in one place.
//
// ⏸ THE NAME IS AN OPEN PRODUCT QUESTION AND THIS CONST EXISTS BECAUSE OF IT.
// The final app name (and the publishing entity behind it) is Amit's call and
// is not yet made, so the auth screens needed a display string before there was
// a decided one. Routing it through a single const makes the eventual rename a
// ONE-LINE change instead of a hunt through screens.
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
// ⚠️ NOT YET THE ONLY SITE, AND THAT IS DELIBERATE FOR NOW.
// `screens/selection_screen.dart` still carries its own 'Killer Sudoku' literal
// under the same TODO(amit). Repointing it here is a one-line follow-up,
// DEFERRED TO A7 (this rung's docs pairing) rather than folded into the commit
// that introduced this const, because that screen is shipped and
// device-verified and a screen-porting commit has no business editing it.
// Until that lands, a rename is two edits, not one.
// ═══════════════════════════════════════════════════════════════════════════

/// The app's name as the player sees it.
///
/// ⏸ TODO(amit): PLACEHOLDER, pending the final app name and publishing entity.
/// It reads as the wordmark above the sign-in form, so whatever lands here is
/// the first thing a new player sees.
const kAppDisplayName = 'Killer Sudoku';
