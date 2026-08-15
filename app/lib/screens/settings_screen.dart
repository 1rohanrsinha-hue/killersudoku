// The settings screen: the GAMEPLAY section, and nothing else.
//
// COPY-ADAPTED from Splendid's `SettingsScreen` / `_SettingsScreenState` (its
// app/lib/settings_screen.dart) per docs/TRANSFER_MANIFEST.md's copy-clean
// mechanism. The shape ports — a `ListView` of tiles, one `_update` per change,
// the null guard while the store answers — and the four tile widgets come over
// with it; the entity names and the excluded sections do not.
//
// ⛔ GAMEPLAY ONLY, AND EVERY OMISSION IS A DECISION RATHER THAN A STUB.
// ⚠️ THIS BLOCK LISTED SIX SECTIONS AS OUT, AND THREE OF THEM HAVE SINCE
// LANDED. It read that Splendid "also carries APPEARANCE (dark mode),
// WALLPAPER, a 'Sound & vibration' tile, CURRENT GAME, ACCOUNT and PRIVACY",
// each out for its own reason, "and Killer has no auth, no IAP and no UMP
// consent to hang the remaining sections off". APPEARANCE and WALLPAPER shipped
// with the appearance rung; ACCOUNT shipped at A6, because auth landed.
//
// ⛔ WHAT IS STILL OUT, AND WHY EACH IS OUT FOR A DIFFERENT REASON:
//
//   Sound & vibration  `GameSettings` has no `soundEnabled` field. The applause
//                      rung shipped win audio with NO toggle deliberately: the
//                      phone's mute switch is the control.
//   CURRENT GAME       structurally inapplicable, not skipped. Its "Reset
//                      current game" row is gated on settings opened MID-GAME,
//                      and Killer has no mid-game entry point (see below).
//   PRIVACY            UMP consent, which is monetisation-chunk work.
//   Remove Ads /       likewise monetisation. Splendid hangs both off its
//   Restore Purchases  ACCOUNT section; Killer's carries only the identity rows.
//
// ⏸ AND `Delete Account` IS HELD, NOT OMITTED — see the ACCOUNT section below.
// ⚠️ A tile whose setting has no consumer is exactly the stub `GameSettings`'
// own header forbids, which is why none of the above is stubbed in early.
//
// ⛔ NO `inGame` FLAG, AND THAT IS WHY THE DROPDOWNS ARE ALWAYS LIVE.
// Splendid's screen is reachable MID-GAME, so it takes an `inGame` flag,
// disables both budget dropdowns on it, and renders a "Finish or abandon your
// game to change these." notice underneath. Killer's entry point is the
// SELECTION screen only — `GameScreen` reads all five settings at CONSTRUCTION
// (`SelectionScreen._onPlay` threads them in), so a mid-game write could not
// reach the live board and offering one would be the misleading control that
// gate exists to prevent. With no game running there is nothing to disable, so
// the flag, the gate and the notice all go together rather than one of them
// surviving as dead wiring.
//
// ⭐ AND IT WRAPS `AppBackground`, WITH SPLENDID'S FOUR-PART APPBAR MACHINERY
// INTACT: `extendBodyBehindAppBar: true`, a transparent `AppBar`, an explicit
// `systemOverlayStyle`, and the manual `Padding(top: kToolbarHeight)`. Those
// are ONE mechanism, not four choices — they let the wallpaper draw behind a
// transparent bar and then put the list back below it. ⛔ Do not "simplify" any
// one of them away: an `AppBar` with no explicit style derives one from its
// background colour, and a TRANSPARENT background estimates as dark (alpha is
// ignored), asking for light glyphs on a white screen.
//
// ⚠️ THIS SCREEN NEEDS THE STYLE RE-DERIVED MORE THAN ANY OTHER, and Splendid
// says why: it is the one screen where the wallpaper can change WHILE IT IS
// OPEN — the picker is right there. `_update` calls `setState`, so this whole
// build re-runs on a selection and the style cannot go stale behind it. That is
// why the picker and this bar had to land together.

import 'package:flutter/material.dart';

import '../app_background.dart';
import '../app_theme.dart';
import '../auth/auth_service.dart';
import '../settings/game_settings_store.dart';

/// The gameplay settings, editable between games.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.accountEmail});

  /// The signed-in account's email, for the ACCOUNT section's read-only row.
  /// **Tests only** — production passes nothing and it resolves through
  /// [AuthService].
  ///
  /// ⛔ IT EXISTS FOR THE SAME REASON `userScope` DOES (A5), AND IT IS THE SAME
  /// SHAPE: reading `FirebaseAuth.instance` under `flutter_test` throws, so a
  /// screen that resolves an identity in `build` is unmountable in a suite that
  /// has no Firebase app. Optional-nullable, supplied means test, null means
  /// production.
  ///
  /// ⚠️ NULL IS NOT A TESTABLE VALUE HERE. A test cannot use this to simulate a
  /// signed-in user who has NO email, because null means "resolve it for real".
  /// That case is unreachable today anyway (email/password is the only
  /// provider), and the row is hidden when the email is absent or empty.
  final String? accountEmail;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// The loaded settings, or null until the store answers.
  ///
  /// ⚠️ THE NULL IS A REAL STATE AND IT GETS A SPINNER, unlike
  /// `SelectionScreen`'s pre-resolve frame, which renders an ABSENCE. The
  /// difference is what the screen would otherwise show: that screen has a
  /// header and two section labels to render meanwhile, whereas every row here
  /// is a control whose VALUE is the thing being waited on — a switch cannot be
  /// drawn "not yet". Splendid draws the same line at this screen.
  GameSettings? _settings;

  /// The account's email, resolved ONCE at mount.
  ///
  /// ⛔ RESOLVED IN `initState`, NOT IN `build`, AND THAT IS THE A5 LESSON
  /// APPLIED RATHER THAN RE-LEARNED. The port source reads
  /// `FirebaseAuth.instance.currentUser` inside `build` (its
  /// settings_screen.dart:271). Here that would re-read an identity on every
  /// rebuild — every switch toggle — and, worse, would throw from `build`
  /// rather than from mount, where a test can see it plainly.
  late final String? _accountEmail;

  @override
  void initState() {
    super.initState();
    // ⛔ `??` SHORT-CIRCUITS, so a supplied email means [AuthService] is never
    // touched. That is what keeps this screen mountable in a suite with no
    // Firebase app, and it is why the parameter is nullable rather than
    // defaulted.
    _accountEmail = widget.accountEmail ?? AuthService().currentUser?.email;
    GameSettingsStore().load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
  }

  /// Confirms, signs out, and returns to the gate.
  ///
  /// ⛔ IT TOUCHES NO STORAGE, AND THE OMISSION IS THE DECISION. Statistics, the
  /// saved game and settings all stay on the device: a logged-out player is the
  /// same person signing back in, and their data is waiting under their uid when
  /// they do. **Only account DELETION clears anything.** *(Splendid draws the
  /// identical line.)*
  ///
  /// ⛔ AND IT DOES NOT ROUTE TO THE LOGIN SCREEN. `signOut` flips
  /// `authStatusNotifier`, so `AuthGate` has already swapped its child
  /// underneath; `popUntil` only clears the routes pushed ABOVE the gate (this
  /// screen, and the game screen when in play). Pushing `LoginScreen` here would
  /// put a second one on top of the gate's.
  Future<void> _logout() async {
    final confirmed = await _confirmLogout();
    if (confirmed != true) return;
    if (!mounted) return;
    // Captured BEFORE the await so no `BuildContext` is reached through an async
    // gap. The `mounted` check above covers the dialog await, so every context
    // access is immediately preceded by one with no await in between.
    final navigator = Navigator.of(context);
    await AuthService().signOut();
    if (!mounted) return;
    navigator.popUntil((r) => r.isFirst);
  }

  /// ⚠️ THE OPAQUE CARD IS REQUIRED, NOT COSMETIC. M3 takes `AlertDialog`'s
  /// default background from `surfaceContainerHigh`, which is 15% alpha in the
  /// wallpaper theme — an unfixed dialog renders as text over the dimmed screen
  /// with no card at all. Same idiom as the two terminal dialogs and the
  /// wallpaper dropdown.
  Future<bool?> _confirmLogout() {
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    return showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Log out?',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        content: const Text("You'll need to sign in again."),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFD32F2F),
            ),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
  }

  /// Persists [updated], THEN reflects it.
  ///
  /// ⛔ THE STORE LEADS AND THE UI FOLLOWS — Splendid's order, and it is the one
  /// that cannot leave a toggle showing a value that was never written. The
  /// screen is therefore momentarily behind the player's tap rather than
  /// momentarily ahead of storage.
  ///
  /// ⚠️ [GameSettingsStore.save] WRITES ALL FIVE KEYS, not the one that changed.
  /// That is its shape rather than an inefficiency here: `copyWith` hands it a
  /// complete `GameSettings` either way, and a per-field write path would be a
  /// second way to reach storage.
  ///
  /// ⭐ NO INVALIDATION WIRING ANYWHERE, and that is what makes a write from
  /// this screen take effect: `GameSettingsStore` is stateless and
  /// construct-and-discard, so `SelectionScreen._onPlay`'s own `load()` on the
  /// next Play tap reads what was last saved.
  Future<void> _update(GameSettings updated) async {
    await GameSettingsStore().save(updated);
    if (mounted) setState(() => _settings = updated);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = _settings;
    // ⛔ ONE `Scaffold`, BRANCHING AT THE BODY RATHER THAN TWO BRANCHING AT THE
    // ROOT. The chrome — bar, background, insets — is identical either side of
    // the load, so expressing it once is what stops the two from drifting, and
    // it is what keeps the bar from appearing a frame late.
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: _appBar(context, cs),
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: s == null
                ? const Center(child: CircularProgressIndicator())
                : _list(s, cs),
          ),
        ),
      ),
    );
  }

  Widget _list(GameSettings s, ColorScheme cs) => ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          // ── APPEARANCE ────────────────────────────────────────────────────
          //
          // ⛔ BOTH ROWS WRITE TWICE, AND BOTH WRITES ARE REQUIRED. `_update`
          // persists so the choice survives a relaunch; the notifier assignment
          // applies it to the LIVE app, which nothing else would do — the
          // restore that reads the store runs once, before `runApp`.
          //
          // ⚠️ A DIRECT NOTIFIER WRITE, DELIBERATELY UNLIKE SPLENDID, which
          // calls back up through `onThemeModeChanged` / `onWallpaperChanged`.
          // Its notifiers are private to `main.dart`; Killer's are public and
          // live beside the layers they drive, and `app_theme.dart`'s own
          // declaration records that as a deliberate reversal. Porting the
          // callback would re-introduce the asymmetry that reversal removed.
          const _SectionHeader('APPEARANCE'),
          _SwitchTile(
            label: 'Dark Mode',
            subtitle: 'Use a dark color theme',
            value: s.darkMode,
            onChanged: (v) {
              _update(s.copyWith(darkMode: v));
              themeModeNotifier.value = v ? ThemeMode.dark : ThemeMode.light;
            },
          ),
          const SizedBox(height: 24),
          // ── WALLPAPER ─────────────────────────────────────────────────────
          //
          // ⚠️ FED `AppWallpaper.values`, SO `none` IS A CELL RATHER THAN AN
          // ABSENCE — it is how a player turns the wallpaper OFF, and a grid
          // that omitted it would be one-way.
          const _SectionHeader('WALLPAPER'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _WallpaperGrid(
              wallpapers: AppWallpaper.values,
              current: AppWallpaper.fromStorageKey(s.wallpaper),
              onSelect: (w) {
                _update(s.copyWith(wallpaper: w.storageKey));
                appWallpaperNotifier.value = w;
              },
            ),
          ),
          const SizedBox(height: 24),
          const _SectionHeader('GAMEPLAY'),
          // ⚠️ NO `_Divider` BETWEEN THE TWO DROPDOWNS — Splendid's order
          // exactly. The dividers separate the switches; the budget pair reads
          // as one block.
          _BudgetDropdown(
            label: 'Number of hints',
            value: s.hintBudget,
            onChanged: (v) => _update(s.copyWith(hintBudget: v)),
          ),
          _BudgetDropdown(
            label: 'Number of mistakes allowed',
            value: s.mistakeLimit,
            onChanged: (v) => _update(s.copyWith(mistakeLimit: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Error highlighting',
            subtitle: 'Show conflicting digits in red',
            value: s.showErrors,
            onChanged: (v) => _update(s.copyWith(showErrors: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Timer',
            subtitle: 'Show elapsed time during play',
            value: s.timerVisible,
            onChanged: (v) => _update(s.copyWith(timerVisible: v)),
          ),
          _Divider(),
          _SwitchTile(
            label: 'Same-number highlighting',
            subtitle: 'Tint matching digits when a cell is selected',
            value: s.sameNumberHighlight,
            onChanged: (v) => _update(s.copyWith(sameNumberHighlight: v)),
          ),
          const SizedBox(height: 24),
          // ── ACCOUNT (A6) ──────────────────────────────────────────────────
          //
          // ⛔ NARROWER THAN THE PORT SOURCE'S, AND EVERY OMISSION IS A LATER
          // CHUNK RATHER THAN AN OVERSIGHT. Splendid's ACCOUNT section also
          // carries `Remove Ads` and `Restore Purchases` (both stub dialogs),
          // and a PRIVACY section holding `Manage consent`. All three are
          // monetisation and land with that chunk.
          //
          // ⚠️ ITS `CURRENT GAME > Reset current game` ROW IS STRUCTURALLY
          // INAPPLICABLE HERE, not merely skipped: that row is gated on
          // `onResetGame != null`, i.e. settings opened DURING a game. Killer's
          // settings is reachable only from `SelectionScreen`, because
          // `GameScreen` deliberately has no gear (it reads every setting at
          // construction, so a mid-game write could not reach the live board).
          //
          // ⏸ `Delete Account` IS DELIBERATELY ABSENT AND IS NOT FORGOTTEN. It
          // is held pending a product decision: Killer shares one Sarus account
          // with Splendid, so deleting it removes access to BOTH apps, and the
          // confirmation copy has to say so.
          const _SectionHeader('ACCOUNT'),
          // Hidden rather than shown as a placeholder when there is no email.
          // Unreachable today (email/password is the only provider), and a row
          // reading "Email: -" is worse than no row.
          if (_accountEmail != null && _accountEmail.isNotEmpty) ...[
            _InfoTile(label: 'Email', value: _accountEmail),
            _Divider(),
          ],
          _ActionTile(
            label: 'Log out',
            labelColor: const Color(0xFFD32F2F),
            onTap: _logout,
          ),
        ],
      );

  /// The transparent bar the body draws behind.
  ///
  /// ⛔ `backgroundColor: Colors.transparent` AND AN EXPLICIT
  /// `systemOverlayStyle` ARE ONE DECISION. A transparent bar with no style
  /// estimates its own from the background colour, and alpha is ignored — so
  /// `0x00000000` reads as black and Material asks for light glyphs over a
  /// white screen. That was the original bug in Splendid, and its
  /// `appOverlayStyle` is the single definition both apps route through.
  ///
  /// ⚠️ `darkBackgroundFor` IS NOT `brightness == dark`. A wallpaper is a dark
  /// photo under ANY theme, so a light-theme wallpaper user still needs light
  /// glyphs; the helper folds both in and the caller must not second-guess it.
  ///
  /// ⭐ RE-DERIVED ON EVERY BUILD, WHICH IS WHY IT CANNOT GO STALE HERE — the
  /// picker calls `setState`, so choosing a wallpaper re-runs this method in
  /// the same frame the background changes.
  PreferredSizeWidget _appBar(BuildContext context, ColorScheme cs) => AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: appOverlayStyle(
          darkBackground: darkBackgroundFor(context, appWallpaperNotifier.value),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Settings',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        centerTitle: true,
      );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: cs.onSurfaceVariant,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.label,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface,
                  ),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 14,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: cs.primary,
          ),
        ],
      ),
    );
  }
}

// Label-left / compact-dropdown-right row for the budget settings.
//
// ⛔ NO `enabled` FIELD — see the `inGame` note in this file's header. Splendid
// takes one and greys the control via `onChanged: null`; with no in-game entry
// point there is nothing to disable, so the parameter goes rather than being
// passed a constant `true` at every call site.
//
// ⛔ `dropdownColor` IS LIVE, AND WITHOUT IT THE MENU IS SEE-THROUGH. Under an
// active wallpaper the theme's surfaces are DELIBERATELY TRANSLUCENT —
// `AppTheme.wallpaper` sets `surface` and both `surfaceContainer` roles at
// 0x26 alpha so a photo reads through a card — and a `DropdownButtonFormField`
// with no explicit colour paints its menu from exactly those. The result is a
// 15%-opaque popup over a busy photo. Splendid's opaque opt-out is the fix and
// is restored verbatim.
//
// ⚠️ THIS COMMENT REPLACES ONE THAT WAS TRUE WHEN WRITTEN AND IS NOW FALSE. It
// argued the branch was structurally unreachable because no JPG shipped and no
// surface could change the notifier. The appearance rung falsified all three:
// the JPGs ship, `pubspec.yaml` declares them, and the picker below this file's
// GAMEPLAY section writes `appWallpaperNotifier` directly.
class _BudgetDropdown extends StatelessWidget {
  const _BudgetDropdown({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    // ⛔ DERIVED FROM THE STORE'S RANGE, NEVER A `[3, 4, 5, 6]` LITERAL.
    // `GameSettings.minBudget`/`maxBudget` is the ONE definition of what a
    // budget may be, and its doc comment names Splendid's private
    // `_options` list as the duplication to avoid: that literal and the
    // repository's clamp are two statements of one range, free to disagree.
    // Deriving here means the dropdown cannot offer a value `load()` would
    // reject.
    final options = [
      for (var n = GameSettings.minBudget; n <= GameSettings.maxBudget; n++) n,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 88,
            child: DropdownButtonFormField<int>(
              // `initialValue`, not the deprecated `value` param.
              initialValue: value,
              dropdownColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                isDense: true,
              ),
              items: [
                for (final n in options)
                  DropdownMenuItem(value: n, child: Text('$n')),
              ],
              onChanged: (n) {
                if (n != null) onChanged(n);
              },
            ),
          ),
        ],
      ),
    );
  }
}

// The wallpaper picker — a manual grid, three across.
//
// COPY-CLEAN from Splendid's `_WallpaperGrid` / `_WallpaperThumbnail` (its
// app/lib/settings_screen.dart:883-997). Namespace edits only; the layout, the
// selected border weights and the check badge are its.
//
// ⚠️ A MANUAL `Column` OF `Row`s, NOT A `GridView`, AND THAT IS THE PORT
// SOURCE'S CHOICE KEPT: this sits inside a scrolling `ListView`, where a
// `GridView` needs `shrinkWrap` plus its own scroll physics to behave. The
// ragged last row is filled with `SizedBox.shrink()` so the surviving cells
// keep their width instead of stretching.
class _WallpaperGrid extends StatelessWidget {
  const _WallpaperGrid({
    required this.wallpapers,
    required this.current,
    required this.onSelect,
  });

  static const _perRow = 3;

  final List<AppWallpaper> wallpapers;
  final AppWallpaper current;
  final ValueChanged<AppWallpaper> onSelect;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < wallpapers.length; i += _perRow) {
      final chunk = wallpapers.skip(i).take(_perRow).toList();
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = 0; j < _perRow; j++) ...[
              if (j > 0) const SizedBox(width: 12),
              Expanded(
                child: j < chunk.length
                    ? _WallpaperThumbnail(
                        wallpaper: chunk[j],
                        selected: current == chunk[j],
                        onTap: () => onSelect(chunk[j]),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

class _WallpaperThumbnail extends StatelessWidget {
  const _WallpaperThumbnail({
    required this.wallpaper,
    required this.selected,
    required this.onTap,
  });

  final AppWallpaper wallpaper;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final asset = wallpaper.assetPath;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected ? cs.primary : cs.outline,
                  width: selected ? 3 : 1.5,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // ⚠️ `none` HAS NO ASSET AND RENDERS AN ICON. That is what
                  // makes turning the wallpaper off a tappable cell rather than
                  // a missing one.
                  asset != null
                      ? Image.asset(asset, fit: BoxFit.cover)
                      : Icon(
                          Icons.not_interested_rounded,
                          color: cs.onSurfaceVariant,
                        ),
                  if (selected)
                    Container(
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.all(4),
                      child: CircleAvatar(
                        radius: 10,
                        backgroundColor: cs.primary,
                        child: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: cs.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            wallpaper.displayName,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// A read-only label/value row: the label on the left, the value right-aligned
/// and ellipsised.
///
/// ⚠️ `Expanded` + `TextOverflow.ellipsis` ON THE VALUE, NOT THE LABEL. The
/// value is the unbounded one — an email can be arbitrarily long — and without
/// the ellipsis a long address overflows the row rather than truncating.
class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 18, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

/// A tappable row. [labelColor] marks it destructive.
///
/// ⭐ THE CHEVRON IS SUPPRESSED EXACTLY WHEN [labelColor] IS SET, AND THE
/// COUPLING IS DELIBERATE RATHER THAN INCIDENTAL. A chevron reads as
/// "navigates onward"; a destructive action does not navigate, it acts. So the
/// one flag that marks a row destructive is the same flag that removes the
/// affordance suggesting it is safe to explore. Ported as-is.
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.label,
    this.labelColor,
    required this.onTap,
  });

  final String label;
  final Color? labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                  color: labelColor ?? cs.onSurface,
                ),
              ),
            ),
            if (labelColor == null)
              Icon(Icons.chevron_right_rounded, color: cs.outline, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      indent: 16,
      endIndent: 16,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
    );
  }
}
