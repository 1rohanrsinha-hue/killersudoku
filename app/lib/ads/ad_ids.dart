import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

// AdMob identifiers. TWO different things wear the word "id" here and confusing
// them is how you ship a crash or an unserved ad:
//
//   APP ids  — deliberately NOT in this file. They live in the native manifests
//              (ios/Runner/Info.plist GADApplicationIdentifier;
//              android/app/src/main/AndroidManifest.xml
//              com.google.android.gms.ads.APPLICATION_ID), because
//              play-services-ads reads them at PROCESS START, before any Dart
//              runs.
//   UNIT ids — Google's PUBLIC TEST units, below.
//
// ⛔ EVERY ID IN THIS APP IS A TEST ID TODAY — APP IDS AND UNIT IDS ALIKE. This
// is where Killer DIVERGES FROM THE PORT SOURCE, and the difference is a fact
// about what exists rather than a style choice. Splendid's app ids are REAL
// (publisher pub-8075481873387173, swapped in at its 547d686 and
// launch-verified); Killer has NO AdMob app and NO ad units in any console yet,
// so both halves are Google's public test values and the swap is deferred to the
// release cluster that creates the AdMob app.
//
// ⚠️ DO NOT COPY SPLENDID'S APP IDS ACROSS. They identify a DIFFERENT app to
// AdMob; pointing Killer's binary at them would attribute Killer's traffic to
// Splendid's account.
//
// kUseTestAds is THE SWAP POINT, and it is a documented marker rather than a
// live `kUseTestAds ? testId : realId` ternary ON PURPOSE. The real arm has no
// value to hold today, so a ternary would carry a permanently-dead arm and an
// empty placeholder string past the analyzer, buying nothing. The ternary lands
// in the serving batch, when both arms are real and neither is dead.
const kUseTestAds = true;

// Google's public test banner units, read from google_mobile_ads 9.1.0's own
// example (example/lib/reusable_inline_example.dart:94-95) rather than from
// memory.
const _testBannerAndroid = 'ca-app-pub-3940256099942544/6300978111';
const _testBannerIos = 'ca-app-pub-3940256099942544/2934735716';

// Google's public test interstitial units, from the same source
// (example/lib/main.dart:91-92, the interstitial load site).
const _testInterstitialAndroid = 'ca-app-pub-3940256099942544/1033173712';
const _testInterstitialIos = 'ca-app-pub-3940256099942544/4411468910';

// Google's public test rewarded units, from the same source
// (example/lib/main.dart:139-140, the rewarded load site).
const _testRewardedAndroid = 'ca-app-pub-3940256099942544/5224354917';
const _testRewardedIos = 'ca-app-pub-3940256099942544/1712485313';

// ⛔ defaultTargetPlatform, NOT dart:io's Platform.isAndroid. This is
// CORRECTNESS, not style: under flutter_test, `Platform` reports the HOST
// (macOS), so `Platform.isAndroid` would be false and the iOS branch would be
// taken SILENTLY — a test asserting the Android unit id would fail for a reason
// nothing in the assertion names. The rest of this app already reads
// defaultTargetPlatform for the same reason (main.dart's ATT gate, ad_ids' own
// callers), and `debugDefaultTargetPlatformOverride` is what lets a test drive
// both branches.
bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

String get bannerAdUnitId => _isAndroid ? _testBannerAndroid : _testBannerIos;

String get interstitialAdUnitId =>
    _isAndroid ? _testInterstitialAndroid : _testInterstitialIos;

String get rewardedAdUnitId =>
    _isAndroid ? _testRewardedAndroid : _testRewardedIos;
