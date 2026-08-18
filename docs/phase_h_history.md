# phase_h_history.md — the Phase-H rung narrative

⚠️ **CREATED EMPTY, AHEAD OF ITS CONTENT, AND THAT IS DELIBERATE RATHER THAN THE USUAL
PRE-COMMITMENT.** `app_history.md` and `pool_history.md` were both carved OUT of `CLAUDE.md` once
that file had already grown too large. This one is created FIRST, so Phase-H's narrative never
enters `CLAUDE.md` at all and never has to be extracted later. **The reason is headroom:**
`CLAUDE.md` is auto-loaded every session and is close to its ceiling, so a phase's story cannot
live there even briefly.

⛔ **§1 IS A HOME FOR WORK THAT ALREADY EXISTS, NOT A FORECAST.** Sub-feature 1 has shipped as five
reviewed commits; §1 is where their derivation lands at H6. ⚠️ **There are deliberately NO headings
for sub-features 2 to 4** — that work has not run, and an empty forward heading is a claim about a
plan rather than a record of a fact. **New sections are created when their work runs**, the way
`pool_history.md` §§2-4 and `app_history.md` §§2-9 each arrived with their rung.

---

⛔ **`CLAUDE.md` WINS ON ANY CONFLICT.** This file is the DERIVATION layer — what each rung decided,
ran and scored. **The LIVE Phase-H constraints STAYED in `CLAUDE.md`'s Phase-H section and are
deliberately NOT duplicated here**, because a constraint with two homes is a constraint free to
drift. This file holds **narrative, per-rung decisions, and run records only.**

**If you need a constraint, read `CLAUDE.md`. This file tells you how it got there.**

⚠️ **NOT AUTO-LOADED.** Claude Code auto-loads `CLAUDE.md` and never this file. Upload it only when
a specific rung's derivation is needed — see `docs/UPLOAD_GUIDE.md`.

⚠️ **THE WRITING DISCIPLINE, WHICH IS THE SAME ONE THE OTHER TWO HISTORY DOCS FOLLOW:
QUOTE-OLD-STATE, MARK-SUPERSEDED, NEVER-ERASE.** A claim that went false is rewritten with the
marker and the current fact, and the superseded wording is quoted rather than deleted — a record of
what was believed is what makes the correction checkable. Forensics belong in the commit message;
the doc body carries the marker and the fact.

---

## 1. Analytics + Crashlytics (sub-feature 1, H1–H6)

*Written at H6, the paired reconcile. ⛔ **NARRATIVE ONLY** — every live rule this sub-feature left
behind is in `CLAUDE.md`'s Phase-H section and is deliberately not restated here.*

### 1.1 The commits

| step | SHA | what landed | suite |
|---|---|---|---|
| H1 | `1cfda10` | the two packages, the Crashlytics Gradle plugin, `Podfile.lock` | 397 / 1 |
| H2 | `677f311` | `analytics_service.dart` + `crash_reporting.dart` + the link witness | 398 / 1 |
| H3 | `4f9e738` | the `telemetryConsent` field and the PRIVACY row | 405 / 1 |
| H4 | `85dd202` | `initTelemetry` wired into `main()` | 408 / 1 |
| H5 | `e0ed555` | the four gameplay event sites | 412 / 1 |

A sixth commit, `9a77fd5`, created this file ahead of H6 so the narrative never entered `CLAUDE.md`
even briefly.

### 1.2 H1 — the pin inversion, and why Splendid's constraint was not copied

Splendid pins `firebase_analytics: '>=12.4.3 <12.4.4'` and `firebase_crashlytics: '>=5.2.4 <5.2.5'`,
with a comment diagnosing the breakage on 2026-07-14: the newer plugins take `FirebasePlugin` from
`firebase_core_platform_interface`, and Splendid's tree (`firebase_core` 4.12.0 → interface 7.1.0)
defines only the older name `FirebasePluginPlatform`.

⭐ **THAT PIN INVERTS AT KILLER'S TREE, WHICH IS THE FINDING THE WHOLE RUNG TURNED ON.** Killer is on
`firebase_core` 4.13.0, which pulls interface **8.1.0** — where the class IS `FirebasePlugin` and
`FirebasePluginPlatform` is gone. So **Splendid's PINNED versions are the ones that would fail
here**, and copying the pin would have reproduced the breakage it was written to avoid.

⚠️ **ONE CORRECTION TO SPLENDID'S OWN COMMENT, RECORDED RATHER THAN LEFT TO BE RE-DERIVED.** It says
the plugins *"import `FirebasePlugin` from firebase_core"* and blames a `firebase_core` rename. The
actual import in all four versions is from **`firebase_core_platform_interface`**; `firebase_core`
4.12.0 and 4.13.0 both contain zero occurrences of either symbol. The rename happened in the
platform interface, and `firebase_core` is only what pulls a given version of it in.

The resolved versions (`^12.4.6` / `^5.2.7`) declare `firebase_core_platform_interface: ^8.1.0`,
which is why they fit. ⚠️ **A dry run was what established there was no downgrade**: `flutter pub add
--dry-run` reported five additions and left `firebase_core` at 4.13.0.

⛔ **H1 DID NOT PROVE THE VERSION CHOICE, AND ITS OWN MESSAGE SAYS SO.** Nothing imported the
packages yet, so the CFE never linked them and the `FirebasePlugin` failure class could not surface.
H1 proved resolution plus both native builds — the APK build being the only gate that exercises the
Crashlytics Gradle plugin at all, since `flutter test` and the iOS build are blind to it.

### 1.3 H2 — the link gate, and the finding that moved it

⭐ **THE WITNESS TEST'S PRIMARY JOB IS ITS IMPORTS, NOT ITS ASSERTIONS.** `flutter test` compiles only
what its entrypoints reach, so two `lib/` files that nothing imports are analyzed and never handed to
the CFE. **H2 as originally scoped — two files with no caller — would have shipped UNLINKED**, and
the true link gate would have slid silently to H4, where `main.dart` first imports the seam.

⚠️ **That is the compilation model plus a structural remedy, not an experiment.** No run was
constructed to prove the negative; the witness makes the question moot instead.

The gate came back clean: no *"Type 'FirebasePlugin' not found"*, both classes resolved their
supertype against interface 8.1.0, and the caret choice became **link-verified rather than merely
resolved** — which is exactly what H1's message had named H2 to do.

⚠️ `initCrashReporting` is referenced in that test as a **tear-off and never called**: calling it
would install `FlutterError.onError` and `PlatformDispatcher.onError` over the ones `flutter_test`
uses to report failures.

### 1.4 H3 — the red first run, and what a render-only assertion cannot see

⛔ **THE FIRST RUN WAS RED, AND THE DEFECT WAS REAL RATHER THAN COSMETIC.** Both tap tests failed on
a value that had never changed. The consent `Switch` was **CONSTRUCTED** — the `ListView`'s 250px
`cacheExtent` reaches past the viewport, `find.text` matched it, and **every render assertion
passed** — but its centre sat at **y ≈ 1905.7, outside the 1900 surface**, so `tester.tap` hit
nothing. ⭐ **Found is not tappable, and a render-only assertion cannot tell the difference.**

⭐ **The tap tests caught what the render test could not**, which is the non-vacuity discipline paying
out directly rather than in principle.

**The surface was re-measured, not nudged**, and against the **binding** mount: a throwaway probe put
the same switch at **2041.7 → 2089.7** on the in-game mount (content ending ~2098) against ~1938 on
the default one, so 2300 was set from the larger. ⚠️ **An estimate has now been wrong on this surface
twice — by ~420px at D1 and by ~124px here.** The probe was deleted before the gate and nothing of it
entered the repo.

**SEVEN COUNTED CLAIMS WERE AMENDED because the eighth field falsified them**, which is the
counted-phrase rule rather than a sweep: **five** `"seven"` claims in `game_settings_store.dart`
(SEVEN FIELDS, the SEVEN read-path split, *"all seven"*, *"Writes all seven"*, *"ALL SEVEN
settings"*), the test helper's *"Three switches render"*, and S1's *"all seven render"*. ⚠️ Two
near-misses were checked by hand and correctly left alone: *"five PHOTO wallpapers"* is unrelated,
and *"five settings at CONSTRUCTION"* sits inside a quoted historical block.

⚠️ **One design point surfaced in recon rather than in review:** the settings row cannot call
`applyTelemetryConsent` unguarded, because `main()` treats a failed Firebase init as non-fatal and
the settings screen stays reachable in that state — so an unguarded tap would throw out of a switch
callback. That the widget tests can tap the row at all is a *consequence* of the guard, never its
justification.

### 1.5 H4 — the scheduling defect, and the third kind of bound

⛔ **THE FIRST RUN WAS RED AGAIN, AND THIS TIME THE DEFECT WAS IN THE TEST.** T3 asserted
`loadCalled` **synchronously** after calling `initTelemetry` — but that function suspends at its
FIRST `await` (`initCrashReporting`) before it ever reaches the stored-flag read, so at that instant
the load genuinely has not run. **The production path was correct and the assertion was scheduled
wrong.** Fixed with `await tester.pump(Duration.zero)` to drain the microtask queue, with the reason
recorded at the assertion so it is not re-derived.

**`kTelemetryInitTimeout` is a third kind, not a third value.** The file's existing rule is that the
KIND of call decides the bound: `kEmulatorAttachTimeout` crosses a socket to another process,
`kAppearanceRestoreTimeout` is a local prefs read measured at 2.4–6.0 ms. The telemetry calls are a
method-channel hop into already-loaded native code, so they got their own constant even at the same
duration — collapsing them into the prefs constant would have attached its measured-prefs-read
reasoning to a call it never measured.

⛔ **`initCrashReporting` GOT NO BOUND, DELIBERATELY** — its body is an early return plus two field
assignments, with **zero awaits**, so it cannot suspend and a timeout would advertise a hazard that
does not exist. The stored-flag read reuses the prefs constant **by kind**, which is why that
constant's doc now names both of its callers.

### 1.6 H5 — non-vacuity made structural

⭐ **THE FIRST POSITIVE TELEMETRY ASSERTIONS IN THE RUNG.** H2's witness could only pin a link and
H4's could only pin fail-closed-because-it-threw, since the levers need a Firebase app. The event
CALLS go through a global a test can replace, so `RecordingAnalytics` drives the real production path
to each real site.

**Non-vacuity is structural rather than conventional here.** An unwired site leaves the recorder
empty and `hasLength(1)` fails, so none of the four can pass on unwired code. Beyond that, each
discriminates a specific way of being wrong:

- **`game_started`** asserts empty before the first digit, one after, and **still one after a SECOND
  digit** — which is what catches a call site placed outside the `if (!_gameStarted)` block.
- **`hint_used`** asserts **2, not 3**, and **3 is exactly what a pre-`setState` call site would
  report** — so it discriminates placement, not merely presence.
- **`game_failed`** also asserts `game_completed` is empty, since the two terminal paths must not
  blur.
- **`RecordingAnalytics` IMPLEMENTS the interface rather than extending the no-op**, so a new method
  on `AnalyticsService` breaks the file loudly instead of silently inheriting a no-op that records
  nothing — a recorder that quietly stopped recording being the exact failure these tests rule out.

⛔ **No suppression test, deliberately:** *"the no-op swallows it"* is what the other four hundred
tests already do on every run, and such a test could pass on a site that was never wired at all.

### 1.7 The through-line, and what is still owed

Suite 397 → **412 passing, 1 skipped**; `flutter analyze` 0 at every commit; two of the five rungs
went red on their first run and both are recorded above rather than smoothed over.

⛔ **NOT ONE OF THE FIVE COMMITS PROVED RUNTIME, AND EVERY ONE OF THEM SAID SO IN ITS OWN MESSAGE**
rather than letting a green suite imply otherwise. What each *did* prove is above, and the ladder is
worth reading as a ladder: H1 resolution and native builds, H2 the link, H3 the stored flag and its
surface, H4 the wiring and its bounds, H5 the call path. **None of that is runtime**, and the reason
is structural rather than incidental — no Firebase app exists under `flutter_test`, and the
Crashlytics handlers are `!kDebugMode`-gated while every run has been debug.

⚠️ **THE CURRENT VERIFICATION STATUS LIVES IN `CLAUDE.md`'s PHASE-H SECTION, NOT HERE, AND THIS
PARAGRAPH DELIBERATELY DOES NOT RESTATE IT.** A status changes — the device session will change this
one — and a status with two homes is two edits and a chance to drift, which is the same rule the
preamble applies to constraints. **This section records what the rungs established as of H6; that
section is the authority on where things stand now.**

⏸ **Three stale comments predate Phase H and stay OWED to their own sweep**, untouched through all
six commits because none of this work caused them: `_update`'s *"ALL FIVE KEYS"*, the ACCOUNT
comment's *"reachable only from `SelectionScreen`"* (P4b's game-header gear falsified it), and a test
comment's *"save writes all five keys"*.

---

## 3. The shared privacy page (sub-feature 3)

*Written after deploy and push. ⛔ **NARRATIVE ONLY** — the live page is at
`sudoku-b934f.web.app/privacy.html` and the commit is Splendid `7ab7758`; those are the
authorities on what shipped, not this section.*

⚠️ **THE HEADING JUMPS 1 → 3 ON PURPOSE.** Sections are keyed to the sub-feature number, not to
sequence — sub-feature 2 (AdMob) has not run, so it has no section yet, exactly as the preamble
prescribes. This is not a missing section.

### 3.1 What recon overturned — the handoff was wrong twice, and grep caught both

⭐ **THE PAGE DOES NOT LIVE IN KILLER'S REPO.** The handoff scoped this as "a static page like
Killer's deletion page, one `firebase deploy`." Recon found Killer has **no hosting at all** — no
`.firebaserc`, no root `firebase.json`, no public dir. The deployed site lives entirely in the
**Splendid** repo at `sudoku-app/web-deletion/`, single-site, serving `sudoku-b934f.web.app`. So
this sub-feature's page commit landed in `sudoku-app` (`7ab7758`), not `sudoku-killer` — the only
Phase-H work to date that commits outside Killer's repo.

⛔ **AND `privacy.html` ALREADY EXISTED, ALREADY DEPLOYED, AND WAS FALSE ABOUT BOTH APPS.** Not a
new page — a rewrite. The deletion page one directory over had already been co-branded for both
apps (Splendid `17ac1d3`); the privacy page beside it was still Splendid-only and stale. The gap
was an asymmetry that already half-existed.

### 3.2 The finding that made this more than a copy-and-fix

⛔ **SPLENDID'S LIVE PRIVACY PAGE WAS FALSE ABOUT SPLENDID, NOT JUST ABOUT KILLER.** The handoff
flagged one line — `privacy.html:98`'s "we do not maintain user accounts" — as false for Killer.
Recon of **both** codebases found the falsehood ran through the summary, section 1a and section 6,
and was false for **Splendid too**: both apps gate on `AuthGate` (`requireAuth = true`), and both
write first name, last name, email and region to the shared Firestore `users/{uid}`. This is the
analytics-rung "seven counted claims falsified by the eighth field" pattern, on a published legal
page: fixing only line 98 would have shipped nine other falsehoods.

⚠️ **The full correction set, all code-verified against both repos:**
- **Accounts required / names collected** — inverted in summary, 1a, 6. True for both apps.
- **The Remove-Ads IAP text described a stub** — `adsRemoved` is a hardcoded `false` in both apps,
  the buttons open "coming soon" dialogs. Rewritten to "neither App currently offers any in-app
  purchase" rather than deleted, so the absence is stated.
- **The analytics list overstated both** — named `undo` and daily-challenge engagement, logged by
  neither app. Trimmed to the four real events. `screen_view` is Splendid-only (Killer deferred it
  at H5b) and fenced as such.

### 3.3 Why "leave Splendid's page alone" was rejected

⚠️ **THE CHEAP OPTION WAS NOT NEUTRAL.** Scoping strictly to Killer and leaving Splendid's page
untouched would have shipped a Killer page whose Splendid-branded sibling, on the same domain,
contradicted it — and left a live compliance page asserting no-accounts for an app that gates on
login. Recon established the two apps are the **same app for privacy purposes minus one row** (the
ad stack), so the honest shape was one co-branded page, shared body plus fenced divergences,
mirroring what `index.html` already did.

⛔ **THE SPLENDID-FACING CORRECTIONS WERE NOT OURS TO MAKE UNILATERALLY.** They are compliance copy
on The Golden Girl, LLC's live policy. The corrected page was drafted with every change marked
inline in a `<!-- CORRECTED -->` comment quoting the prior wording, and **deployed only after
Amit's sign-off** — not pushed as a rider on Killer work.

### 3.4 The divergences, fenced per app

⭐ **THREE FENCES, because a merged claim would be false for one app.** The consent model is the
load-bearing one: Killer owns a persisted opt-in switch (`defaultTelemetryConsent = false`,
"Share usage data" in Settings, always visible), while Splendid delegates to UMP, re-asked each
launch, with a "Manage consent" link hidden outside regulated regions. ⚠️ **A runtime question
stays open and the page is written to survive it either way:** whether Splendid's
`getConsentStatus()` returns `obtained` or `notRequired` in a non-regulated region is undocumented
in either repo and answerable only on a device or in GA4. So Splendid's fence says "governed by the
consent prompt shown where required by law" — asserting neither that collection is off everywhere
nor that it happens everywhere. The other two fences: `screen_view` (Splendid only), and the
device-local seen-state that deletion does not remove (Killer only — Splendid has no seen-state
store, and its puzzle cache **is** cleared on deletion, so the §7a example was fenced after Code
caught it applying a Killer-only fact to both).

⚠️ **THE ADVERTISING SECTION IS BUILT FOR AN EXTENSION IT DOES NOT YET MAKE.** Killer ships no ad
SDK; Splendid ships `google_mobile_ads` + UMP + ATT for real. The section names Splendid in a
single "Applies to" line and writes every generic ad/consent/identifier definition app-neutrally,
so **sub-feature 2 adds Killer with a one-line edit, not a rewrite** — and the disclosure ships in
the same commit as Killer's SDK, never ahead of it. Writing Killer's ad claims now would have been
the "claim ahead of its fact" defect the discipline forbids.

### 3.5 The through-line, and what this unblocks

Deploy-first, then commit: the page was live and md5-verified
(`8abd4237...` local == served) before `7ab7758` was written, so the commit describes a page that
already shipped rather than one intended to. Full-40 SHA verified local == remote; `project.pbxproj`
stayed unstaged throughout, in a repo where it was already dirty at session start.

⛔ **THIS RUNG UNBLOCKS SUB-FEATURE 2.** AdMob's UMP consent flow references the live privacy URL,
which now exists. And it clears the store-submission blocker of a blank privacy field. What it does
**not** do: nothing here touches Killer's own code — the page is HTML in another repo. Killer's
`CLAUDE.md` face-4 item (the `privacy.html` "no accounts" citation) is closed by this rung, in the
paired commit that carries this section.
