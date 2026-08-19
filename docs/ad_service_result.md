# ad_service_result.md - scoring the ad service (H2 commit 3)

**Scores `docs/ad_service_prediction.md`, locked blind at `f4e59d0`, against the
implementation at `3d1390f`.**

STOP: **THE BARS ARE SCORED AS WRITTEN. NONE WAS MOVED, REWORDED OR RETIRED.** All nine held.
After two commits where bars fell honestly (consent-layer D6/D7), this one holds clean - the
right outcome for a copy-adapt of well-understood files where the judgment was spent in the
prediction, not the build.

Gates at scoring time: `flutter analyze` 0, `flutter test` **441 passing, 1 skipped** (the 420
baseline plus 21 new tests in `test/ads/ad_service_test.dart`).

---

## 0 - Scoreboard

| bar | verdict |
|---|---|
| **A1** the interface is the gate | HELD |
| **A2** consent reads the commit-2 getter, identically | HELD |
| **A3** the native app-id is Google's test id, both platforms | HELD (inspection-only) |
| **A4** test unit ids, defaultTargetPlatform split | HELD |
| **A5** every path fails silent | HELD (fake half tested, real half inspection) |
| **A6** rewarded implemented but wired to nothing | HELD |
| **A7** adsRemoved is a getter, not a const | HELD |
| **A8** the ads global defaults to FakeAdService | HELD |
| **D5** ad init outside the firebaseReady guard | HELD, path (a) - closes here |

---

## 1 - The bars that held, and the honest edges on three of them

### A1 - HELD
`grep "AdRequest("` outside ad_service.dart returns nothing; the three `*AdUnitId` reads live
only in ad_service.dart / ad_ids.dart. banner_ad_slot.dart calls `ads.loadBanner()` and imports
google_mobile_ads only for types.

### A2 - HELD
Three `AdRequest(nonPersonalizedAds: !adPersonalizationAllowed)` sites, byte-identical. The
import resolves to Killer's commit-2 getter (`analytics_service.dart:198`) - analyze green
proves resolution. The copy-adapt seam the transfer manifest warned about was smaller than
feared: the getter name matched, so the consent wiring copied unchanged.

### A3 - HELD (inspection-only)
Both manifests carry the `3940256099942544` test app-id, verified against the plugin's own 9.1.0
example (iOS `~1458002511`, Android `~3347511713`), not accepted from the plan.

STOP: **crash-prevention is NOT verified.** `play-services-ads` reading `APPLICATION_ID` at
process start and crashing if absent is why the id is mandatory, but no Android device has run
Killer since the dependency landed at 30f3602. The id is present; that it prevents the crash is
inspection-only until a device launch.

### A4 - HELD
Test unit ids, hardcoded consts, split by `defaultTargetPlatform`. A non-vacuity test asserts
the two platforms DISAGREE - a `dart:io Platform` regression would return iOS ids on both and
pass the individual per-id assertions while silently taking the wrong branch under flutter_test.
That test is what makes A4 more than a spot-check.

### A5 - HELD (fake half tested, real half inspection)
The FakeAdService paths are tested, including "a false return fires neither callback". The
one-shot null-before-show, dispose-before-show, and Completer double-completion guards live in
GoogleAdService and are unreachable under flutter_test (which never constructs a real ad). Their
correctness is inspection-only, as the prediction's own A5 scope allowed.

### A6 - HELD, and the grep was NOT clean
adsRemoved guards sit at four sites - banner and interstitial only - and are absent from all
three rewarded members, the deliberate "paying players keep opt-in rewarded" feature.

STOP: **one grep hit is reported rather than hidden.** Searching rewarded symbols outside
lib/ads/ returns `game_screen.dart:760` - a pre-existing `// AD-SEAM, DEFERRED` comment left by
the lifecycle work. It is prose, not a call: no `_rewardedAdShowing` field, no button, no caller.
A6 holds, but an empty-grep claim would have been false, and the hit is named.

### A7 - HELD (a declaration fact the test states rather than proves)
`bool get adsRemoved => false;` - a getter so the analyzer cannot dead-code the guarded branches
and the tree-shaker cannot delete the read sites. The test pins the value `false`; the
getter-vs-const property itself is a source fact, and the test says so rather than pretending a
runtime assertion proves it.

### A8 - HELD
`AdService ads = const FakeAdService();` at module top, plus a test. Any path before main() wires
the real service - and flutter_test, which never runs main() - is inert by construction.

### D5 - HELD, path (a), and closes here
`ads = GoogleAdService(); unawaited(ads.initialize());` at `main.dart:325-326`, outside every
firebaseReady guard, after the ATT block, before restoreAppearance. The predicted fork resolved
as predicted. D5 was carried from the consent-layer prediction as deferred; it is now scored and
closes.

---

## 2 - A cross-reference the build surfaced: commit 2's ATT path was device-inert until now

Folding `NSUserTrackingUsageDescription` into Info.plist this commit (it shares the file A3
edits) revealed that commit 2's ATT path could never have prompted on any device - the key was
absent, so iOS silently skips the prompt and Apple rejects the build without it.

This does NOT retroactively falsify commit 2's D4: D4 was scored inspection-only, device
behaviour explicitly carved out, and the code path (post-frame registration + re-apply) was
correct. But the carve-out was covering a real gap. The ATT string added here is what makes
commit 2's ATT path reachable on a device at all. Recorded so the two commits read together
honestly: D4's code was right and its device leg was inert, and commit 3 closed the inertia.

---

## 3 - Honest scope: what a green suite here does NOT establish

- **Not that any real ad renders.** No test mounts a BannerAdSlot or requests an interstitial;
  the suite runs FakeAdService, which shows nothing. Real rendering needs a device AND the
  privacy-page section 3 edit live (the page promises to name Killer before any ad is shown).
- **Not that A3 prevents the Android launch crash.** Inspection-only until a device launch -
  which is also the cheapest verification available, since nothing has run Killer on Android
  since 30f3602 and both the prior crash and its fix are unverified.
- **Not that the frequency cap behaves over real time.** ad_frequency.dart's wall-clock 3-minute
  / not-first-game logic ported; its timing is device/clock behaviour, not bar-scored.
- **Not that rewarded works.** It is implemented but wired to nothing (A6). Whether it behaves
  under the Android mid-ad lifecycle is commit 5 entirely.
