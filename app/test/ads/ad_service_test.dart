// The ad service — H2 commit 3, scored against `docs/ad_service_prediction.md`.
//
// ⛔ WHAT THIS FILE CAN AND CANNOT ESTABLISH, STATED UP FRONT SO A GREEN RUN IS
// NOT OVER-READ. No real ad is constructible under `flutter_test`:
// `MobileAds.instance.initialize()` and every `*.load()` cross a platform
// channel that no test registers, and `AdWidget` needs a platform view. So
// NOTHING here drives `GoogleAdService`. What it drives is the FAKE — the state
// the suite actually runs in — plus the STRUCTURAL properties (unit-id
// selection, the global's default, the adsRemoved seam) that are observable
// without an SDK.
//
// ⛔ THEREFORE INSPECTION-ONLY, and named here rather than faked: A1's
// "no AdRequest outside ad_service.dart" (a grep-shaped claim about source),
// A2's consent read at each of the three formats, A3's native app-ids, A5's
// one-shot / dispose-before-show on the full-screen formats, I2's "no purchase
// symbol appears outside lib/iap/" (a grep-shaped claim about source, like
// A1's), and every real rendering question. A test that "proved" those would be
// proving something about a fake, which is worse than leaving them to review.
//
// ⚠️ A6 IS PARTLY OBSERVABLE HERE AND PARTLY NOT. That the rewarded members
// EXIST on the interface is checked below; that NO gameplay code calls them is
// a source-wide absence, checked by review.

import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/ads/ad_frequency.dart';
import 'package:killer_app/ads/ad_ids.dart';
import 'package:killer_app/ads/ad_service.dart';
import 'package:killer_app/iap/iap_ids.dart';
import 'package:killer_app/iap/iap_service.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('A8 — the `ads` global defaults to the fake', () {
    test('⭐ it is a FakeAdService before main() ever runs', () {
      // ⛔ THE WHOLE POINT: this suite never calls main(), so whatever the
      // global holds here is what every widget test runs against. A
      // GoogleAdService default would put a real SDK behind every pump.
      expect(ads, isA<FakeAdService>());
    });
  });

  group('A5 (fake half) — every path is quiet: null or false, never a throw',
      () {
    const fake = FakeAdService();

    test('⭐ loadBanner returns null rather than throwing', () async {
      expect(await fake.loadBanner(), isNull);
    });

    test('⭐ both show paths return false rather than throwing', () async {
      expect(await fake.showInterstitialIfReady(), isFalse);
      expect(
        await fake.showRewardedIfReady(onEarned: () {}, onDismissed: () {}),
        isFalse,
      );
    });

    test('⭐ the preloads complete without throwing', () async {
      await fake.initialize();
      await fake.preloadInterstitial();
      await fake.preloadRewarded();
    });

    test('⛔ a false return fires NEITHER rewarded callback', () async {
      // The interface contract: `false` means nothing was handed to the SDK, so
      // the CALLER owns its cleanup and must not be handed a dismiss signal it
      // would treat as "the ad is off screen".
      var earned = 0;
      var dismissed = 0;
      final shown = await fake.showRewardedIfReady(
        onEarned: () => earned++,
        onDismissed: () => dismissed++,
      );
      expect(shown, isFalse);
      expect(earned, 0);
      expect(dismissed, 0, reason: 'a false return must not signal dismissal');
    });

    test('⛔ rewardedReady is false, so the offer greys out', () {
      expect(fake.rewardedReady, isFalse);
    });
  });

  group('A6 — the rewarded members exist on the interface', () {
    test('⭐ all three are declared and reachable through AdService', () {
      // Typed as the INTERFACE, so this fails to compile if a member is dropped
      // from the abstract class rather than merely from an implementation.
      const AdService service = FakeAdService();
      expect(service.rewardedReady, isFalse);
      expect(service.preloadRewarded(), isA<Future<void>>());
      expect(
        service.showRewardedIfReady(onEarned: () {}, onDismissed: () {}),
        isA<Future<bool>>(),
      );
    });
  });

  group('A7 — adsRemoved is a live read, not a compile-time constant', () {
    test('⭐ it reads false today, and the read site survives', () {
      // ⚠️ THE ASSERTION IS WEAK BY NATURE AND THAT IS WHY IT IS COMMENTED. A
      // `const kAdsRemoved = false` would satisfy this too. What the getter
      // actually buys is that the analyzer cannot mark the guarded branches dead
      // and the tree-shaker cannot delete the reads — which is a property of the
      // DECLARATION, checked by review. This pins the value so a stray flip to
      // true is caught.
      expect(adsRemoved, isFalse);
    });

    tearDown(() async => disposeEntitlement());

    test('adsRemoved reads true after a persisted remove-ads entitlement loads',
        () async {
      SharedPreferences.setMockInitialValues(
        {'killer_setting_remove_ads': true},
      );
      final controller = StreamController<List<PurchaseDetails>>.broadcast();
      addTearDown(controller.close);
      expect(adsRemoved, isFalse); // seed is false before init
      await initEntitlement(purchaseStream: controller.stream);
      expect(adsRemoved, isTrue); // the real launch-load chain flipped it
    });

    test('adsRemoved flips true when a purchased Remove-Ads event arrives, '
        'and the entitlement is persisted', () async {
      SharedPreferences.setMockInitialValues(
        {'killer_setting_remove_ads': false},
      );
      final controller = StreamController<List<PurchaseDetails>>.broadcast();
      addTearDown(controller.close);
      await initEntitlement(purchaseStream: controller.stream);
      expect(adsRemoved, isFalse); // no persisted entitlement, no event yet

      controller.add([
        PurchaseDetails(
          purchaseID: 'test_purchase_1',
          productID: kRemoveAdsProductId,
          verificationData: PurchaseVerificationData(
            localVerificationData: '',
            serverVerificationData: '',
            source: 'test',
          ),
          transactionDate: null,
          status: PurchaseStatus.purchased,
        )..pendingCompletePurchase = false,
      ]);
      await pumpEventQueue();

      expect(adsRemoved, isTrue); // _onPurchaseUpdates -> _applyEntitlement(true)
      final saved = await GameSettingsStore().load();
      expect(saved.removeAds, isTrue); // persist:true wrote through the store
    });
  });

  group('A4 — unit ids are the real production units, split by target platform',
      () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('⭐ Android takes the Android units', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(bannerAdUnitId, 'ca-app-pub-8075481873387173/9604115122');
      expect(interstitialAdUnitId, 'ca-app-pub-8075481873387173/9013872006');
      expect(rewardedAdUnitId, 'ca-app-pub-8075481873387173/6977951788');
    });

    test('⭐ iOS takes the iOS units', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(bannerAdUnitId, 'ca-app-pub-8075481873387173/2108768481');
      expect(interstitialAdUnitId, 'ca-app-pub-8075481873387173/7281204112');
      expect(rewardedAdUnitId, 'ca-app-pub-8075481873387173/5976645123');
    });

    test('⛔ the two platforms DISAGREE, which is what dart:io would break', () {
      // ⭐ THE NON-VACUITY BAR FOR A4. Under `dart:io`'s `Platform.isAndroid`
      // the host reports macOS, so BOTH branches would silently return the iOS
      // ids and the two assertions above would still pass individually. Only
      // comparing them catches that.
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final android = bannerAdUnitId;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final ios = bannerAdUnitId;
      expect(android, isNot(ios));
    });

    test('⛔ every id is a real unit id, never a test id or an app id', () {
      // ⭐ THE GUARD, POINTED THE OTHER WAY SINCE THE REAL IDS LANDED. Two
      // regressions must fail loudly here, and neither is caught by the literal
      // pins above (which a careless edit would update in lockstep):
      //   - a TEST id creeping back in, which serves Google's demo inventory
      //     and earns nothing;
      //   - an APP id (~-separated) pasted where a UNIT id (/-separated)
      //     belongs, which no amount of runtime logging makes obvious.
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        debugDefaultTargetPlatformOverride = platform;
        for (final id in [
          bannerAdUnitId,
          interstitialAdUnitId,
          rewardedAdUnitId,
        ]) {
          expect(id, isNot(startsWith('ca-app-pub-3940256099942544/')),
              reason: 'a Google test unit id must not ship now that the AdMob '
                  'app exists ($platform)');
          expect(id, contains('/'),
              reason: 'a unit id is /-separated; a ~ here means an APP id was '
                  'pasted into a unit slot ($platform)');
        }
      }
    });
  });

  group('AdFrequency — the cap, ported', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('⛔ the FIRST ended game is never allowed an ad', () async {
      const cap = AdFrequency();
      expect(await cap.onGameEnded(), isFalse,
          reason: 'games == 0 before the increment, so the first game skips');
    });

    test('⭐ a later game is allowed when no ad has ever shown', () async {
      const cap = AdFrequency();
      await cap.onGameEnded(); // first game: counted, not allowed
      expect(await cap.onGameEnded(), isTrue);
    });

    test('⛔ an ad shown just now suppresses the next game', () async {
      const cap = AdFrequency();
      await cap.onGameEnded();
      await cap.recordShown();
      expect(await cap.onGameEnded(), isFalse,
          reason: 'inside the 3-minute gap');
    });

    test('⛔ a corrupt blob reads as empty and fails CLOSED', () async {
      SharedPreferences.setMockInitialValues({
        'killer_ad_frequency': 'not json at all',
      });
      const cap = AdFrequency();
      expect(await cap.onGameEnded(), isFalse);
    });

    test('⛔ an unknown schema version reads as empty, not as a grant',
        () async {
      SharedPreferences.setMockInitialValues({
        'killer_ad_frequency': '{"v":99,"games":50,"last":0}',
      });
      const cap = AdFrequency();
      expect(await cap.onGameEnded(), isFalse);
    });

    test('⛔ a FUTURE `last` (backward clock set) suppresses rather than grants',
        () async {
      // The rollback path: `elapsed` goes negative, and negative < the gap, so
      // it skips. An `elapsed.abs()` "fix" would turn this into a large elapsed
      // and let the ad through — the exact inversion the source comment forbids.
      final future = DateTime.now()
          .add(const Duration(days: 2))
          .millisecondsSinceEpoch;
      SharedPreferences.setMockInitialValues({
        'killer_ad_frequency': '{"v":1,"games":5,"last":$future}',
      });
      const cap = AdFrequency();
      expect(await cap.onGameEnded(), isFalse);
    });

    test('⭐ and that rollback is REPAIRED, so it is a skip and not a lockout',
        () async {
      final future = DateTime.now()
          .add(const Duration(days: 2))
          .millisecondsSinceEpoch;
      SharedPreferences.setMockInitialValues({
        'killer_ad_frequency': '{"v":1,"games":5,"last":$future}',
      });
      const cap = AdFrequency();
      await cap.onGameEnded(); // skips, and pins `last` to now
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('killer_ad_frequency')!;
      expect(raw.contains('$future'), isFalse,
          reason: 'the future timestamp must not survive, or every later ad '
              'is suppressed until the clock catches up');
    });

    test('⛔ recordShown stamps without counting a game', () async {
      const cap = AdFrequency();
      await cap.onGameEnded(); // games -> 1
      await cap.recordShown();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('killer_ad_frequency')!;
      expect(raw.contains('"games":1'), isTrue,
          reason: 'recordShown must not increment the game count');
    });
  });
}
