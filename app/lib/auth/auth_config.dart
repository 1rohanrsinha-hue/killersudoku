// ═══════════════════════════════════════════════════════════════════════════
// AUTH CONFIG — THE LEAF THAT HOLDS THE AUTH-BYPASS FLIP.
//
// ⛔ THIS FILE IMPORTS NOTHING, AND THAT EMPTINESS IS THE WHOLE POINT — it is a
// structural guarantee, not a stylistic preference. `requireAuth` lived in
// `auth_gate.dart`, which imports `../screens/selection_screen.dart`, which
// imports `settings_screen.dart`. So any file that needed the flag and was
// itself reachable from a screen would have closed a cycle:
//
//     settings_screen → auth_gate → selection_screen → settings_screen
//
// `feature_gate.dart` is exactly such a file: it is imported by both screens
// AND needs the flag. Extracting the const to a leaf is what lets it read the
// flag without dragging the gate and the screen graph in behind it.
//
// ⛔ SO: ANYTHING READING `requireAuth` MUST IMPORT **THIS** FILE, NEVER
// `auth_gate.dart`. Re-exporting it from the gate, or reading it through the
// gate "because that is where it used to live", silently restores the cycle
// this file exists to break.
//
// ⛔ AND NOTHING FROM `lib/` MAY EVER BE IMPORTED HERE. A single import of a
// screen, a service or a widget makes this a non-leaf and re-opens the same
// hazard for the next reader. If a future flag needs a type to express itself,
// the type belongs somewhere else — or the flag does.
// ═══════════════════════════════════════════════════════════════════════════

/// Whether the app requires a signed-in account to be playable.
///
/// ⭐ THE SINGLE SOURCE OF TRUTH FOR THE AUTH-BYPASS FLIP, AND THE ONE-LINE
/// EDIT. It is read in two places, for two different jobs, and they must never
/// disagree:
///
///   ROUTING  `AuthGate.build` (auth/auth_gate.dart) — false returns
///            `SelectionScreen` straight away, bypassing every auth screen
///            below it.
///   GATING   `resolveFeatureAccess` (auth/feature_gate.dart) — which tier a
///            user resolves to for a logged-in-only feature.
///
/// ⚠️ THE GATING READER IS NOT WIRED UP YET. The extraction landed first, as
/// its own no-behaviour-change commit, so that the wiring is reviewable on its
/// own. Today `resolveFeatureAccess` still ignores this flag entirely, which is
/// why a guest cannot reach wallpapers or the statistics view.
///
/// ⛔ SHIPS **FALSE** — GAMEPLAY IS REACHABLE WITHOUT AN ACCOUNT. This read
/// *"Ships TRUE: auth is mandatory"*, and App Store guideline 5.1.1(v) is what
/// reversed it: an app may not require registration for features that do not
/// depend on an account, and the puzzle loop depends on none. Wallpapers and the
/// statistics VIEW remain gated, in their own screens.
///
/// ⚠️ THE WHOLE SIGNED-IN SUBTREE IS UNREACHABLE WHILE THIS IS FALSE, AND THAT
/// IS THE COST TO KNOW: `AuthGate.build` returns before its
/// `ValueListenableBuilder` is ever constructed, so `_SignedInGate` — and with
/// it the email-verification and profile-completion screens — is never mounted
/// by the gate. Sign-in reached from a pushed `LoginScreen` therefore has no
/// gate swapping underneath it; that path supplies its own exit.
///
/// ⚠️ IT IS ALSO WHY `kGuestScope` EXISTS (auth/user_scope.dart). This read
/// *"with auth mandatory a uid always exists"* — now false in the ordinary
/// case: a guest resolves to the sentinel, which is exactly the total,
/// never-nullable scope construction that clause anticipated.
///
/// ⚠️ THE DOC REFERENCES ABOVE ARE BACKTICKED RATHER THAN BRACKETED, UNLIKE THE
/// VERSION THAT STOOD IN `auth_gate.dart`. `[SelectionScreen]` and
/// `[AuthGate.build]` only resolve where those types are imported, and this file
/// imports nothing by construction — so the brackets became plain code spans on
/// the move. The prose is otherwise carried over unchanged.
const requireAuth = false;
