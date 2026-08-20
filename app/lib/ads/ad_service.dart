import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../analytics/analytics_service.dart' show adPersonalizationAllowed;
import '../iap/iap_service.dart' show removeAdsEntitled;
import 'ad_ids.dart';

// The ONE place this app constructs an ad. UI code calls the `ads` global below
// (via BannerAdSlot) and never builds an AdRequest or picks a unit id itself —
// the same indirection AnalyticsService uses, for the same reason: NEVER gate at
// the call sites. A missed analytics call site is a silent consent violation; a
// missed ad call site is either a consent violation OR an ad shown to someone
// who paid to remove them. The interface IS the gate.
//
// ⭐ THE CONSENT VALUE COMES FROM THE SPLIT GATE, AND THAT IS THE ONE PLACE THIS
// FILE'S WIRING DIFFERS FROM THE PORT SOURCE EVEN THOUGH THE TEXT IS IDENTICAL.
// `adPersonalizationAllowed` (analytics_service.dart) is written ONLY by
// `applyConsent`, from `adConsentGranted && attGranted` — the UMP AD consent and
// ATT, never the player's *Share usage data* telemetry answer. A player who
// turned telemetry OFF can still receive personalized ads, and one who turned it
// ON is not thereby consenting to them. Do not "simplify" any request below to
// read a telemetry value.
//
// Isolation caveat, stated rather than pretended away: loadBanner returns the
// plugin's own BannerAd, so the type leaks through the interface. The caller
// needs a concrete BannerAd to hand to AdWidget, and building widgets inside a
// service is the worse trade. The isolation here is a CONVENTION with nothing
// enforcing it — main.dart already imports google_mobile_ads directly for UMP —
// exactly as the analytics equivalent says of itself.
abstract class AdService {
  // Starts the Mobile Ads SDK. Idempotent: repeat calls join the same in-flight
  // Future rather than re-initializing.
  Future<void> initialize();

  // Loads a banner, or returns null. Null on ads-removed, on init failure, on
  // load failure, and on no-fill. NEVER throws and never surfaces an error to
  // the player: CLAUDE.md's ad rules require a failed ad to proceed normally
  // with no error shown ("If an ad fails to load, proceed silently").
  Future<BannerAd?> loadBanner();

  // Banks ONE interstitial for later. Fire-and-forget: no return value, never
  // throws. Called at game start so the ad is ready long before the game ends —
  // loading is not showing, so this does not touch the "never mid-puzzle" rule
  // (the only show-trigger is a game that has ended).
  Future<void> preloadInterstitial();

  // Shows the banked interstitial if there IS one. Returns true iff an ad was
  // handed to the SDK. NEVER throws and NEVER blocks: no ad banked (offline,
  // no-fill, ads-removed, or one already spent) simply returns false and the
  // caller carries on. The caller must already have navigated — this is fired
  // unawaited, so it can never delay anything.
  Future<bool> showInterstitialIfReady();

  // ── Rewarded ────────────────────────────────────────────────────────────────
  //
  // ⛔ IMPLEMENTED HERE, WIRED TO NOTHING. No gameplay code calls the three
  // members below in this commit: there is no rewarded button, no
  // `_rewardedAdShowing` flag and no lifecycle handling for the mid-ad Android
  // `paused` event. That is a later sub-feature, and landing the implementation
  // without its caller is deliberate — the seam is reviewable on its own.
  //
  // ⚠️ THE REWARDED PATH DELIBERATELY IGNORES adsRemoved — all three members
  // below, and the button that will eventually drive them. This is the ONE place
  // adsRemoved behaves differently across formats, and the omission is the
  // FEATURE, not a missing check. CLAUDE.md: the one-time IAP "permanently
  // disables banner + interstitial; rewarded remains opt-in". A player who paid
  // to remove ads may still CHOOSE to watch one for a hint; suppressing the
  // offer would take away something they are entitled to. Do NOT "fix" this by
  // pattern-matching the adsRemoved guards in loadBanner/preloadInterstitial.

  // Banks ONE rewarded ad. Fire-and-forget, never throws.
  Future<void> preloadRewarded();

  // Whether a rewarded ad is banked RIGHT NOW. Read by the UI to decide whether
  // to offer the reward at all — unlike an imposed ad, a player who taps an
  // opt-in offer and gets silence is worse off than one who never saw it, so the
  // offer greys out instead of no-op'ing.
  bool get rewardedReady;

  // Shows the banked rewarded ad. onEarned fires ONLY if the player actually
  // earns the reward — never on show, never on dismiss (see the impl). Returns
  // true iff an ad was handed to the SDK; the reward is NOT implied by true.
  //
  // onDismissed is the AD-IS-OFF-SCREEN signal, and it exists because the
  // returned Future CANNOT serve as one: show() resolves on DISPATCH, while the
  // ad is still up (same dispatch-vs-display property documented on
  // showInterstitialIfReady). A caller that pauses something around the ad and
  // un-pauses it after the await would un-pause mid-ad. Its contract:
  //
  //   • Fires AT MOST ONCE, and ONLY after a successful dispatch (i.e. only on
  //     a `true` return). Both terminal paths reach it — the player DISMISSED
  //     the ad (whether they earned the reward or bailed out early), and the ad
  //     FAILED TO SHOW. A fail-to-show that stayed silent would strand whatever
  //     the caller paused, which is worse than the problem onDismissed solves.
  //   • A `false` return means it will NEVER fire — nothing was ever handed to
  //     the SDK, so THE CALLER OWNS ITS OWN CLEANUP on that path.
  Future<bool> showRewardedIfReady({
    required void Function() onEarned,
    required void Function() onDismissed,
  });
}

// The Remove-Ads IAP seam, FILLED. Reads the entitlement the IAP service writes
// (iap_service.dart's `removeAdsEntitled`, a module bool seeded false, written
// by the single `_applyEntitlement` on a real purchase/restore or the launch
// re-read of the persisted flag). Every ad request follows this one getter;
// there is no second source of truth. This is the socket AdMob commit 3 left
// open, now wired to real purchase state.
//
// ⛔ STILL A GETTER, DELIBERATELY NOT A CONST — the reason survives the flip.
// A const would let the analyzer call the guarded ad branches dead and the
// tree-shaker delete the read sites; the getter keeps all five reads real. The
// body changed from a literal to a field read; the getter-ness did not.
//
// ⛔ THE REWARDED CARVE-OUT IS UNTOUCHED BY THIS FLIP — no `adsRemoved`/
// `removeAdsEntitled` read was added to any rewarded member. Removing ads kills
// banner + interstitial; rewarded stays opt-in for paying players. Do NOT
// pattern-match this read into the rewarded path.
bool get adsRemoved => removeAdsEntitled;

// The state before main() wires ads up, and the state under `flutter test`
// (which pumps screens directly and never runs main() — see widget_test.dart).
// Every method is inert and nothing touches a platform channel, so the smoke
// test links the plugin without ever calling into it.
class FakeAdService implements AdService {
  const FakeAdService();

  @override
  Future<void> initialize() async {}

  @override
  Future<BannerAd?> loadBanner() async => null;

  @override
  Future<void> preloadInterstitial() async {}

  @override
  Future<bool> showInterstitialIfReady() async => false;

  @override
  Future<void> preloadRewarded() async {}

  // Never ready, so the offer stays greyed out under `flutter test` and before
  // main() wires the real service in. onEarned can therefore never fire here.
  @override
  bool get rewardedReady => false;

  // Returns false, so per the interface contract NEITHER callback can fire:
  // no reward, and no dismiss signal the caller would otherwise wait on.
  @override
  Future<bool> showRewardedIfReady({
    required void Function() onEarned,
    required void Function() onDismissed,
  }) async =>
      false;
}

class GoogleAdService implements AdService {
  // Held so loadBanner can await it. An ad must not be requested before the SDK
  // is up; awaiting the stored Future makes that true BY CONSTRUCTION, rather
  // than by reasoning about whether the launch sequence happens to take long
  // enough.
  Future<void>? _init;

  @override
  Future<void> initialize() => _init ??= MobileAds.instance.initialize();

  @override
  Future<BannerAd?> loadBanner() async {
    if (adsRemoved) return null;
    try {
      await initialize();
    } catch (e, st) {
      debugPrint('MobileAds init failed (non-fatal, no ad shown): $e\n$st');
      return null;
    }
    // BannerAd.load() resolves when the REQUEST is dispatched, not when the ad
    // arrives — the outcome lands on the listener. Bridge the callbacks to a
    // Future, the same pattern main.dart uses for UMP's callback-based
    // requestConsentInfoUpdate. Guard both listeners against double-completion.
    final completer = Completer<BannerAd?>();
    final banner = BannerAd(
      // Fixed 320x50. The anchored-adaptive sizes need an async platform call
      // and the obvious entry point (getAnchoredAdaptiveBannerAdSize) is
      // DEPRECATED; its replacements return a LARGE banner, which is a different
      // product decision, not a like-for-like swap. Fixed keeps this commit
      // analyze-clean and sync.
      size: AdSize.banner,
      adUnitId: bannerAdUnitId,
      // The resolved AD consent, written by applyConsent and defaulting to
      // false — so "no consent" AND "consent never ran at all" (the path where
      // Firebase failed to init, so the whole UMP block was skipped) both mean
      // NON-personalized. Never optimistic. CLAUDE.md: non-personalized ads are
      // the fallback when consent is declined.
      request: AdRequest(nonPersonalizedAds: !adPersonalizationAllowed),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!completer.isCompleted) completer.complete(ad as BannerAd);
        },
        onAdFailedToLoad: (ad, error) {
          // Dispose it: a BannerAd that failed to load still holds a native
          // object. The SDK does not clean this up for us.
          ad.dispose();
          debugPrint('Banner failed to load (non-fatal, no ad shown): $error');
          if (!completer.isCompleted) completer.complete(null);
        },
      ),
    );
    try {
      await banner.load();
    } catch (e, st) {
      banner.dispose();
      debugPrint('Banner load threw (non-fatal, no ad shown): $e\n$st');
      return null;
    }
    return completer.future;
  }

  // The one banked interstitial. Null means "nothing to show" — which is the
  // normal state, not an error. Nulled on show (one-shot: an interstitial is
  // dead once displayed and must be reloaded), so the next preload re-banks.
  InterstitialAd? _interstitial;

  @override
  Future<void> preloadInterstitial() async {
    if (adsRemoved) return;
    if (_interstitial != null) return; // already banked; don't stack requests
    try {
      await initialize();
    } catch (e, st) {
      debugPrint('MobileAds init failed (non-fatal, no interstitial): $e\n$st');
      return;
    }
    // InterstitialAd.load is STATIC and its Future resolves when the REQUEST is
    // dispatched, not when the ad arrives — the outcome lands on the callback.
    // Same Completer bridge as loadBanner. Note onAdLoaded here is typed
    // (GenericAdEventCallback<InterstitialAd>), so unlike the banner it needs no
    // cast.
    final completer = Completer<InterstitialAd?>();
    try {
      await InterstitialAd.load(
        adUnitId: interstitialAdUnitId,
        // Identical consent read to the banner's — adPersonalizationAllowed is
        // written by applyConsent and defaults false, so no-consent and
        // consent-never-ran both yield NON-personalized. One consent path for
        // every ad format; there is no second rule for interstitials.
        request: AdRequest(nonPersonalizedAds: !adPersonalizationAllowed),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            if (!completer.isCompleted) completer.complete(ad);
          },
          onAdFailedToLoad: (error) {
            debugPrint('Interstitial failed to load (non-fatal): $error');
            if (!completer.isCompleted) completer.complete(null);
          },
        ),
      );
    } catch (e, st) {
      debugPrint('Interstitial load threw (non-fatal): $e\n$st');
      return;
    }
    final ad = await completer.future;
    if (ad == null) return;
    // Ads may have been removed while this was in flight. Don't bank it.
    if (adsRemoved) {
      ad.dispose();
      return;
    }
    _interstitial = ad;
  }

  @override
  Future<bool> showInterstitialIfReady() async {
    if (adsRemoved) return false;
    final ad = _interstitial;
    if (ad == null) return false;
    // Null the field BEFORE showing: one-shot. Two callers arriving together
    // must not both show the same ad, and the ad is dead after display anyway.
    _interstitial = null;
    // MANDATORY per the plugin's own contract (ad_listeners.dart: "[Ad.dispose]
    // should be called from [onAdFailedToShowFullScreenContent] and
    // [onAdDismissedFullScreenContent]"). Nothing else disposes an interstitial
    // — unlike BannerAd, no widget owns it — so omitting either leaks a native
    // object. Must be set BEFORE show().
    ad.fullScreenContentCallback = FullScreenContentCallback<InterstitialAd>(
      onAdDismissedFullScreenContent: (ad) => ad.dispose(),
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('Interstitial failed to show (non-fatal): $error');
        ad.dispose();
      },
    );
    try {
      await ad.show();
    } catch (e, st) {
      debugPrint('Interstitial show threw (non-fatal): $e\n$st');
      ad.dispose();
      return false;
    }
    // TRUE MEANS DISPATCHED, NOT DISPLAYED — and that is a deliberate choice.
    // show()'s Future resolves when the SDK accepts the call; whether pixels
    // actually appeared arrives later on onAdShowedFullScreenContent /
    // onAdFailedToShowFullScreenContent. Bridging that would need a second
    // Completer for marginal gain, because the failure mode of the simpler
    // version is safe: the caller stamps the frequency cap for an ad that may
    // not have displayed, i.e. the player sees FEWER ads. Every uncertainty in
    // this cap is steered the same way.
    return true;
  }

  // ── Rewarded ────────────────────────────────────────────────────────────────
  //
  // ⚠️ NOTE THE ABSENCE OF adsRemoved BELOW — in all three members. It is
  // deliberate and load-bearing; see the interface. Remove-Ads kills banner and
  // interstitial; rewarded REMAINS opt-in for paying players.

  RewardedAd? _rewarded;

  @override
  bool get rewardedReady => _rewarded != null;

  @override
  Future<void> preloadRewarded() async {
    if (_rewarded != null) return; // already banked; don't stack requests
    try {
      await initialize();
    } catch (e, st) {
      debugPrint('MobileAds init failed (non-fatal, no rewarded): $e\n$st');
      return;
    }
    // Same Completer bridge as the other formats: load() is STATIC and resolves
    // on dispatch, the outcome lands on the callback. onAdLoaded is typed to
    // RewardedAd (no cast); onAdFailedToLoad is FullScreenAdLoadErrorCallback —
    // ONE arg, like the interstitial's and unlike the banner's two-arg form.
    final completer = Completer<RewardedAd?>();
    try {
      await RewardedAd.load(
        adUnitId: rewardedAdUnitId,
        // Same consent read as every other format — one consent path, no
        // special rule for rewarded.
        request: AdRequest(nonPersonalizedAds: !adPersonalizationAllowed),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            if (!completer.isCompleted) completer.complete(ad);
          },
          onAdFailedToLoad: (error) {
            debugPrint('Rewarded failed to load (non-fatal): $error');
            if (!completer.isCompleted) completer.complete(null);
          },
        ),
      );
    } catch (e, st) {
      debugPrint('Rewarded load threw (non-fatal): $e\n$st');
      return;
    }
    _rewarded = await completer.future;
  }

  @override
  Future<bool> showRewardedIfReady({
    required void Function() onEarned,
    required void Function() onDismissed,
  }) async {
    final ad = _rewarded;
    if (ad == null) return false;
    // One-shot, same as the interstitial: null before showing so two taps can't
    // show (or reward from) the same ad twice.
    _rewarded = null;
    // The at-most-once guard on onDismissed. The two callbacks below are
    // mutually exclusive in practice, but the caller un-pauses real state off
    // this signal, so it is guarded rather than assumed — the same discipline
    // as the `completer.isCompleted` checks on every load path in this file.
    var dismissedFired = false;
    void fireDismissed() {
      if (dismissedFired) return;
      dismissedFired = true;
      onDismissed();
    }

    // Mandatory dispose contract, identical to the interstitial's — nothing else
    // owns a rewarded ad. Set BEFORE show().
    //
    // BOTH paths also fire onDismissed: dismissal is the normal end (reward
    // earned OR bailed out early — see the grant note below), and a
    // failure-to-show means the ad never appeared, so anything the caller
    // paused for it must be released just the same.
    ad.fullScreenContentCallback = FullScreenContentCallback<RewardedAd>(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        fireDismissed();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('Rewarded failed to show (non-fatal): $error');
        ad.dispose();
        fireDismissed();
      },
    );
    try {
      // ⚠️ THE GRANT LIVES HERE AND NOWHERE ELSE. onUserEarnedReward is a
      // SEPARATE native event from onAdDismissedFullScreenContent (different
      // dispatchers, different fields — verified in the plugin's
      // ad_instance_manager). So a player who opens the ad and bails early fires
      // DISMISS and never REWARD, and gets nothing — automatically, by the API's
      // own shape rather than by a guard we wrote. Do NOT move onEarned into the
      // dismiss callback or call it beside show(): either would hand out the
      // reward for closing the ad, which is the whole thing this separation
      // prevents. The RewardItem's amount/type are ignored on purpose — the
      // reward is decided by the app, not by the ad unit.
      await ad.show(onUserEarnedReward: (ad, reward) => onEarned());
    } catch (e, st) {
      debugPrint('Rewarded show threw (non-fatal): $e\n$st');
      ad.dispose();
      // Deliberately does NOT fire onDismissed: nothing was dispatched, so this
      // is a `false` return, and `false` means the CALLER cleans up. Firing here
      // as well would break the "only after a successful dispatch" half of the
      // contract and hand the caller two release signals for one failure.
      return false;
    }
    return true;
  }
}

// Set once in main(), read everywhere. A mutable top-level global matching this
// app's existing convention (`analytics`, `appWallpaperNotifier`,
// `authStatusNotifier`) rather than a DI framework this codebase has never had.
// Defaults to the fake, so any path that runs before main() finishes wiring — or
// a test that never runs main() at all — is inert by construction.
AdService ads = const FakeAdService();
