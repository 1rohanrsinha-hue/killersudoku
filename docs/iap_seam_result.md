# iap_seam_result.md - scoring the Remove-Ads purchase seam (IAP commit 1 of 3)

**Scores `docs/iap_seam_prediction.md`, locked blind at `dde487e`, against the
implementation at `a67bd6c`.**

STOP: **THE BARS ARE SCORED AS WRITTEN. NONE WAS MOVED, REWORDED OR RETIRED.** All eight
held. But two are the finding, and this doc keeps them explicit rather than averaging them
into a clean scoreboard: I6 held STRONGER than the bar asked (the grant path through
`_onPurchaseUpdates` had zero coverage before this commit), and the seam's central patch
began as an overclaim that was corrected mid-build - the async rejection it was written to
fix is made TESTABLE here, not fixed in production.

Gates at scoring time: `flutter analyze` 0, `flutter test` **478 passing, 1 skipped** (the
476 baseline plus 2 new A7 subtests). Podfile.lock additive (+1 pod,
in_app_purchase_storekit). Android BILLING confirmed in the MERGED manifest. iOS Xcode
compile fails at HEAD in google_mobile_ads 9.1.0, established pre-existing by a clean-tree
control build (section 3) - separately scoped, not this commit's defect.

---

## 0 - Scoreboard

| bar | verdict |
|---|---|
| **I1** dep + native obligations, test-only product id, no real store id | HELD (iOS compile leg pre-existing-blocked) |
| **I2** IapService is the gate, no purchase symbol outside the IAP file | HELD (literal, via re-export) |
| **I3** ONE entitlement writer, adsRemoved reads the written field | HELD (spine) |
| **I4** launch wiring extracted, load-injectable, OUTSIDE firebaseReady | HELD |
| **I5** FakeIapService is the inert default global | HELD |
| **I6** A7 STRENGTHENED not loosened | HELD, and STRONGER than the bar asked |
| **I7** rewarded carve-out survives, no adsRemoved read in any rewarded member | HELD |
| **I8** keyRemoveAds follows keyTelemetryConsent exactly | HELD |

---

## 1 - THE REAL CONTENT: the seam's central patch was an overclaim, corrected mid-build

STOP: **the first fix for making the entitlement load testable was insufficient, and naming
why is the honest record.** The load-bearing seam is `initEntitlement`, which subscribes to
the purchase stream and applies the persisted entitlement at launch. Under `flutter_test`,
`InAppPurchase.instance` cannot be constructed - its constructor starts an UNAWAITED
connection Future that rejects in-zone. The first patch (PATCH A) wrapped the subscription in
a synchronous try, on the stated premise that those surfaces "throw at CONSTRUCTION."

**That premise was wrong, and the failing test proved it.** The rejection is ASYNChronous:
the constructor returns normally and the connection Future rejects AFTER the expression
returns, so a synchronous try cannot catch it. The A7 true-load test failed with a
post-completion zone error at the subscription line - inside the try that was supposed to
guard it.

**The correction that shipped:** a stream-injection seam. `initEntitlement` gained an optional
`purchaseStream` parameter defaulting to the real singleton's stream, resolved lazily inside
the guard. A test passes a `StreamController` stream and NEVER constructs the real singleton,
so the async rejection cannot fire under test. PATCH A's synchronous try was kept (it still
guards a genuine synchronous throw, e.g. a missing platform registration) and its comment
corrected to name the two distinct failure shapes and which mitigation covers which.

STOP: **injection makes the path TESTABLE; it does NOT fix the async rejection in production.**
On a real device with an unreachable store, `main()` still calls `initEntitlement()` with no
argument, still touches the real singleton, and that connection Future can still reject - into
Flutter's zone-error handler rather than a failing test. That is a real unhandled rejection,
recorded here as inspection-only, NOT closed by this commit. The seam bought test coverage of
the grant/load logic, not a production fix for an unreachable store.

The latch-order half of PATCH A stands on its own merits and is kept: `_entitlementInitialized`
latches AFTER the subscription, not before, so a subscribe failure leaves the module retryable
rather than latched-but-unsubscribed with the persisted entitlement never loaded.

---

## 2 - I6: HELD, and stronger than the bar asked

**As locked:** I6 required A7 STRENGTHENED not loosened - drive `adsRemoved` false-then-true
through the REAL writer, never a seam poke.

**What shipped:** two A7 subtests, both through the real writer via the injected stream.

- **Load path.** A persisted `killer_setting_remove_ads: true` is seeded, `initEntitlement` is
  driven with an injected stream, and `adsRemoved` flips false -> true through the real
  launch-load chain (`initEntitlement` -> load -> `_applyEntitlement`). The existing false-assert
  test is untouched.
- **Grant path - untested until this commit.** A real `PurchaseDetails`
  (`status: purchased`, `pendingCompletePurchase: false`, `productID: kRemoveAdsProductId`)
  is emitted on the injected stream, driving `_onPurchaseUpdates -> _applyEntitlement(true,
  persist: true)`. The test asserts BOTH the in-memory flip AND the persisted write via
  `GameSettingsStore().load()`. The purchase trigger - the writer's actual real-world path -
  had no test coverage before this commit.

STOP: **the grant-path test is the strongest leg, and it exists because the seam decision
opened it.** I6 asked that the load path be driven through the real writer; the stream seam
made the GRANT path drivable too, which is a strictly stronger bar than I6's letter. Nothing
was loosened; the strengthening is real, not nominal.

Both are MEMORY-path proofs: the injected stream means the real `InAppPurchase` singleton is
never constructed, so the real purchase-DELIVERY path on a device is unexercised. That boundary
is section 4.

---

## 3 - The bars that held

### I1 - HELD (iOS compile leg pre-existing-blocked)
`in_app_purchase ^3.3.0` resolved; Podfile.lock additive (+7 lines, one pod,
in_app_purchase_storekit, verified byte-additive with zero ads-pod perturbation).
`com.android.vending.BILLING` present in the MERGED Android manifest, injected transitively by
`com.android.billingclient:billing:8.0.0` - presence in the merged output, which is what I1
bars, not the source manifest (unchanged). The `.storekit` config uses `killer_remove_ads`
(test-local), no real store id anywhere.

STOP: **the iOS build's Xcode compile leg does NOT pass, and it is not this commit's defect.**
A clean-tree control build (working tree stashed to `dde487e`, no IAP anything) produced the
BYTE-IDENTICAL failure - google_mobile_ads 9.1.0, same two modules, same two headers, same line
numbers. The pod-resolution leg (which generates Podfile.lock) ran; the Xcode compile leg is red
at HEAD independent of the IAP work. I1's native-obligation artifact (the moved Podfile.lock) is
correct; the compile failure is a separately-scoped ads-rung defect, section 5.

### I2 - HELD (literal, via re-export)
The plugin import stays confined to `lib/iap/iap_service.dart`. A narrow re-export
(`show PurchaseDetails, PurchaseStatus, PurchaseVerificationData`) lets the test reach the
purchase types THROUGH the IAP module. Grep: five purchase-symbol hits outside lib/iap/, all in
`test/ads/ad_service_test.dart`, all reaching via the `killer_app/iap/iap_service.dart` import;
ZERO raw `package:in_app_purchase` imports outside lib/iap/. Named inspection-only in the test
header, beside A1 as the other grep-shaped claim.

### I3 - HELD (spine)
`_applyEntitlement` is the sole assignment to `_removeAdsEntitled` (one hit). The stream seam
added no writer. `adsRemoved => removeAdsEntitled` reads the written field. Teardown routes
through the same single writer.

### I4 - HELD
`unawaited(initEntitlement())` at main.dart, in the ungated window after the ads pair and before
`restoreAppearance`, OUTSIDE every firebaseReady guard. The two added optional parameters
(`load`, `purchaseStream`) leave the call site byte-identical - main.dart needed no edit for the
seam, confirming the load-injectable shape did not disturb the launch wiring.

### I5 - HELD
`IapService iap = const FakeIapService();` unchanged - the inert default global. Any path before
main() wires the real service, and `flutter test` (which never runs main()) is inert by
construction.

### I6 - HELD, stronger. See section 2.

### I7 - HELD
The `adsRemoved => removeAdsEntitled` flip is confined to banner/interstitial read sites; the
three rewarded members carry no `adsRemoved` guard - the deliberate "paying players keep opt-in
rewarded" feature. No adsRemoved read appears in any rewarded member.

### I8 - HELD
Ninth field `removeAds` at all code sites; `keyRemoveAds` mirrors `keyTelemetryConsent`'s
absent-means-false doc; device-global, no migration. The four stale "eight" doc claims in the
store were reconciled when the field landed.

---

## 4 - Honest scope: what a green suite here does NOT establish

- **Not the real purchase-delivery path on a device.** Both A7 tests inject a stream and never
  construct the real `InAppPurchase` singleton; the plugin's real delivery of a purchase event is
  the SDK contract, unexercised here.
- **Not the production async rejection.** Injection makes the path testable; on a device with an
  unreachable store, `initEntitlement()` still touches the real singleton and its connection
  Future can reject into the zone handler (section 1). Inspection-only, not fixed.
- **Not that the real StoreKit/Play purchase flow works.** No test opens a real product sheet or
  completes a real purchase; the `.storekit` config is StoreKit-local-test scaffolding for a
  device run, not exercised by any test.
- **Not the iOS binary.** The Xcode compile fails at HEAD (section 3, 5); no iOS device has run
  Killer since google_mobile_ads landed, so nothing in this commit is iOS-device-verified.

---

## 5 - Carried forward

- **The iOS build failure is a real, separately-scoped repo fact.** `main` does not build for
  iOS and has not since google_mobile_ads landed at H2 - a non-modular-header error in
  google_mobile_ads 9.1.0 under framework modules, the standard fix a Podfile `post_install`
  flag, not a code change. CLAUDE.md's iOS-device-verified marker is from `d9c05be`, before the
  ads rung, and no marker currently records that iOS is red. It blocks all iOS device
  verification (the owed ATT prompt and mid-ad backgrounding runs) until fixed. Its own commit,
  against the ads rung, not this one.
- **Commit 2 (the UI)** - Remove Ads / Restore Purchases rows in settings, neutral "Restore
  complete" either way, both paths writing entitlement through this commit's single writer.
- **Commit 3 (the docs reconciliation)** - privacy-page disclosure (Amit-signed) plus the
  batched stale-claim fixes.
