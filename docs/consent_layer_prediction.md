# consent_layer_prediction.md - the UMP + ATT consent layer (H2 commit 2), LOCKED BLIND

**Pre-registered bars for the consent layer: UMP resolution in main(), ATT phase-2, and the
`applyTelemetryConsent(bool)` -> `applyConsent({consentGranted, attGranted})` signature growth.**

Locked blind at HEAD `30f3602` (commit 1, the two ad deps, already pushed). At this HEAD:
`applyTelemetryConsent(bool granted)` takes one bool (analytics_service.dart:217); lever (d) is a
comment-only slot with no call (220-224); `main()` guards `firebaseReady` at three separate
statements with no enclosing block (113, 158, 172); nothing resolves UMP or ATT; not one line of
commit 2 is written.

Read alongside `CLAUDE.md` (the discipline - **it wins on any conflict**), the H2 handoff, and
the port source: Splendid's `main()` consent block (its file 201-241), ATT post-frame callback
(279-291), and `applyConsent` (234-273, with `_adPersonalizationAllowed = adPersonalization` at
272).

WARNING: **THIS IS A SCORED PREDICTION, NOT A DESIGN.** Same genre as
`docs/auth_scope_seam_prediction.md` and `docs/lifecycle_observer_prediction.md`.

STOP: **THE BARS ARE SCORED AS WRITTEN AND ARE NEVER MOVED.** A bar that needs its own test
edited to pass is FALSIFIED, not repaired.

---

## 0 - What is being changed, and the shape settled before this doc

Three things land together this commit:

1. **UMP resolution in `main()`** - `ConsentInformation` + `ConsentForm.loadAndShowConsentFormIfRequired`,
   fail-closed default `false`, resolving a `consentGranted` bool.
2. **ATT phase-2** - `AppTrackingTransparency.requestTrackingAuthorization()` AFTER the first
   frame (ATT no-ops before the app is active), iOS-only, re-applying consent on grant.
3. **The gate signature growth** - `applyTelemetryConsent(bool)` becomes
   `applyConsent({required bool consentGranted, required bool attGranted})`, lever (d) inserted,
   converging onto Splendid's signature. **The stored field stays named `telemetryConsent`**
   (migration-free; UMP becomes its authority). Three doc comments reconcile.

**SETTLED before this doc (Q1, owner decision):** converge the gate NAME to `applyConsent`, keep
the stored field `telemetryConsent`. A second UMP-specific consent path was rejected - the gate's
own doc comment (202-205) forbids it: "a UMP-specific consent path beside this one is exactly the
split brain the single surface exists to prevent."

STOP: **THE KEY RISK IS NOT UMP CORRECTNESS - IT IS ORDERING AND PLACEMENT.** UMP returning the
right bool is mechanical and testable. What this doc bars is: lever (d) landing in the WRONG place
relative to the collection toggles (the gate's doc comment 197-200 says it inserts BEFORE them,
and appending inverts that silently); the ATT call leaking into the analytics file; and the
structural fork of threading UMP/ATT into main()'s three guarded statements without a brace.

---

## 1 - The bars

### D1 - lever (d) inserts BEFORE the collection toggles, in the stated order  (LOAD-BEARING)

In the grown `applyConsent`, `setConsent` executes BEFORE both collection toggles. The order is:
`fa.setConsent(...)` -> Crashlytics `setCrashlyticsCollectionEnabled` -> analytics
`setAnalyticsCollectionEnabled` -> global assign (`analytics = ...`) -> `_adPersonalizationAllowed`
assignment last.

At HEAD the slot at 220-224 sits between `final fa` (218) and lever (c) Crashlytics (226-228). The
`setConsent` call must land in that slot - between 218 and 226 - NOT after the toggles.

*Falsified if `setConsent` executes after either collection toggle; or if the
`_adPersonalizationAllowed` assignment lands anywhere but last.* The gate's own doc comment
(197-200) states this ordering; a build that inverts it contradicts a comment left specifically to
prevent the inversion.

STOP: **ANTI-GAMING - the ordering is asserted by test, not by reading the diff.** A test drives
`applyConsent` and asserts observable consequence: with consent denied, `setConsent` receives the
denied values AND the collection toggles receive false. Order verified by a spy/fake capturing call
sequence, not by eyeballing that the lines appear in order. Lines-in-order in the diff is NOT a pass.

### D2 - `analytics_service.dart` does NOT import the ATT plugin  (LOAD-BEARING, structural)

`attGranted` arrives at `applyConsent` as a PARAMETER. The only
`app_tracking_transparency` call in the codebase is in `main.dart`. `analytics_service.dart`
imports no ATT symbol.

*Falsified by any `import 'package:app_tracking_transparency/...'` in `analytics_service.dart`, or
any direct `AppTrackingTransparency.` reference there.*

WARNING: **THIS IS A CLAIM ABOUT WHERE CODE LIVES, SCORED EVEN IF BEHAVIOUR IS CORRECT** - the
same genre as clock_restore's "not via `_onResume`" bar. The analytics file applies a bool it is
handed; it does not learn that bool. Splendid's analytics_service.dart carries no ATT import and
this is the seam that keeps the gate testable without a plugin.

### D3 - the fail-closed defaults are declared OUTSIDE the resolution try  (structural)

`consentGranted` defaults `false` and `attGranted` defaults
`defaultTargetPlatform != TargetPlatform.iOS` (true/not-applicable off iOS), both declared BEFORE
and OUTSIDE the try that resolves UMP - so a throw inside resolution leaves the fail-closed value
standing, not an unassigned variable.

*Falsified if either default is assigned inside the try, or if a resolution throw leaves consent at
anything but its fail-closed seed.* Matches Splendid's decls (its file 196-197).

### D4 - ATT runs post-first-frame, and re-applies on grant  (structural)

The ATT request is registered via `addPostFrameCallback` (or equivalent post-runApp path), NOT
called inline in `main()` before `runApp`. On a grant that flips `attGranted` true, `applyConsent`
is called AGAIN to upgrade ad-personalization.

*Falsified if ATT is requested inline before `runApp` (it no-ops when the app is not yet active -
Splendid's comment states this); or if a grant does not re-apply consent.*

STOP: **NOT A BAR - ATT device behaviour.** That the OS actually shows the prompt, that
`NSUserTrackingUsageDescription` is in Info.plist, and real grant/deny on a device are NOT tested
here - they need a real device and the plist key (a separate follow-up). This bar is about the
CODE PATH: post-frame registration and the re-apply call, driven under flutter_test. A green D4
says nothing about a real ATT prompt.

### D5 - ads init sits OUTSIDE the firebaseReady guard  (structural)

The ad-service initialization is NOT inside any `firebaseReady`-guarded statement. Ads do not need
Firebase; gating them on it would make the fail-closed non-personalized path unreachable (Firebase
dies -> UMP never resolves -> consent stays false -> ads still serve, non-personalized).

*Falsified if ad init is placed behind `firebaseReady`.* This is Splendid's deliberate degradation
(its file 313-314). NOTE: whether the ad SERVICE itself lands this commit or commit 3 is a
sequencing call; if it lands commit 3, D5 is scored THEN and this bar is marked deferred, not held.

### D6 - the coexistence contract: UMP writes `telemetryConsent`, the gate does not fork  (LOAD-BEARING)

After this commit there is exactly ONE consent gate (`applyConsent`), reached by BOTH the launch
path and the settings switch. UMP resolution writes the resolved bool into the existing
`telemetryConsent` field (the stored key `killer_setting_telemetry_consent` is unchanged, no
migration). No second consent-application function exists.

*Falsified if a second gate function is added; or if the stored field/key is renamed or migrated;
or if the settings switch and the launch path apply consent through different functions.*

WARNING: this is the Q1 decision expressed as a bar. The field keeps its name; the gate converges
to `applyConsent`; the three doc comments (defaultTelemetryConsent's, the PRIVACY row's, and the
gate's 185-216) are reconciled to say UMP is now the authority. A rename of the STORED FIELD
falsifies - a rename of the FUNCTION from applyTelemetryConsent to applyConsent is REQUIRED, not a
violation.

### D7 - the existing gate call sites still compile and pass, arity-grown  (structural)

`applyTelemetryConsent`'s two call sites today - `initTelemetry` (main.dart) and the settings
switch's `_onTelemetryConsentChanged` - both migrate to the two-arg `applyConsent`. The 412/1
baseline holds (plus new consent tests). No existing analytics/telemetry test has an ASSERTION
edited to accommodate the seam; call-site arity changes are mechanical and permitted, assertion
changes are not.

*Falsified if any existing test assertion is loosened or rewritten to pass, as opposed to a
mechanical arity update at a call site.* Same anti-gaming spine as auth_scope P1.

---

## 2 - What is deliberately NOT barred

- **UMP returning the correct bool per region.** Mechanical; a fake ConsentInformation confirms it.
- **The privacy-page edit.** Separate commit, Splendid repo, Amit-signed, same push window as the
  SDK-introducing commit. Not this doc's subject.
- **Real ATT / real consent form on a device.** D4's note - needs a device.
- **The "Manage consent" settings row.** That is commit 6 (hidden unless UMP status is `required`).
- **Rewarded-hint lifecycle.** Commits 4-5; the `_rewardedAdShowing` machinery is not here.

---

## 3 - The structural fork this doc binds  (stated before the build)

`main()` has NO enclosing `if (firebaseReady) { }` block - three separate guarded statements (113,
158, 172). Splendid threads UMP and the ATT post-frame callback inside its single block. Killer has
no brace. So commit 2 must either (a) add UMP resolution as a fourth `firebaseReady`-guarded
statement, or (b) wrap the existing statements. **PREDICTED: (a)** - a fourth guarded statement for
UMP resolution, consistent with the existing three-statement shape, with ATT as a post-frame
callback registered separately (D4). *If the build wraps all statements in a new brace instead,
that is a DEVIATION from the existing shape - scored as written, decided on its merits, not
silently folded in.*

---

## 4 - How this is scored

A paired `docs/consent_layer_result.md` scores each bar AS WRITTEN, marking each HELD or FALSIFIED.
A falsified bar is reported as falsified and analysed; it is never rewritten to match what happened,
and no bar is added after the numbers are seen. **A green suite is not a pass on its own** - D1's
anti-gaming clause and D7 exist because this change can go green while proving nothing about
ordering.
