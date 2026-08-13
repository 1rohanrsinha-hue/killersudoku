// The settings screen: the GAMEPLAY section, and nothing else.
//
// COPY-ADAPTED from Splendid's `SettingsScreen` / `_SettingsScreenState` (its
// app/lib/settings_screen.dart) per docs/TRANSFER_MANIFEST.md's copy-clean
// mechanism. The shape ports — a `ListView` of tiles, one `_update` per change,
// the null guard while the store answers — and the four tile widgets come over
// with it; the entity names and the excluded sections do not.
//
// ⛔ GAMEPLAY ONLY, AND EVERY OMISSION IS A DECISION RATHER THAN A STUB.
// Splendid's screen also carries APPEARANCE (dark mode), WALLPAPER, a
// "Sound & vibration" tile, CURRENT GAME, ACCOUNT and PRIVACY. Each is out for
// its own reason, and none of them is merely unwritten: `GameSettings` carries
// FIVE fields and no `darkMode`, `wallpaper` or `soundEnabled` — restoring
// appearance means an await before `runApp`, which `main.dart` records as the
// black-screen-before-first-frame hazard, and the wallpaper JPGs are not
// shipped at all — and Killer has no auth, no IAP and no UMP consent to hang
// the remaining sections off. ⚠️ A tile whose setting has no consumer is
// exactly the stub `GameSettings`' own header forbids.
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
// ⛔ AND NO `AppBackground`, SO NONE OF SPLENDID'S APPBAR MACHINERY PORTS.
// Its `extendBodyBehindAppBar: true`, `backgroundColor: Colors.transparent`,
// `systemOverlayStyle:` and the manual `Padding(top: kToolbarHeight)` are ONE
// mechanism, not four choices: they let a wallpaper draw behind a transparent
// bar and then put the list back below it. Killer ships no wallpaper JPGs and
// all three of its other screens refuse `AppBackground` for that reason, so
// this bar is plain and opaque. ⚠️ The cost is the same one those screens
// record: no system-bar overlay style. All four close together with the
// wallpaper assets.

import 'package:flutter/material.dart';

import '../settings/game_settings_store.dart';

/// The gameplay settings, editable between games.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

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

  @override
  void initState() {
    super.initState();
    GameSettingsStore().load().then((s) {
      if (mounted) setState(() => _settings = s);
    });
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
    if (s == null) {
      return Scaffold(
        appBar: _appBar(cs),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    return Scaffold(
      appBar: _appBar(cs),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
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
        ],
      ),
    );
  }

  /// The bar, defined ONCE so the two `Scaffold`s cannot disagree about it.
  ///
  /// ⚠️ The spinner branch carries it deliberately: a screen that grows its bar
  /// a frame later is a visible jump, and the title is knowable before the
  /// settings are.
  PreferredSizeWidget _appBar(ColorScheme cs) => AppBar(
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
// ⛔ NO `dropdownColor` — Splendid sets it to a dark constant when a wallpaper
// is active, for legibility against the photo. No wallpaper JPG ships in this
// repo and `appWallpaperNotifier` is seeded `none` with no surface to change
// it, so the branch is structurally unreachable here and the theme's own
// dropdown surface is correct.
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
