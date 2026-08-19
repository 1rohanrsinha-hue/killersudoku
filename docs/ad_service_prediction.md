# ad_service_prediction.md - the ad service (H2 commit 3), LOCKED BLIND

**Pre-registered bars for commit 3: the ad-service interface-as-gate, FakeAdService,
GoogleAdService (banner + interstitial live, rewarded implemented-but-unwired), test unit
IDs, the test App ID in native config, and D5's deferred scoring.**

Locked blind at HEAD `0825255` (commit 2 pushed; consent layer live). At this HEAD Killer has
NO ad-service file, NO ad IDs, NO banner widget, NO frequency cap, and NO ad app-id in either
native manifest. `analytics_service.dart:198` exposes `bool get adPersonalizationAllowed`.
Not one line of commit 3 is written.

Read alongside `CLAUDE.md` (discipline - **it wins on any conflict**), the port source
(Splendid's `ad_service.dart` 1-403, `ad_ids.dart` 1-58, `banner_ad_slot.dart` 1-105,
`ad_frequency.dart` 1-132), and `docs/consent_layer_prediction.md` (D5, deferred here).

WARNING: **THIS IS A SCORED PREDICTION, NOT A DESIGN.** STOP: **BARS ARE SCORED AS WRITTEN,
NEVER MOVED.**

---

## 0 - Scope and the two things this commit is forced to add

Commit 3 is banner + interstitial LIVE, rewarded IMPLEMENTED IN GoogleAdService BUT WIRED TO
NOTHING (no gameplay caller, no _rewardedAdShowing, no button - that is commit 5). Test unit
IDs only.

STOP: **TWO ADDITIONS THIS COMMIT IS FORCED INTO, neither in the original ad-service sketch:**

1. **The native ad app-id, TEST value, both platforms.** `play-services-ads` reads
   `APPLICATION_ID` at PROCESS START and throws `IllegalStateException` if absent - a launch
   crash with no ad code involved. Killer has google_mobile_ads in-tree since 30f3602 and no
   app-id in either manifest. Commit 3 adds Google's PUBLIC TEST app-id (iOS
   `GADApplicationIdentifier`, Android `com.google.android.gms.ads.APPLICATION_ID`), NOT a
   real one - Killer has no AdMob app yet (that is the release-time cluster).
2. **The privacy-page trigger is "before any ads are SHOWN", not "before ads serve".** A
   test-unit banner on a device is an ad shown. Under `flutter test` the FakeAdService runs
   and shows nothing, so the code commit is honest; the paired §3 page edit (Splendid repo,
   Amit-signed) lands this window and gates DEVICE verification, not the code commit.

---

## 1 - The bars

### A1 - the interface IS the gate: no UI builds an AdRequest or picks a unit id  (LOAD-BEARING)

Every `AdRequest` construction and every unit-id read lives in `ad_service.dart` (and the
id getters in `ad_ids.dart`). `banner_ad_slot.dart` calls `ads.loadBanner()` and imports
google_mobile_ads only for `BannerAd`/`AdWidget`/`AdSize` types - it constructs no AdRequest
and names no unit id.

*Falsified by any `AdRequest(` outside ad_service.dart, or any `*AdUnitId` read outside
ad_service.dart / ad_ids.dart.*

### A2 - consent reads Killer's commit-2 getter, at every format, identically  (LOAD-BEARING)

Every ad request is `AdRequest(nonPersonalizedAds: !adPersonalizationAllowed)`, reading the
getter at `analytics_service.dart:198` - imported `show adPersonalizationAllowed`. Identical
text at banner, interstitial and rewarded. No format has a second consent rule; none reads a
private field or a local.

*Falsified if any format omits the consent read, reads a different value, or if the import
resolves to anything but the commit-2 getter.* The default-false getter means Firebase-init
failure yields NON-personalized, never optimistic (analytics_service.dart:192-196).

### A3 - the test App ID in native config is the TEST id, both platforms  (LOAD-BEARING)

`GADApplicationIdentifier` (iOS Info.plist) and `com.google.android.gms.ads.APPLICATION_ID`
(Android manifest) are added, both set to Google's PUBLIC TEST app-id
(`ca-app-pub-3940256099942544~...`), NOT a real publisher id.

*Falsified by a real (non-3940256099942544) app-id in either manifest; or by the id being
absent from either (the Android absence is a launch crash).* A real app-id would claim an
AdMob app that does not exist - a claim ahead of its fact.

### A4 - test UNIT ids, hardcoded from the plugin example, platform-split by defaultTargetPlatform  (structural)

Unit ids are Google's public test units, hardcoded consts, selected by
`defaultTargetPlatform == TargetPlatform.android` - NOT `dart:io Platform` (which reports the
host under flutter_test and would silently take the iOS branch). No live `kUseTestAds` ternary
with a dead real arm.

*Falsified by a real unit id, by a `dart:io Platform` platform check, or by a ternary carrying
an empty real-id placeholder past the analyzer.*

### A5 - every ad path fails silent: null/false, never a throw to the player  (LOAD-BEARING)

`loadBanner` returns null on ads-removed / init-fail / load-fail / no-fill. `showInterstitialIfReady`
and `showRewardedIfReady` return false rather than throw. No ad path surfaces an error to the
player. Completer double-completion is guarded on every load; the one-shot null-before-show
holds on interstitial and rewarded; mandatory `fullScreenContentCallback` dispose is set BEFORE
show() on both full-screen formats.

*Falsified by any ad path that can throw to a caller, or any full-screen show that does not null
before show / does not set the dispose callback before show().*

### A6 - rewarded is implemented but wired to NOTHING this commit  (structural)

`GoogleAdService` implements all three rewarded members (preloadRewarded, rewardedReady,
showRewardedIfReady), copied from the port source. But NO gameplay code calls them: no
`_rewardedAdShowing`, no timer-freeze, no rewarded button, no caller in game_screen. The
rewarded members are reachable only through the interface, unused.

*Falsified if any gameplay/lifecycle wiring for rewarded appears this commit (that is commit 5);
or if the rewarded members are stubbed/inert rather than fully implemented.*

STOP: **the adsRemoved-is-absent-from-rewarded property transfers WITH the code.** All three
rewarded members omit the `adsRemoved` guard that banner/interstitial carry - deliberate, the
"paying players keep opt-in rewarded" feature. *Falsified if an adsRemoved guard is added to any
rewarded member by pattern-matching the other formats.*

### A7 - adsRemoved is a getter returning false, not a const  (structural)

`bool get adsRemoved => false;` - a getter, so the analyzer cannot call guarded branches dead
and the tree-shaker cannot delete the read sites. The IAP seam (sub-feature 4) flips this one
body. *Falsified by `const adsRemoved` or by the read sites being eliminable.*

### A8 - the `ads` global defaults to FakeAdService  (structural)

`AdService ads = const FakeAdService();` at module top. Any path before main() wires the real
service - and `flutter test`, which never runs main() - is inert by construction. *Falsified if
the global defaults to GoogleAdService or is nullable-and-unset.*

### D5 (from consent_layer_prediction) - ad init sits OUTSIDE the firebaseReady guard  (LOAD-BEARING, deferred here)

If commit 3 wires `ads = GoogleAdService(); ads.initialize()` into main(), it sits OUTSIDE any
firebaseReady guard - ads do not need Firebase, and gating them would make the fail-closed
non-personalized path unreachable. *Falsified if ad init is placed behind firebaseReady.* NOTE:
if main() wiring is itself deferred (ad service exists but is not yet set as the global), D5
stays deferred to that commit and is marked still-deferred, not held.

---

## 2 - What is NOT barred

- **Real ad rendering.** Device + test-unit ads, gated behind the §3 page edit. No test shows an ad.
- **The Android launch-crash-today question.** Whether Killer already crashes on Android launch
  (app-id absent since 30f3602) is a device fact; A3 fixes it going forward but this doc does not
  establish the prior state.
- **Frequency-cap timing correctness.** ad_frequency.dart's wall-clock cap ports; its 3-minute /
  not-first-game behaviour is device/time behaviour, not bar-scored here.
- **The §3 page edit's wording.** Scored by Amit sign-off + the disclosure rule, not a bar here.
- **Rewarded gameplay behaviour.** Commit 5 entirely.

---

## 3 - The main()-wiring fork  (stated before build)

Commit 3 may either (a) land the ad-service files and set `ads = GoogleAdService()` in main()
now, or (b) land the files with the global still defaulting to Fake, deferring the main() swap.
**PREDICTED: (a)** - wire it now, outside firebaseReady (D5), so the banner slot has a live
service. If (b), D5 stays deferred and the banner is inert until the swap commit - scored as
written, decided on merits.

---

## 4 - Scoring

A paired `docs/ad_service_result.md` scores each bar AS WRITTEN. A green suite proves the
FakeAdService path and the interface shape; it proves nothing about real ad rendering (§2).
D5's real fork resolves here or is marked still-deferred.
