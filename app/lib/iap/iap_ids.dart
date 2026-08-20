// The Remove-Ads IAP product identifier.
//
// ⛔ ONE FLAT STRING, BOTH PLATFORMS, NOT bundle-rooted and NOT platform-split.
// Unlike the ad UNIT ids (ad_ids.dart), a store PRODUCT id is chosen freely and
// the same string is registered in BOTH App Store Connect and Play Console, so
// there is no `defaultTargetPlatform` split here. It is deliberately NOT the
// reverse-DNS `com.sarus.killer.remove_ads` form: that shape looks bundle-rooted
// and would invite a later "fix" to match one platform's bundle id (iOS
// `com.sarus.killerApp` and Android `com.sarus.killer_app` genuinely differ), so
// a flat name carries no such implication. The `killer_` prefix namespaces it
// the same way `GameSettingsStore`'s `killer_setting_*` keys are namespaced,
// against a future where Killer and Splendid share any console surface.
//
// ⚠️ THIS EXACT STRING MUST MATCH the product created in App Store Connect, in
// Play Console, and in the `.storekit` local-test config. A mismatch means
// `queryProductDetails` returns it in `notFoundIDs` and the purchase never
// offers. There is ONE source of truth for the string, and it is here.
const String kRemoveAdsProductId = 'killer_remove_ads';
