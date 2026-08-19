import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_service.dart';

// A bottom banner slot. Owns the BannerAd's whole lifecycle (load + dispose) so
// the host screen's diff is ONE line.
//
// ⚠️ THE PORT SOURCE JUSTIFIES THIS BY ITS OWN MONOLITH ("main.dart is already
// ~2900 lines"); Killer's reason is the opposite and stronger. This app took the
// no-monolith rule deliberately — every screen is its own file, and leaf widgets
// (number_pad, game_controls, win_confetti) are theirs — so an ad lifecycle
// bolted into a screen would be the first regression against it.
//
// ⛔ PLACEMENT IS THE POINT, and it is the CALLER'S job: this belongs in
// Scaffold.bottomNavigationBar, NOT as the last child of a screen's Column.
// bottomNavigationBar is laid out BELOW the body, so the body's own SafeArea and
// Padding terminate above it — the banner becomes a different REGION of the
// screen rather than the next item after the primary button. That structural
// separation is what keeps it clear of the accidental-tap trap CLAUDE.md's ad
// rules forbid. A hand-tuned SizedBox gap inside the Column would not: it leaves
// the ad as Play's immediate neighbour, one thumb-overshoot away.
//
// ⛔ The caller must also wrap this in SafeArea(top: false).
// bottomNavigationBar does NOT auto-inset, and Android 15+ (API 35+)
// force-enables edge-to-edge for targetSdk >= 35 — this app inherits Flutter's
// 36 — so without it the banner sits under the gesture pill. CLAUDE.md's
// enforced-edge-to-edge rule requires verifying that on an API 35+ device.
//
// ⛔ NEVER place this anywhere in the GameScreen tree, nor in the completion or
// game-over dialogs: those sit over the active puzzle board, and CLAUDE.md's ad
// model is explicit that a banner goes on "menu/home and results screens only,
// NEVER adjacent to the board or number pad" — which for a Killer board also
// means never crowding the cage-sum labels.
class BannerAdSlot extends StatefulWidget {
  const BannerAdSlot({super.key});

  @override
  State<BannerAdSlot> createState() => _BannerAdSlotState();
}

class _BannerAdSlotState extends State<BannerAdSlot> {
  BannerAd? _banner;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final banner = await ads.loadBanner();
    // Null is the normal quiet path, not an error: ads-removed, offline,
    // no-fill, or the FakeAdService under `flutter test`. Leave the reserved
    // strip empty and say nothing.
    if (banner == null) return;
    // The load outlived the widget. Dispose it HERE — dispose() below can only
    // reach an ad that made it into _banner, so without this the native view
    // leaks on any screen left during a slow load.
    if (!mounted) {
      banner.dispose();
      return;
    }
    setState(() => _banner = banner);
  }

  @override
  void dispose() {
    // Mandatory: a BannerAd holds a native view. Dropping the Dart reference
    // does not release it.
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Ads removed: no ad AND no reserved strip — someone who paid gets the space
    // back, not an empty band where the ad used to be.
    if (adsRemoved) return const SizedBox.shrink();
    final banner = _banner;
    // ⛔ THE SPACE IS RESERVED ALWAYS, LOADED OR NOT. Not reserving it means the
    // banner's arrival shrinks the body and the Play button JUMPS upward under a
    // thumb already travelling toward it — an accidental-tap trap in TIME rather
    // than in space. The cost is a quiet empty strip when offline or on no-fill:
    // that is dead space, not an error shown to the player, which is what
    // CLAUDE.md's "proceed silently, never surface an error" actually asks for.
    //
    // Height comes off AdSize.banner rather than a literal 50, so the reserved
    // space and the ad it reserves for cannot drift apart.
    //
    // No explicit colour, deliberately: an unpainted slot lets the Scaffold's own
    // background show through, which IS scaffoldBackgroundColor in every mode —
    // light (white), dark (0xFF12131E) and wallpaper (0xFF1A1A2E, an opaque
    // navy, and the same value `_pauseOverlay` reads). Reading the mode's own
    // value beats a literal that would be right in one mode and wrong in the
    // other two.
    return SizedBox(
      height: AdSize.banner.height.toDouble(),
      child: banner == null
          ? null
          : Center(
              // AdWidget needs a box matching the ad's own size; the platform
              // view does not size itself.
              child: SizedBox(
                width: banner.size.width.toDouble(),
                height: banner.size.height.toDouble(),
                child: AdWidget(ad: banner),
              ),
            ),
    );
  }
}
