# manage_consent_result.md - scoring the UMP "Manage consent" row (H2 commit 6)

**Scores `docs/manage_consent_prediction.md`, locked blind at `628d2e9`, against the
implementation at `488d95a`.**

STOP: **THE BARS ARE SCORED AS WRITTEN. NONE WAS MOVED, REWORDED OR RETIRED.** All five held,
but M2 held as the SPLIT it was always going to be: its spine held by a driven test, its letter
(callback-level argument capture) fell to inspection because the callback's UMP reads are
un-seamable statics. That split is the finding, and it is kept explicit rather than averaged
into a green.

Gates at scoring time: `flutter analyze` 0, `flutter test` **476 passing, 1 skipped** (the 470
baseline plus 6: five in `settings_screen_test.dart`, one mirror in `consent_layer_test.dart`).

---

## 0 - Scoreboard

| bar | verdict |
|---|---|
| **M1** row visible IFF status is `required`, driven on all three inputs | HELD (all three driven) |
| **M2** re-apply changes ONLY the ad axis, telemetry passed through untouched | HELD (spine tested) / INSPECTION (letter) |
| **M3** routes through the single applyConsent gate, no second path | HELD (inspection) |
| **M4** no setState, no mounted guard, no visibility refresh | HELD (structural tested, tap inspection) |
| **M5** row in the existing PRIVACY section, below the switch | HELD |

---

## 1 - THE REAL CONTENT: M2 is a split, and the prediction predicting a capture it could not reach IS the value

STOP: **M2 asked for "a spy capturing the ACTUAL arguments to applyConsent" FROM THE CALLBACK.
That capture is not reachable, and the prediction not seeing why is the honest miss the split
records.** `_manageConsent`'s callback reaches `applyConsent` only after two static plugin calls
with no injection seam - `ConsentForm.showPrivacyOptionsForm` and
`ConsentInformation.instance.getConsentStatus()`. A test cannot get past them to invoke the
callback and capture what it passed. So M2 splits:

- **Spine - HELD, driven.** A mirror of the consent-layer lever test
  (`consent_layer_test.dart`, below the existing telemetry-switch direction) drives `apply()`
  with `telemetryConsent: false, adConsentGranted: true` - values fixtured DIFFERENT so a
  crossed axis cannot pass coincidentally - and asserts `analyticsStorage` stays false while
  `adStorage` goes true. This proves the GATE preserves the telemetry axis when only ad changes.
  It is the missing mirror: the suite already proved flip-telemetry-preserve-ad and did not
  prove flip-ad-preserve-telemetry until now.
- **Letter - INSPECTION-ONLY.** That `_manageConsent` PASSES `lastTelemetryConsent` rather than
  a derived value is verified by reading the callback: `telemetryConsent: lastTelemetryConsent`
  is a bare getter read and nothing in the callback derives a telemetry value - only
  `adConsentGranted` is re-derived from `getConsentStatus()`. The bare-read property is
  reviewable at source; it is not driven by a test, because the seam to invoke the callback
  does not exist.

STOP: **the split is the D6/D7 shape, not a new failure mode.** A locked bar whose letter falls
to inspection while its spine holds by test is exactly how D6 and D7 scored in the consent
layer. The value is that M2 forced the question before the build and named the un-seamable
boundary rather than discovering it at scoring. The alternative - adding a second seam to inject
`getConsentStatus`/ATT into the screen - was rejected on merits: it would buy a test that still
stubs the real `showPrivacyOptionsForm`, so it would be end-to-almost-end surface bought for the
appearance of coverage. Recorded as rejected.

---

## 2 - The bars that held

### M1 - HELD, all three inputs driven
`settings_screen_test.dart` drives the load-function seam on `required` (row present),
`notRequired` (absent) and `null` (absent). The two absence tests each assert
`find.text('Share usage data')` FIRST, so they cannot pass on a screen whose PRIVACY section
never built - the over-short-surface false pass the auth-scope work named.

STOP: **the function-seam is what made the null case drivable, and it was a build-time catch.**
The prediction named "the `{load}` idiom"; the build recognised that a nullable-STATUS parameter
would overload null as "resolve for real" the way `accountEmail` does (its own doc caveat, NULL
IS NOT A TESTABLE VALUE HERE, says so), collapsing M1's third case into the production path. A
load FUNCTION keeps a null RETURN drivable - a fake returns null to stand for a status read that
threw. M1's third input is a real test because of that shape, not the production path wearing a
test's clothes.

### M2 - HELD (spine) / INSPECTION (letter)
See section 1.

### M3 - HELD (inspection)
One `applyConsent` function, now four call sites (launch, ATT upgrade, telemetry switch, this
row). `_manageConsent` contains exactly one `applyConsent` call and no lever logic of its own;
it re-resolves UMP only through the single `getConsentStatus()` feeding that call. Verified by
reading the callback - there is no second consent-application path to grep for, and its absence
is the claim.

### M4 - HELD (structural tested, tap inspection-only)
The callback is `void`, touches no `context` and no `setState`, so carries no `mounted` guard;
visibility resolves once in `initState` and is not re-read. The no-refresh/no-setState shape is
structural and confirmed at source. The M3/M4 wiring test asserts the row's `InkWell.onTap` is
non-null - the wiring exists. That TAPPING it opens a real form is INSPECTION-ONLY:
`showPrivacyOptionsForm` is a static with no seam, so a tap under `flutter_test` exercises the
plugin's absence, not our path. The build flagged this rather than faking a tap assertion - the
correct response to an un-seamable static.

### M5 - HELD
The row sits in the existing PRIVACY section, below the *Share usage data* switch, behind the
collection-if; no second `_SectionHeader` is added (the placement test asserts
`find.text('PRIVACY')` is one widget). The conditional wraps the row, never the header - the
divergence from Splendid, whose PRIVACY section IS the conditional, recorded in a source comment.

---

## 3 - A defect the suite could not catch, fixed by reading against precedent

STOP: **the divider was initially placed OUTSIDE the collection-if, and no test failed.** As
first built (from the prediction author's own specified bytes), `_Divider()` sat outside the
`...[ ]` spread and rendered unconditionally. Because PRIVACY is the last section, a hidden row
- the non-EEA common case - left a hairline divider under the switch with nothing beneath it.

No assertion in the suite distinguishes the two placements: a stray divider is invisible to
every `find.text` and every geometry check. The defect was found by reading the new code against
the ACCOUNT section's precedent (the _InfoTile/_Divider pair inside its own _accountEmail
conditional) and against M5's own text ("the row plus a `_Divider`", both inside), NOT by a bar.
The fix - divider inside the spread - is one line, and the suite held at 476 across it because
the suite never saw the difference.

Recorded because it is the honest reading of the green: a passing suite here proves the row's
presence logic and the axis orthogonality, and is SILENT on what renders when the row is hidden.
The review loop caught this, not the tests.

---

## 4 - Honest scope: what a green suite here does NOT establish

- **Not that the real UMP form opens.** `showPrivacyOptionsForm` firing a native sheet needs a
  device and a `required` region; no test opens it (M4's tap leg, M2's letter).
- **Not that `getPrivacyOptionsRequirementStatus` returns the right status per region.** The
  seam feeds a fixture; real per-region resolution is device-only.
- **Not that a real revoke silences the SDKs live.** M2's spine proves the gate is CALLED with
  the telemetry axis preserved; that Firebase/AdMob act on the values is the SDK contract,
  unchanged since the consent layer.
- **Not the ATT re-read on a device.** The iOS branch re-reads ATT status; the OS returning a
  real value is device-only, as every ATT leg in this rung has carved out.

---

## 5 - The rung's build is complete

Commit 6 is the last build item of the AdMob sub-feature. Five bars scored, M2 split and named.
What remains is not a build: the end-of-rung `docs(claude)` reconciliation, whose owed list now
gains the reserved-slot comment in the ACCOUNT header block (nothing here for it to open yet)
this commit falsified - the row lands here, and `showPrivacyOptionsForm` now has a caller. The
mid-ad backgrounding device run remains owed and unblocked, not a commit.
