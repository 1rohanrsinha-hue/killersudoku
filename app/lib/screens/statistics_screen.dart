// The statistics screen — what the player has done, per geometry and tier.
//
// COPY-ADAPTED from Splendid's `StatisticsScreen` (its app/lib/stats_screen.dart)
// under `TRANSFER_MANIFEST.md`'s copy-clean mechanism for the presentation, and
// designed in docs/STATS_SCREEN_DESIGN.md §3.
//
// ⛔ ITS ROWS ARE DERIVED, WHICH IS THIS SCREEN'S ONE DEPARTURE FROM THE PORT
// SOURCE. Splendid hardcodes five tiers for 9x9 and four for 6x6 inside its
// repository and again inside this screen; Killer reads them from
// `PoolLoader.availableBuckets()`. `AVAILABLE_BUCKETS_DESIGN.md` §8's no-drift
// rule governs: a hardcoded tier list here would be a second definition of what
// the pool holds, free to drift from the pool itself.
//
// ⛔ NOTHING NAVIGATES HERE YET. The entry point is its own commit; this one
// ships the screen unreachable so the derivation and the table are reviewable
// without a header change in the diff.
//
// ⚠️ THE LOADER IS A REQUIRED PARAMETER, NOT AN OPTIONAL TEST SEAM — unlike
// `SelectionScreen`, whose `@visibleForTesting` loader exists because it BUILDS
// one in production. This screen never builds one: it is pushed from a surface
// that already holds the single app-lifetime loader, which is
// `SELECTION_SCREEN_DESIGN.md` §3's one-loader decision reaching its second
// consumer rather than being re-opened.

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import '../app_background.dart';
import '../difficulty_label.dart';
import '../auth/user_scope.dart';
import '../stats/stats_store.dart';

/// One tier's line in a section.
typedef _Row = ({Difficulty tier, StatsRecord record});

/// One geometry's block: the geometry, and its tiers in display order.
typedef _Section = ({GridConfig config, List<_Row> rows});

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key, required this.loader, this.userScope});

  /// The account whose statistics to show. **Tests only** — production passes
  /// nothing and the scope resolves through `currentUserScope()`.
  ///
  /// ⭐ IT EXTENDS THE [loader] SEAM RATHER THAN INVENTING AN IDIOM: same
  /// optional-nullable shape, same "supplied means test, null means production"
  /// rule. ⛔ OPTIONAL, NOT REQUIRED, and that is load-bearing — a required
  /// parameter would force edits at construction sites that never mount and so
  /// never resolve a scope at all.
  final String? userScope;

  /// The app's single [PoolLoader], handed in by the surface that holds it.
  ///
  /// ⭐ IT ANSWERS `availableBuckets()` FROM AN ALREADY-PARSED MANIFEST, so the
  /// second call this screen makes is very nearly free —
  /// `SELECTION_SCREEN_DESIGN.md` §1's M2 measured it at 0.9 ms opening ZERO
  /// packs on a physical device. ⚠️ Android is measured-owed, its §1.3.
  final PoolLoader loader;

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  /// ⛔ `late final`, RESOLVED ONCE IN `initState` AND NEVER IN `build` —
  /// Splendid's own shape. A future created in `build` is recreated on every
  /// rebuild, so the `FutureBuilder` would restart its load each time and the
  /// table would flash back to its loading branch.
  late final Future<List<_Section>> _future;

  /// The account this screen's reads are scoped to.
  ///
  /// ⛔ RESOLVED IN `initState`, BEFORE THE LOAD IS KICKED OFF, AND HELD. It is
  /// deliberately NOT a getter re-evaluated per call, which is the shape the
  /// port source uses. Two reasons, both specific:
  ///
  ///   OBSERVABILITY  a scope that cannot be resolved must fail LOUDLY. Resolved
  ///                  here it throws synchronously out of `initState` and
  ///                  `pumpWidget` rethrows it; resolved inside the async load
  ///                  it would be swallowed by whatever catches there, and the
  ///                  suite would stay green while the screen rendered an error.
  ///   CORRECTNESS    signing out does not unmount screens pushed above the
  ///                  gate for the 400ms of its crossfade, and `currentUser` is
  ///                  already null in that window. A re-evaluated getter would
  ///                  return `kGuestScope` mid-session and silently read the
  ///                  wrong account's data.
  late final String _scope;

  @override
  void initState() {
    super.initState();
    // ⛔ FIRST, AND BEFORE `_load()`. See [_scope].
    _scope = widget.userScope ?? currentUserScope();
    _future = _load();
  }

  /// Resolves what the pool can serve, then reads one record per bucket.
  ///
  /// ⛔ THE SORTING HAPPENS HERE, NOT IN `build`, so the table renders what it
  /// is handed. Both rules are RESTATED from `SELECTION_SCREEN_DESIGN.md` §5.1
  /// rather than re-invented: geometries ascend on `size`, tiers order on
  /// `Difficulty.index`. **Two screens now derive lists from the same Map, and a
  /// second ordering rule would be exactly the drift the derivation exists to
  /// prevent.** `Set<Difficulty>` is unordered because the manifest's entry
  /// order is a build artifact, so the sort is the caller's job at both sites.
  ///
  /// ⚠️ READING `config.size` FOR THE STORE KEY IS NOT THE `int` GRID SIZE
  /// `SELECTION_SCREEN_DESIGN.md` §4.1 FORBIDS. That rule bans CONSTRUCTING
  /// geometry from an int — the `size == 9 ? classic9() : six()` shape invariant
  /// #4 exists to keep out of widget code. Reading a resolved `GridConfig`'s own
  /// `size` constructs nothing. Stated so it is not "corrected" into something
  /// worse.
  Future<List<_Section>> _load() async {
    final buckets = await widget.loader.availableBuckets();

    final configs = buckets.keys.toList()
      ..sort((a, b) => a.size.compareTo(b.size));

    final sections = <_Section>[];
    for (final config in configs) {
      final tiers = buckets[config]!.toList()
        ..sort((a, b) => a.index.compareTo(b.index));

      final rows = <_Row>[];
      for (final tier in tiers) {
        rows.add(
          (tier: tier, record: await StatsStore(_scope).read(config.size, tier)),
        );
      }
      sections.add((config: config, rows: rows));
    }
    return sections;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    // ⛔ ONE `Scaffold`, BRANCHING AT THE BODY — `settings_screen.dart`'s
    // decision, adopted for its stated reason: the chrome is identical either
    // side of the load, so expressing it once is what stops the two from
    // drifting and what keeps the bar from arriving a frame late.
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: _appBar(context, cs),
      body: AppBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.only(top: kToolbarHeight),
            child: FutureBuilder<List<_Section>>(
              future: _future,
              builder: (context, snapshot) {
                // ⚠️ THE PRE-RESOLVE BRANCH IS REACHABLE AND IS TESTED, even
                // though M2 puts the resolve at sub-frame: a pumped-but-unsettled
                // frame lands here, and a branch that rendered wrongly would be a
                // crash rather than a cosmetic flash.
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return _table(snapshot.data!, cs);
              },
            ),
          ),
        ),
      ),
    );
  }

  /// ⚠️ THE OVERLAY STYLE IS EXPLICIT, AND THAT IS AN OBLIGATION RATHER THAN A
  /// FLOURISH. A transparent `AppBar` with no style derives one from its own
  /// background and gets it backwards; this region paints above
  /// `AppBackground`'s, so it is the one that decides.
  /// `appOverlayStyle` is the single definition every screen here routes
  /// through, and `darkBackgroundFor` is NOT `brightness == dark` — a wallpaper
  /// is a dark backdrop whatever the theme says.
  PreferredSizeWidget _appBar(BuildContext context, ColorScheme cs) => AppBar(
        backgroundColor: Colors.transparent,
        systemOverlayStyle: appOverlayStyle(
          darkBackground: darkBackgroundFor(context, appWallpaperNotifier.value),
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          color: cs.onSurface,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Statistics',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        centerTitle: true,
      );

  /// ⚠️ THE SIX SHIPPED BUCKETS RENDER NO BEGINNER AND NO EXPERT ROW, and that
  /// is correct rather than a gap: the pool lists no packs for either, so
  /// neither is a key in the Map, so neither becomes a row. ⛔ **It is also a
  /// real difference from the port source's output**, which always drew nine.
  Widget _table(List<_Section> sections, ColorScheme cs) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, section) in sections.indexed) ...[
              if (index > 0) const SizedBox(height: 28),
              _GridSection(section: section),
            ],
          ],
        ),
      );
}

/// One geometry's table.
///
/// ⛔ IT TAKES ALREADY-RESOLVED, ALREADY-SORTED ROWS — the one place the port is
/// NOT copy-clean. Splendid's equivalent takes a hardcoded difficulty list plus
/// a `Map<(int, Difficulty), StatsRecord>` and does its own lookup; here the
/// derivation happened upstream, in `_load`, because the tier list comes from
/// the pool rather than from a literal. **The presentation below is copy-clean;
/// only the data-in changed.**
class _GridSection extends StatelessWidget {
  const _GridSection({required this.section});

  final _Section section;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${section.config.size}×${section.config.size}',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: cs.onSurfaceVariant,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: cs.outline, width: 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              const _TableHeader(),
              for (final (index, row) in section.rows.indexed) ...[
                if (index > 0)
                  Divider(height: 1, color: cs.surfaceContainerHigh),
                _TableRow(row: row),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              'Difficulty',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          const _HeaderCell('Played'),
          const _HeaderCell('Success'),
          const _HeaderCell('Best Time'),
        ],
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      flex: 2,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _TableRow extends StatelessWidget {
  const _TableRow({required this.row});

  final _Row row;

  /// ⭐ THE HELPER THIS COMMENT ASKED FOR NOW EXISTS, AND THIS DELEGATES TO IT.
  /// It read: *"⚠️ A THIRD CAPITALISATION SITE, NAMED RATHER THAN EXTRACTED.
  /// `selection_controls.dart`'s difficulty chip does the same thing. Two sites
  /// do not earn a shared helper; naming it beats letting a third accumulate
  /// silently."* P2's Resume button was that third site, so the rule moved to
  /// `difficulty_label.dart` on the condition this comment itself set.
  ///
  /// ⚠️ THE GETTER STAYS rather than the call site reading `row.tier.label`
  /// directly — it names what the string is FOR in this table, and the row
  /// builder below reads better for it.
  String get _difficultyLabel => row.tier.label;

  /// ⛔ NULL AND ZERO BOTH RENDER, AND THEY RENDER DIFFERENTLY — this is P1's
  /// E14 at the display layer, the half ST1 could not reach. `successPercent` is
  /// null only when NOTHING was started, which is "never played"; a real 0 means
  /// "played and never finished". Collapsing them would show a discouraging 0%
  /// on a tier the player has not touched.
  String get _successLabel {
    final pct = row.record.successPercent;
    if (pct == null) return '—';
    return '${pct.round()}%';
  }

  /// ⚠️ A SECOND `mm:ss` FORMATTER, NAMED RATHER THAN EXTRACTED.
  /// `game_screen.dart` formats a `Duration`; this formats whole seconds off a
  /// stored record. Same reasoning as [_difficultyLabel].
  String get _bestTimeLabel {
    final secs = row.record.bestTimeSecs;
    if (secs == null) return '—';
    final m = secs ~/ 60;
    final s = secs % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasActivity = row.record.gamesStarted > 0;
    final textColor = hasActivity ? cs.onSurface : cs.outline;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              _difficultyLabel,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              hasActivity ? '${row.record.gamesStarted}' : '—',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _successLabel,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              _bestTimeLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: row.record.bestTimeSecs != null
                    ? cs.primary
                    : textColor,
                fontWeight: row.record.bestTimeSecs != null
                    ? FontWeight.w600
                    : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
