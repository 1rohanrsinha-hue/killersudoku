# iap_seam_prediction.md - the Remove-Ads IAP seam (H-IAP commit 1), LOCKED BLIND

**Pre-registered bars for the first IAP commit: the `in_app_purchase` dependency, the
`IapService` interface + `FakeIapService` default, the `keyRemoveAds` entitlement key in
`GameSettingsStore`, the `adsRemoved` getter flip from a hardcoded literal to a written field,
and the launch-time entitlement wiring (the `purchaseStream` subscription + the entitlement
load). The UI is commit 2; the docs reconciliation is commit 3.**

Locked blind at Killer HEAD `af524d7`. At this HEAD: `in_app_purchase` is in NEITHER the pubspec
nor the lockfile nor the pub cache; there is no `BILLING` permission and no `.storekit` file;
`adsRemoved` is a top-level library getter with a hardcoded body (`bool get adsRemoved => false;`
at `ad_service.dart:112`), NOT on the `AdService` interface, read at five sites (four in
`ad_service.dart`, one in `banner_ad_slot.dart:79`); `GameSettingsStore` holds eight keys and no
entitlement key; `main()` has no purchase wiring. Not one line of commit 1 is written.

Read alongside `CLAUDE.md` (discipline - **it wins on any conflict**), the H2 predict/result doc
pairs (`consent_layer`, `ad_service`, `rewarded_lifecycle`, `manage_consent`) as the genre, and
the recon that pinned every line number cited below. Splendid is NOT a port source for this rung:
it has no `in_app_purchase` dependency, no purchase file anywhere in the repo, the identical
`=> false;` stub at its own `ad_service.dart:97`, and two `_stubDialog`-wired placeholder rows.
This rung is WRITE-FRESH on both sides; CLAUDE.md's copy-clean mechanism does not apply.

WARNING: **THIS IS A SCORED PREDICTION, NOT A DESIGN.** STOP: **BARS ARE SCORED AS WRITTEN,
NEVER MOVED.** A bar that needs its own test edited to pass is FALSIFIED, not repaired.

---

## 0 - Scope, the plugin surface, and the divergence this commit is forced into

The plugin's surface (from the pub.dev page for `in_app_purchase 3.3.0`, read during the
planning session and NOT confirmed against any copy in-tree - the package was absent from both
lockfiles and the pub cache at lock time) forces a shape that is NOT the ad-service idiom, and
the prediction names the divergence rather than pattern-matching the neighbour:

- **Results arrive on a broadcast `purchaseStream`, never through a call's return.**
  `buyNonConsumable` and `restorePurchases()` both return without the outcome; the outcome
  (`purchased` / `restored` / `pending` / `error`) is delivered asynchronously on the stream,
  including updates from a PREVIOUS app session at startup. The ad service's callbacks-not-streams
  rule is inverted here by the plugin, and this commit cannot copy it.
- **The subscription must be app-lifetime and established at launch**, not in a screen's
  `initState`: the entitlement gates ads app-wide and is read before any screen mounts, and the
  previous-session replay only arrives if the listener is up at startup. The precedent is
  `_authStateSubscription` (`auth_state.dart:40/48`) - a module-level sub in the service file,
  established by an init function `main()` triggers - NOT a widget.
- **`completePurchase` is mandatory** on every delivered `purchased`/`restored` with
  `pendingCompletePurchase` true: skipping it re-delivers the transaction every launch and blocks
  re-purchase on iOS, and refunds after 3 days on Android.

STOP: **THE ENTITLEMENT SEAM MIRRORS `adPersonalizationAllowed`, NOT the ad service's instance
shape.** `adsRemoved` is a top-level sync getter over no state today. The flip gives it a private
module-level backing field seeded `false` and ONE writer, exactly like `_adPersonalizationAllowed`
(`analytics_service.dart:198-199`, its writer the last line of `applyConsent`). All five read
sites stay synchronous and their bytes are untouched. The entitlement persists as a NINTH key in
`GameSettingsStore`, device-global, absent-means-false, no migration - the `keyTelemetryConsent`
precedent verbatim (`game_settings_store.dart:277`), because a purchase is per-store-account and
restored per-device, never per-Firebase-uid.

STOP: **FIVE THINGS THIS COMMIT ADDS, none a port:**

1. The dependency (`in_app_purchase: ^3.3.0`), the Android `BILLING` permission, and the
   `.storekit` local-test config. The pubspec change drags an iOS build into this commit
   (CLAUDE.md's pubspec rule), because the plugin carries native code on both platforms.
2. `IapService` (abstract) + `FakeIapService` (the default global) + the real impl. The interface
   is the gate, as the ad service's is - but stream-shaped, per section 0.
3. `keyRemoveAds` in `GameSettingsStore` (ninth key/field, `copyWith`, `load`, `save`), following
   `keyTelemetryConsent` line for line.
4. The `adsRemoved` flip: hardcoded `false` becomes a read of a written module-level field.
5. The launch wiring: an extracted `initEntitlement`-shape function (module sub established +
   entitlement loaded), injectable via an optional `load` param, run OUTSIDE every `firebaseReady`
   guard, and correct at its seed because the suite never runs it.

---

## 1 - The bars

### I1 - the dependency lands with its native obligations, test id from a const, no real product id  (structural)

`in_app_purchase: ^3.3.0` in `pubspec.yaml`; `pubspec.lock` and `Podfile.lock` move in the SAME
commit (the native-code pubspec rule). The Android `com.android.vending.BILLING` permission is
present in `AndroidManifest.xml` - VERIFY whether the plugin injects it via merge or it must be
declared; either way the merged manifest carries it. A `.storekit` config exists for iOS local
testing. The non-consumable product id is a hardcoded const (following `ad_ids.dart`'s test-id
shape), NOT read from a real store product this commit.

*Falsified if the pubspec change lands without its lockfile/Podfile companions; if `BILLING` is
absent from the merged Android manifest; or if a real (non-test) product id or a real AdMob-style
publisher value is hardcoded.*

STOP: **the version `^3.3.0` is from the pub.dev page read in planning, NOT confirmed in-tree -
the build MUST confirm the resolvable pin via `flutter pub add --dry-run` before landing**, since
the cache held no copy at lock time. A different resolved version is a scored note, not a
falsification, PROVIDED the surface I1-I5 bar against is unchanged.

### I2 - `IapService` is the gate; no UI builds a PurchaseParam or reads purchaseStream directly  (LOAD-BEARING)

Every `purchaseStream` subscription, every `buyNonConsumable`/`restorePurchases`/`completePurchase`
call, and every `queryProductDetails` lives in the IAP service file. UI code (commit 2) will call
service methods and read a single entitlement signal; it constructs no `PurchaseParam` and touches
no plugin purchase symbol. This commit lands the interface and impl with NO UI, so the bar here is:
the plugin's purchase symbols appear in exactly one file.

*Falsified by any `buyNonConsumable`/`buyConsumable`/`restorePurchases`/`completePurchase`/
`purchaseStream`/`PurchaseParam` outside the one IAP service file.*

### I3 - the entitlement is written by ONE writer, mirroring the adPersonalizationAllowed shape  (LOAD-BEARING - this is the seam spine)

`adsRemoved`'s body changes from `=> false` to a read of a private module-level `bool` seeded
`false`. That field has exactly ONE writer. Both terminal entitlement paths - a `purchased`/
`restored` stream delivery, and the launch-time load of the persisted flag - route through that
single writer; there is no second assignment site. The write also persists the flag to
`GameSettingsStore` (so a purchase survives relaunch) OR the launch load reads what a prior write
persisted - the field and the store agree.

*Falsified if `_adsRemoved` (or its equivalent) has more than one assignment site; if the stream
handler writes the field but not the store (a purchase that vanishes on relaunch); or if
`adsRemoved`'s getter reads anything but that one field.*

STOP: **the seed stays `false` and that is load-bearing, exactly as `adsRemoved`'s hardcoded
`false` and `_adPersonalizationAllowed`'s `false` are.** The suite never runs the launch load
(widget_test pumps SudokuApp nine times, never `main()`), so the field must be correct at its
declaration for every screen test that reads a banner slot. Fail-OPEN to ads (seed false = ads
show) is the safe default: the failure direction is "a paying player briefly sees ads until the
load resolves", never "the paid tier is given away free".

### I4 - the launch wiring is extracted, `load`-injectable, and OUTSIDE every firebaseReady guard  (LOAD-BEARING)

The launch-time entitlement work (establish the `purchaseStream` subscription + load the persisted
flag through the single writer) is an EXTRACTED function `main()` calls - not inlined in `main()` -
taking an optional `Future<GameSettings> Function()? load` (or equivalent) injection param, exactly
as `restoreAppearance` (`main.dart:457`) and `initTelemetry` (`main.dart:513`) do and for the
identical stated reason: `widget_test` never runs `main()`, so anything inlined is untested. It is
placed with the ungated `ads = GoogleAdService()` pair (`main.dart:326-327`), OUTSIDE every
`firebaseReady` guard, because entitlement needs no Firebase - gating it would couple the paid tier
to Firebase health for no reason.

*Falsified if the wiring is inlined in `main()` with no injection seam; if it sits inside a
`firebaseReady` guard; or if the module subscription is established somewhere a screen test's pump
would re-establish or leak it (it must live in the service file, module-level, like
`_authStateSubscription`).*

STOP: **the injection seam's ONLY purpose is drivability, and per the precedents it must make the
FAILURE paths drivable** - a load that throws, a load that never resolves (bounded by `.timeout`
the way both precedents bound theirs). A seam that only admits a happy-path fake is scored
inspection-only on its failure legs, as the consent-layer D3/D4 were.

### I5 - `FakeIapService` is the default global, inert, and the real service is wired only before main()  (structural)

`IapService iap = const FakeIapService();` (or the file's global idiom) at module top. Every
`FakeIapService` method is inert - no plugin call, no platform channel, a never-ready/no-entitlement
default - so `flutter test`, which never runs `main()`, links the plugin without calling into it,
exactly as `FakeAdService` does. The real service replaces the global only on a path before
`runApp`.

*Falsified if the global defaults to the real service; if it is nullable-and-unset; or if any
`FakeIapService` method touches a platform channel.*

### I6 - the A7 test is STRENGTHENED to the new shape, not loosened  (LOAD-BEARING - anti-gaming)

`ad_service_test.dart`'s A7 group asserts `adsRemoved == false` today, and its own comment says its
purpose is to catch a stray flip. Once the getter reads a written field, A7 changes from "asserts
the literal false" to "asserts false when no entitlement is set AND true when the entitlement field
is written" - a STRENGTHENING (it now drives both states), never a loosening. No other existing
assertion in the ad suite changes meaning; any change there is a mechanical arity update, not an
assertion edit.

*Falsified if A7 is deleted, skipped, or weakened to still assert only the literal false; if the
getter is changed such that A7 cannot drive the true state (e.g. the writer is unreachable from a
test); or if any OTHER ad-suite assertion is loosened to accommodate the seam.*

STOP: **"edit the test that exists to catch this flip" is the exact shape the discipline forbids
doing silently.** A7 must end MORE discriminating than it began - driving false-then-true through
the real writer - or the flip shipped with its guard removed rather than upgraded.

### I7 - the rewarded carve-out SURVIVES; no adsRemoved guard reaches any rewarded member  (LOAD-BEARING)

After the flip, the three rewarded members (`preloadRewarded`, `rewardedReady`,
`showRewardedIfReady`, `ad_service.dart` 309-412) still contain NO `adsRemoved` read. The flip
changes the getter's body and touches none of the five existing read sites and adds none to
rewarded. This is the "paying players keep opt-in rewarded" feature, load-bearing per the interface
comment (63-70) and CLAUDE.md.

*Falsified by any `adsRemoved` read inside any rewarded member; or by the flip pattern-matching the
banner/interstitial guards into rewarded.*

### I8 - the entitlement KEY follows keyTelemetryConsent exactly: device-global, absent-means-false, no migration  (structural)

`keyRemoveAds` (or the file's naming) is added to `GameSettingsStore` as the ninth key, with a
ninth field on `GameSettings`, its `copyWith` arm, its `load` read via the tolerant `_bool`
(absent -> false), and its `save` write. No migration code, no delete-on-first-run - an absent key
reads false, so a pre-IAP install lands un-entitled, the only defensible reading. Device-global
(not uid-scoped), matching the store's stated line.

*Falsified if the key is uid-scoped; if a migration or first-run delete is written; if the load is
not tolerant (a bad stored value must cost the one default, not throw); or if the field is added
without all four of copyWith/load/save/default.*

---

## 2 - What is deliberately NOT barred

- **That a real purchase completes on a device or a real `.storekit` session.** The `FakeIapService`
  path is tested; the real `buyNonConsumable`/stream round-trip needs StoreKit local testing (iOS)
  or a Play licence-test account (Android). No test drives the real store.
- **That `restorePurchases` restores a real prior purchase.** The stream-replay is the plugin's
  contract; the fake stands in for it under test. Device/StoreKit only.
- **That `completePurchase` actually finalizes with the store.** The CALL is barred present (I2);
  the store acting on it is the plugin contract, device-only.
- **The resolvable version's exact digits.** `^3.3.0` is from the pub.dev page read in planning,
  not confirmed in-tree; the build confirms the pin via dry-run (I1). A different resolved version
  is a note, not a falsification, if the surface is unchanged.
- **The UI (commit 2) and the docs reconciliation (commit 3).** Not this commit.
- **The Android BILLING injection MECHANISM.** I1 bars the permission's PRESENCE in the merged
  manifest; whether the plugin merges it or it is declared by hand is a build detail, not a bar.

---

## 3 - The forks this doc binds  (stated before the build)

1. **Where the launch entitlement wiring lives.** PREDICTED: an extracted, `load`-injectable
   function called from `main()`, placed with the ungated ads pair OUTSIDE `firebaseReady` (I4),
   with the module `StreamSubscription` in the IAP service file per the `_authStateSubscription`
   precedent. If the build inlines it in `main()` or guards it on `firebaseReady`, that is a scored
   deviation, decided on merits, not folded in.
2. **Whether the entitlement flag and its writer land together.** PREDICTED: TOGETHER, in this one
   commit - the `GameSettingsStore` header's own warning ("a field WITHOUT its consumer is a stub
   nobody can see") forbids splitting the ninth key from the getter-flip that reads it. If the build
   lands the key without the writer, I3/I8 are scored against that split.

---

## 4 - Scoring

A paired `docs/iap_seam_result.md` scores each bar AS WRITTEN. A green suite proves the
`FakeIapService` path, the single-writer seam, the strengthened A7, the surviving rewarded
carve-out, and the ninth-key persistence; it proves nothing about a real store purchase, a real
restore, or a real `completePurchase` (section 2). No bar is moved to match the build; a falsified
bar is reported falsified and analysed.
