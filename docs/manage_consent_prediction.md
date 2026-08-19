# manage_consent_prediction.md - the UMP "Manage consent" settings row (H2 commit 6), LOCKED BLIND

**Pre-registered bars for the last build item of the AdMob rung: a conditionally-visible
"Manage consent" row that re-opens the UMP privacy-options form, wired through the SINGLE
applyConsent gate, touching ONLY the ad-consent axis.**

Locked blind at HEAD `2302de1d` (commit 5 result doc pushed; rewarded-hint feature complete).
At this HEAD Killer has NO privacy-options row, NO `getPrivacyOptionsRequirementStatus` call
anywhere, and NO `showPrivacyOptionsForm` call (only a prose comment reserving the slot at
`settings_screen.dart:638`). The three live UMP calls all sit in `main()` at launch
(`:217` requestConsentInfoUpdate, `:227` loadAndShowConsentFormIfRequired, `:232`
getConsentStatus). Not one line of commit 6 is written.

Read alongside `CLAUDE.md` (discipline - **it wins on any conflict**), the port source
(Splendid's `settings_screen.dart` :40-90 and :395-410), and this rung's
`docs/consent_layer_result.md` (the D6 falsification, whose orthogonality lesson this commit
must not re-break).

WARNING: **THIS IS A SCORED PREDICTION, NOT A DESIGN.** STOP: **BARS ARE SCORED AS WRITTEN,
NEVER MOVED.** A bar that needs its own test edited to pass is FALSIFIED, not repaired.

---

## 0 - Scope, and why this light commit still earns a blind doc

The row is a mechanical `_ActionTile` port. The FEATURE is the visibility gate and the
re-apply callback, and both are the kind of thing that goes GREEN while WRONG:

- a row shown when UMP status is not `required` offers a non-EEA player a withdrawal path
  that does nothing coherent; a row hidden when status IS `required` denies a regulated-region
  player the withdrawal path the regulation requires. The gate is the commit.
- a re-apply callback that re-derives and writes the TELEMETRY axis silently overwrites the
  player's *Share usage data* answer on every form dismissal - the exact D6 coupling the
  consent layer was built to prevent, and a live published commitment
  (`sudoku-b934f.web.app`, the Killer fence) that the code must not falsify.

STOP: **THREE THINGS THIS COMMIT ADDS, none a literal port:**

1. **The visibility gate wraps the ROW ONLY, not the header.** Splendid's PRIVACY section IS
   the conditional - header and row appear together or not at all (its :405-410). Killer's
   PRIVACY section already renders unconditionally at `:705` and holds the *Share usage data*
   switch at `:706`. So the collection-if wraps the new row plus its `_Divider`, INSIDE the
   existing section, never the header.
2. **The callback preserves the telemetry axis.** Splendid's `applyConsent(consentGranted:,
   attGranted:)` (its :85) has no telemetry axis to preserve; a literal port omits
   `telemetryConsent:` and will not compile against Killer's three-param gate. The wrong fix -
   passing a freshly-derived UMP value as telemetry - is the D6 defect. The row must pass
   `telemetryConsent: lastTelemetryConsent` UNTOUCHED, changing only `adConsentGranted` and
   (on iOS) re-reading `attGranted`. This is the third instance of the retained-getter
   re-apply shape the ATT callback (`main.dart:292`) and the telemetry switch
   (`settings_screen.dart:439`) already use.
3. **A test seam for the status read.** `getPrivacyOptionsRequirementStatus()` is a static
   plugin call with no injection point and, unlike `AuthService()` at `:171`, no `??`
   short-circuit to keep the screen mountable. Every existing `SettingsScreen` pump routes
   through the new `initState` read; unwrapped it throws under `flutter_test` and takes the
   whole settings suite down. The seam follows the established `restoreAppearance({load})` /
   `initTelemetry({load})` / `applyConsent({analyticsOverride})` idiom - the gate's own doc
   comment (`analytics_service.dart:274-278`) names that idiom and its reason.

---

## 1 - The bars

### M1 - the row is visible IFF UMP status is `required`, driven on all three status inputs  (LOAD-BEARING)

`SettingsScreen` gains an optional-nullable injection parameter for the privacy-options
status (following the `{load}` idiom), defaulting to
`ConsentInformation.instance.getPrivacyOptionsRequirementStatus()`. A nullable
`_privacyOptionsStatus` field resolves in `initState`. The row renders behind
`if (_privacyOptionsStatus == PrivacyOptionsRequirementStatus.required)`.

Asserted by driving the seam with THREE distinct inputs: `required` -> row present;
`notRequired` -> row absent; `null` (unresolved / status read threw) -> row absent. A test
that checks only the `required` case would pass a row with no gate at all.

*Falsified if the row renders on any status but `required`; if the null/unresolved case shows
the row; or if the visibility is asserted on only one input.*

STOP: **the null case is load-bearing and doubles as the production-safety claim.** A throwing
or never-resolving status read must leave `_privacyOptionsStatus` null and the screen mounted,
not crash it. The seam makes this testable; the wrap makes it true on a real device.

### M2 - the re-apply changes ONLY the ad axis; the telemetry field is passed through untouched  (LOAD-BEARING - this is the D6 spine)

The `_manageConsent` callback, on form dismissal, calls the single `applyConsent` with
`telemetryConsent: lastTelemetryConsent` (the retained getter, unchanged),
`adConsentGranted:` re-derived from a fresh `getConsentStatus()`, and `attGranted:` re-read
from ATT status on iOS (matching Splendid :77-84) or the non-iOS default off it.

Asserted by a spy/fake capturing the ACTUAL arguments to `applyConsent`: with a retained
telemetry value of a KNOWN bool distinct from the resolved ad value, the captured
`telemetryConsent` equals the retained value and NOT the freshly-derived UMP bool. Reading the
diff is not a pass - the two values must be fixtured DIFFERENT so a crossed-axis write cannot
pass coincidentally.

*Falsified if the callback writes a derived value into the telemetry axis; if it reads the
stored telemetry setting instead of the retained getter; or if the assertion cannot tell a
preserved telemetry value from an overwritten one because the fixture made them equal.*

STOP: **this is the whole lesson of the D6 falsification, pointed at commit 6.** UMP asks about
advertising; completing or dismissing its form is not a request about analytics. The published
page says *Share usage data* is the sole telemetry control. A Manage-consent dismissal that
moves the telemetry field makes that sentence false.

### M3 - the row routes through the SINGLE applyConsent gate, no second consent path  (LOAD-BEARING)

After this commit there is still exactly ONE consent-application function (`applyConsent`),
reached now by four call sites (launch, ATT upgrade, telemetry switch, and this row). No
`_manageConsent`-local consent-application logic exists beyond the one `applyConsent` call in
the dismissal callback.

*Falsified if a second consent-application function is added; if the row applies levers
directly rather than through `applyConsent`; or if it re-resolves UMP by any path other than
the single `getConsentStatus()` read feeding that one gate call.*

### M4 - no setState in the callback, no mounted guard, no visibility refresh  (structural)

The dismissal callback touches only the `analytics` global and the SDKs via `applyConsent` -
no `context`, no `setState`, so no `mounted` guard (matching Splendid :68-70). The row's
visibility is NOT refreshed after a revoke: `_privacyOptionsStatus` is resolved once in
`initState` and not re-read in the callback.

*Falsified if the callback calls setState or reads context without a mounted guard; or if it
re-reads `getPrivacyOptionsRequirementStatus()` to hide the row live (which would REQUIRE a
setState and guard - a deviation to be decided on merits, not folded in silently).*

STOP: **Splendid's "no mounted guard needed" comment stops being true the moment the callback
gains a setState.** The cheapest correct shape matches Splendid: resolve visibility once, do
not refresh, no setState, no guard. If the build DOES refresh, M4 is scored FALSIFIED as
written and the deviation analysed - not re-read as fine.

### M5 - placement: the row lands inside the existing PRIVACY section, below the telemetry switch  (structural)

The collection-if row (plus a `_Divider`) is inserted into the existing PRIVACY section
(header at `settings_screen.dart:705`), BELOW the *Share usage data* `_SwitchTile` at `:706`,
using the existing `_ActionTile` (decl `:1119`) and `_Divider` (`:1433`) idiom. No new
`_SectionHeader` is added; the PRIVACY header already earns its place from the switch.

*Falsified if a second PRIVACY header is added; if the row lands outside the PRIVACY section;
or if the visibility conditional wraps the header rather than the row alone.*

NOTE: **the EXACT insert point relative to the switch's trailing widgets is resolved at build**
- this doc was locked with Killer's settings-section MAP (the `_SectionHeader`/`_SwitchTile`/
`SizedBox` sequence) but not the literal bytes of the `:705-720` PRIVACY body. M5 pins section,
order-relative-to-switch, and idiom; whether a trailing `SizedBox` sits above or below the new
row is not barred, because the bytes to pin it were not read at lock time. Stated so a green M5
is not read as pinning more than it saw.

---

## 2 - What is deliberately NOT barred

- **That the real UMP form opens on a device.** `showPrivacyOptionsForm` firing a real native
  sheet needs a device and a `required` region; no test opens it. The callback WIRING is
  barred (M2/M3), the native presentation is not.
- **That `getPrivacyOptionsRequirementStatus` returns the right status per region.** Mechanical
  SDK behaviour; the seam feeds a fixture, the real per-region resolution is device-only.
- **That a real revoke silences the SDKs live.** M2 proves the gate is CALLED with the right
  axes; that Firebase/AdMob act on them is the SDK contract, unchanged since the consent layer
  and not re-tested here.
- **The ATT re-read's device behaviour.** On iOS the callback re-reads ATT status; that the OS
  returns a real value is device-only, as every ATT bar in this rung has carved out.

---

## 3 - The forks this doc binds  (stated before the build)

1. **Seam vs wrap-only** for the status read. **PREDICTED: seam** (optional-nullable, `??`
   default), so M1's gate is testable on all three inputs rather than inspection-only. The wrap
   (null on throw -> row hidden, screen mounts) is retained UNDERNEATH the seam regardless, as
   production safety. If the build ships wrap-only, M1 drops to inspection-only and is scored
   THAT way - decided on merits, not re-read.
2. **Refresh vs resolve-once** for visibility after a revoke. **PREDICTED: resolve-once** (M4),
   matching Splendid - no setState, no guard. A refreshing build is a scored deviation.

---

## 4 - Scoring

A paired `docs/manage_consent_result.md` scores each bar AS WRITTEN. A green suite proves the
seam-driven gate and the captured-argument orthogonality; it proves nothing about the real UMP
form, real per-region status, or a real device revoke (section 2). No bar is moved to match the
build; a falsified bar is reported falsified and analysed.
