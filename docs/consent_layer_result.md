# consent_layer_result.md - scoring the consent layer (H2 commit 2)

**Scores `docs/consent_layer_prediction.md`, locked blind at `c26c479`, against the
implementation at `55e8755`.**

STOP: **THE BARS ARE SCORED AS WRITTEN. NONE WAS MOVED, REWORDED OR RETIRED.** Two are
FALSIFIED and are recorded as falsified. In both, the letter of the bar fell and its
anti-gaming spine held - the distinction is the finding, and it is kept explicit rather
than averaged into a verdict.

Gates at scoring time: `flutter analyze` 0, `flutter test` **420 passing, 1 skipped** (the
412 baseline plus 8 new tests in `test/consent/consent_layer_test.dart`).

---

## 0 - Scoreboard

| bar | verdict |
|---|---|
| **D1** setConsent before the collection toggles | HELD |
| **D2** no ATT import in the analytics file | HELD |
| **D3** fail-closed defaults outside the resolution try | HELD (inspection-only) |
| **D4** ATT post-frame and re-applies on grant | HELD (inspection-only) |
| **D5** ad init outside the firebaseReady guard | DEFERRED to commit 3 |
| **D6** UMP writes the telemetryConsent field | **FALSIFIED (letter) / HELD (spine)** |
| **D7** the gate is two-arg, arity-only migration | **FALSIFIED (letter) / HELD (spine)** |

---

## 1 - THE REAL CONTENT: D6 predicted a defect, and predicting it is the value

STOP: **D6's falsification is not a miss. It is the prediction working exactly as the genre
intends** - the bar forced the question BEFORE the build, and building the bar as written
would have shipped a user-visible defect that contradicts a live published commitment.

**As locked:** D6 said UMP resolution "writes the resolved bool into the existing
`telemetryConsent` field." Built literally, that conflates two distinct consents - an
app-owned telemetry opt-in and an advertising consent - because Killer has TWO consent
surfaces where Splendid (the port source) has only UMP. The defect runs in both directions,
shown rather than argued:

- **`ConsentStatus.notRequired` is not `obtained`.** The rule `consentGranted = status ==
  obtained` resolves false for every non-EEA user, whose normal status is `notRequired`. A
  non-EEA player who turns "Share usage data" ON has the field overwritten to false on the
  next launch - the switch silently flips itself off every launch.
- **The EEA direction inverts it.** A player who declined telemetry (switch OFF) but
  completes the UMP ad form (`obtained`) has the field overwritten to true - silently opted
  back into analytics and crash reporting they explicitly declined.

STOP: **THE SECOND DIRECTION CONTRADICTS A LIVE PUBLISHED PAGE.** `privacy.html`, deployed,
states that "Share usage data" is the sole telemetry control and turning it off stops
collection. A UMP ad form turning collection back on makes that sentence false. The code
must not falsify a deployed compliance page - the disclosure-with-SDK rule, pointed the
other way.

**Why Splendid's one-bool shape does not transfer:** Splendid has no app-owned telemetry
switch - `settings_repository.dart` carries no telemetry toggle. UMP is its only consent
source, so one bool is coherent there. Killer has two surfaces, and the asymmetry first
bites here.

**The design shipped:** two orthogonal consents that never cross-write. The settings switch
remains the SOLE writer of `telemetryConsent`, driving `analyticsStorage` consent, both
collection toggles and the analytics-global swap. UMP resolves a separate `adConsentGranted`
driving only `adStorage`, `adUserData`, `adPersonalizationSignals` and
`_adPersonalizationAllowed`. No field is overwritten; no migration; no silent flip.

**D6-as-written: FALSIFIED.** D6's spine - one gate function, no fork into parallel consent
paths, the stored field and key unchanged, both launch and settings paths routing through
the single `applyConsent` - HELD.

---

## 2 - D7: FALSIFIED (letter) / HELD (spine)

**As locked:** D7 said the migration was to a "two-arg" `applyConsent`, mechanical arity
only, no assertion loosened.

**What happened:** the two-orthogonal-consents design (section 1) makes `applyConsent` take
THREE required bools - `telemetryConsent`, `adConsentGranted`, `attGranted`. The "two-arg"
wording is FALSIFIED. Its spine held completely: 420/1, no existing assertion changed, three
mechanical arity updates in `main_telemetry_test.dart` (adding the two new named args) plus
one header comment naming the renamed function. Every `expect(...)` is byte-identical.

STOP: **the spine is the part that mattered, and it is why the letter falling costs nothing.**
D7 existed to forbid vacuous passes - assertions loosened to accommodate the seam. None was.
The arity count was descriptive scaffolding around that guarantee, and it moved with the D6
design it depended on.

---

## 3 - The bars that held

### D1 - HELD
`setConsent` executes before both collection toggles; `_adPersonalizationAllowed` is the
final statement, with the three retained-input writes placed above it so its "lands last"
clause is literally true. Order asserted by a spy capturing the call sequence, not by reading
the diff - the anti-gaming form D1 required.

### D2 - HELD
`analytics_service.dart` imports only `firebase_analytics`, `firebase_crashlytics`,
`foundation` and `killer_engine`. `attGranted` is a parameter; no
`app_tracking_transparency` symbol appears. The where-code-lives bar holds.

### D3 - HELD (inspection-only)
`var adConsentGranted = false; var attGranted = defaultTargetPlatform != TargetPlatform.iOS;`
declared before and outside the resolution try. No test reaches `main()`; scored by
inspection, as the prediction allowed.

### D4 - HELD (inspection-only)
ATT requested via `addPostFrameCallback`, iOS-gated, re-calling `applyConsent` on authorized.
Post-frame not inline, matching the bar. Real ATT prompt behaviour is NOT established -
device-only, as D4's own carve-out stated.

### D5 - DEFERRED
No ad init this commit, per scope. Scored at commit 3.

### The section 3 fork - HELD as predicted (path a)
UMP resolution landed as a FOURTH `firebaseReady`-guarded statement, matching `main()`'s
existing three-statement shape, not wrapping them in a new brace. The predicted path.

---

## 4 - Mechanisms chosen during the build, beyond the prediction

Recorded because they are new API the prediction did not specify - named here so they are
not discovered later, not scored as bars:

1. **Module-retained last-applied consents.** `applyConsent` retains its three inputs behind
   `lastTelemetryConsent` / `lastAdConsentGranted` / `lastAttGranted`. The settings switch
   and the ATT callback each change ONE input and pass the retained others back, so neither
   re-resolves UMP (which was ruled out). All three seed false, so a re-apply before any
   launch resolution cannot invent a grant - fail-closed. One mechanism serves both re-apply
   sites, consistent with D6's single-surface spine.
2. **Test-only analytics/crashlytics injection seam.** `applyConsent` gained optional
   overrides following the established `restoreAppearance({load})` / `initTelemetry({load})`
   idiom. Without it D1 is untestable: `FirebaseAnalytics.instance` throws under
   `flutter_test`. Documented test-only; the required three-bool production signature is
   unchanged by it.

---

## 5 - Honest scope: what a green suite here does NOT establish

- **Not that the real SDKs honour these calls.** The spies prove lever order and
  orthogonality; they prove nothing about Firebase or AdMob acting on the values.
- **Not that UMP returns any status.** No test resolves real UMP - `notRequired` vs
  `obtained` is reasoned from the SDK enum, not observed.
- **Not that an ATT prompt appears.** D4 is code-path only. `NSUserTrackingUsageDescription`
  is absent from Info.plist; ATT no-ops without it and Apple rejects the build - a
  release-time follow-up no test can catch.
- **Not that the two-consent split is the last word on coexistence.** It honours the
  published page today. Whether the "Manage consent" row (commit 6) surfaces ad-consent
  revocation correctly is that commit's subject, not established here.
