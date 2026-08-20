import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;

// AdMob identifiers. TWO different things wear the word "id" here and confusing
// them is how you ship a crash or an unserved ad:
//
//   APP ids  — NOT in this file. They live in the native manifests
//              (ios/Runner/Info.plist GADApplicationIdentifier;
//              android/app/src/main/AndroidManifest.xml
//              com.google.android.gms.ads.APPLICATION_ID), because
//              play-services-ads reads them at PROCESS START, before any Dart
//              runs. They are ~-separated (ca-app-pub-…~…).
//   UNIT ids — below, /-separated (ca-app-pub-…/…), one per format per platform.
//
// These are Killer's REAL production ids (AdMob app + units created 2026-08,
// publisher pub-8075481873387173). The two app ids differ by platform:
// iOS ~8754067881, Android ~9804209491.
//
// ⚠️ The shared publisher prefix 8075481873387173 also appears on Splendid's
// ids — same AdMob account, different apps. What makes these Killer's is the
// per-app suffix, NOT the prefix. Do not "correct" the shared prefix.
const _bannerAndroid = 'ca-app-pub-8075481873387173/9604115122';
const _bannerIos = 'ca-app-pub-8075481873387173/2108768481';

const _interstitialAndroid = 'ca-app-pub-8075481873387173/9013872006';
const _interstitialIos = 'ca-app-pub-8075481873387173/7281204112';

const _rewardedAndroid = 'ca-app-pub-8075481873387173/6977951788';
const _rewardedIos = 'ca-app-pub-8075481873387173/5976645123';

// ⛔ defaultTargetPlatform, NOT dart:io's Platform.isAndroid. This is
// CORRECTNESS, not style: under flutter_test, `Platform` reports the HOST
// (macOS), so `Platform.isAndroid` would be false and the iOS branch would be
// taken SILENTLY — a test asserting the Android unit id would fail for a reason
// nothing in the assertion names. `debugDefaultTargetPlatformOverride` is what
// lets a test drive both branches.
bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

String get bannerAdUnitId => _isAndroid ? _bannerAndroid : _bannerIos;

String get interstitialAdUnitId =>
    _isAndroid ? _interstitialAndroid : _interstitialIos;

String get rewardedAdUnitId =>
    _isAndroid ? _rewardedAndroid : _rewardedIos;
