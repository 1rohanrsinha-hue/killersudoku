// ⚠️ THIS FILE IS A THROWAWAY MEASUREMENT INSTRUMENT — not a product surface,
// not main.dart, and not a test. Run it by hand:
//
//     flutter run --profile -t lib/main_measure.dart --dart-define=MEASURE=buckets
//     flutter run --profile -t lib/main_measure.dart --dart-define=MEASURE=hard6
//     flutter run --profile -t lib/main_measure.dart --dart-define=MEASURE=easy9
//     flutter run --profile -t lib/main_measure.dart --dart-define=MEASURE=all
//
// WHAT IT ANSWERS: `docs/STEP8_POOL_LOADER.md` says of the lazy per-tier id
// index — "6x6-hard spans 81 packs for 4,038 records, so building that tier's
// id list lazily means opening 81 asset files. MEASURE BEFORE OPTIMISING." That
// measurement was never taken — the debug harness that preceded this file said so
// in as many words and explicitly declined to settle it. This is the measurement.
//
// It is the PREREQUISITE to the selection screen's design, because the async
// serve->mount seam has to cover a different set of cases depending on whether a
// cold serve costs 20 ms or 2 s, and nobody knows which.
//
// ⛔ DELETION TRIGGER: the selection-screen design doc landing with these numbers
// recorded in it. This file is committed — rather than run and thrown away — for
// the reason `pg4_order_probe.dart` was: an instrument whose result a committed
// doc cites belongs in the repo, where it can be re-run and checked, not only as
// prose in the doc that is free to drift from it. Once the design has cited it,
// DELETE it rather than keeping a fourth entrypoint alive.
//
// ⛔ PROFILE MODE IS NOT A PREFERENCE. Every number here is dominated by
// `jsonDecode` plus Dart-side list/map construction — exactly the work debug-mode
// JIT penalises hardest, by a factor that cannot be backed out afterwards. A
// debug measurement of this path is worse than none, because it looks like data.
// Profile is AOT and shares the release code path. (It is also the only mode that
// runs on a physical iOS device at all — CLAUDE.md's iOS-26 JIT-crash rule.)
//
// ⛔ THREE CACHES SIT BETWEEN THIS CODE AND THE DISK, AND EACH NEEDS ITS OWN
// HANDLE. Getting one of them wrong produces a confident warm number wearing a
// cold label, which is the only way this instrument can lie:
//
//   1. `PoolLoader._packEntries` / `_indexes` — per loader instance. Handled by
//      constructing a FRESH `PoolLoader` for every cold sample.
//   2. `CachingAssetBundle._stringCache` inside `rootBundle` — PROCESS-WIDE and
//      not clearable through any public API. Handled by handing each cold sample
//      its own `PlatformAssetBundle()`, whose cache starts empty.
//      ⚠️ THIS ISOLATES THE DART-SIDE CACHE ONLY.
//   3. The OS page cache — per install, per boot. ⛔ NOT DEFEATABLE FROM DART.
//      Handled by PROTOCOL, not by code: the FIRST launch of a mode after
//      `flutter run` reinstalls is install-cold; later launches are page-warm.
//      BOTH numbers are real and both ship — install-cold is what a new player
//      pays once, page-warm is what a returning player pays every time.
//
// ⛔ ONE PROCESS THEREFORE CANNOT HONESTLY PRODUCE EVERY COLD NUMBER, WHICH IS
// WHY THE MODES EXIST. Each single-tier mode measures ITS cold target first,
// before anything else has touched the bundle. `all` runs the whole sequence for
// DECOMPOSITION ONLY and labels everything after the first sample `page-warm` —
// ⛔ never quote an `all` number as cold.
//
// ⚠️ IT IS READ-ONLY AGAINST THE POOL AND NOT AGAINST THE DEVICE. `serve` stamps
// the served id into SharedPreferences (2 s debounced) BY DESIGN, and measuring a
// faked path would measure nothing — so each launch mutates the debug app's
// seen-state. Blast radius is that store, which a reinstall resets. `flush()` is
// deliberately NOT called: it would add unmeasured work at the tail.
//
// ⚠️ EACH LAUNCH SERVES A DIFFERENT PUZZLE (next-unseen), so a repeat run times
// A cold index build rather than the same one twice. Index cost is per-TIER, not
// per-puzzle, so this does not confound the numbers — but it is why every sample
// prints the id it served.
//
// ⛔ WHAT IT DOES NOT MEASURE: the screen. No widget builds, no navigation, no
// frame timing. This is the loader's I/O and parse cost and nothing else. That is
// the hinge the design bends on; it is NOT the same claim as "the tap feels
// fast".
//
// ⛔ IT CONSTRUCTS ONLY PUBLIC API and holds no design decisions. Nothing here is
// a preview of the selection screen.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformAssetBundle;
import 'package:killer_engine/engine.dart';

import 'app_theme.dart';
import 'pool/asset_pack_source.dart';
import 'pool/seen_state_store_prefs.dart';

/// Which sequence this launch runs. ⛔ NO SILENT DEFAULT ON A TYPO: an
/// unrecognised value fails loud on screen rather than quietly running `all` and
/// producing page-warm numbers under a cold label.
const String _mode = String.fromEnvironment('MEASURE', defaultValue: 'all');

const _kModes = <String>['buckets', 'hard6', 'easy9', 'all'];

/// How long the whole run gets before it is called hung.
///
/// Generous on purpose. A timeout here would TRUNCATE the very thing being
/// measured, so it is set far above any plausible cold index build: if 81 asset
/// reads genuinely take a minute, that IS the finding and it should surface as a
/// number, not as a timeout. This only catches a wedged platform channel.
const Duration _runTimeout = Duration(seconds: 60);

/// One timed call.
class _Sample {
  const _Sample({
    required this.label,
    required this.micros,
    required this.detail,
    this.pageWarm = false,
  });

  final String label;
  final int micros;
  final String detail;

  /// True when an earlier sample in THIS process already read pool assets, so
  /// the OS page cache is warm. ⛔ Such a sample is decomposition evidence only.
  final bool pageWarm;

  String get ms => (micros / 1000).toStringAsFixed(1);

  @override
  String toString() =>
      '${pageWarm ? '[page-warm] ' : '[cold]      '}$label — $ms ms  ($detail)';
}

/// Counts what the loader ACTUALLY read, so the run reports its own inputs
/// instead of trusting a doc's table.
///
/// ⭐ A COUNTING DECORATOR RATHER THAN A SECOND MANIFEST PARSER. Reporting
/// "records in this tier" would mean parsing the manifest here, which is the
/// second-parser defect `docs/AVAILABLE_BUCKETS_DESIGN.md` §0 rejects — so this
/// reports PACKS OPENED and BYTES READ, both of which are observable at the seam
/// without understanding a single field.
class _CountingSource implements PackSource {
  _CountingSource(this._inner);

  final PackSource _inner;

  int manifestReads = 0;
  int packReads = 0;
  int bytesRead = 0;

  @override
  Future<String> readManifest() async {
    manifestReads++;
    final text = await _inner.readManifest();
    bytesRead += text.length;
    return text;
  }

  @override
  Future<String> readPack(String file) async {
    packReads++;
    final text = await _inner.readPack(file);
    bytesRead += text.length;
    return text;
  }

  String get tally =>
      '$packReads packs, $manifestReads manifest, '
      '${(bytesRead / 1024).toStringAsFixed(0)} KiB';
}

/// A fresh source over a FRESH bundle — cache handle (2) in the header.
_CountingSource _coldSource() =>
    _CountingSource(AssetPackSource(bundle: PlatformAssetBundle()));

Future<void> main() async {
  // Required before anything below: `rootBundle`/`PlatformAssetBundle`
  // (AssetPackSource) and SharedPreferences (PrefsSeenStateStore) both need the
  // binding up.
  WidgetsFlutterBinding.ensureInitialized();

  if (!_kModes.contains(_mode)) {
    runApp(_ResultApp(
      title: 'unknown MEASURE mode',
      lines: [
        'MEASURE="$_mode" is not one of: ${_kModes.join(', ')}.',
        '',
        'Re-run with e.g. --dart-define=MEASURE=hard6',
      ],
    ));
    return;
  }

  var step = 'load the seen-state store';
  try {
    final samples = await _run((s) => step = s).timeout(_runTimeout);
    final lines = <String>[
      'MEASURE=$_mode',
      '',
      for (final s in samples) s.toString(),
      '',
      if (_mode == 'all')
        '⛔ every sample after the first is PAGE-WARM — decomposition only, '
            'never quote as cold.',
      '⚠️ install-cold vs page-warm is decided by the LAUNCH, not by this '
          'output: the first launch after `flutter run` reinstalls is '
          'install-cold.',
    ];
    for (final line in lines) {
      debugPrint(line);
    }
    runApp(_ResultApp(title: 'pool loader — MEASURE=$_mode', lines: lines));
  } catch (error, stack) {
    // Everything above runs before runApp, so an uncaught throw means no first
    // frame — a black screen with the reason only in a console a profile-mode
    // device may not have attached.
    runApp(_ResultApp(
      title: 'measurement failed',
      lines: [
        error is TimeoutException
            ? 'Timed out after ${_runTimeout.inSeconds}s trying to $step. '
                'A hang, not a throw — check the platform channel or the '
                'asset bundle.'
            : 'Failed while trying to $step.',
        '',
        '$error',
        '',
        '$stack'.split('\n').take(15).join('\n'),
      ],
    ));
  }
}

/// Runs the sequence for [_mode]. [onStep] names the step in flight so a failure
/// can say WHICH one died.
Future<List<_Sample>> _run(void Function(String) onStep) async {
  final out = <_Sample>[];

  // ── M1 — the store, always first and always cold. It touches no pool asset,
  // so it cannot warm anything the samples below measure; it is timed only so
  // that its cost is visibly SEPARATE from theirs rather than folded in.
  onStep('load the seen-state store');
  final storeWatch = Stopwatch()..start();
  final store = await PrefsSeenStateStore.load();
  storeWatch.stop();
  out.add(_Sample(
    label: 'M1 PrefsSeenStateStore.load()',
    micros: storeWatch.elapsedMicroseconds,
    detail: 'no pool assets touched',
  ));

  // From here on, any sample after the first pool read is page-warm.
  var poolTouched = false;

  Future<void> buckets(String label) async {
    onStep('resolve availableBuckets() ($label)');
    final source = _coldSource();
    final loader = PoolLoader(source: source, seen: store);
    final watch = Stopwatch()..start();
    final result = await loader.availableBuckets();
    watch.stop();
    out.add(_Sample(
      label: label,
      micros: watch.elapsedMicroseconds,
      detail: '${_describe(result)} · ${source.tally}',
      pageWarm: poolTouched,
    ));
    poolTouched = true;
  }

  // Serves once on a fresh loader (the cold index build), and — when [andMemo]
  // — a second time on the SAME loader.
  //
  // ⭐ THE SUBTRACTION IS THE WHOLE POINT: cold minus memo is what a LONG-LIVED
  // loader buys over a per-tap one, in milliseconds. That is the open lifetime
  // question, answered by arithmetic rather than by argument.
  Future<void> serve(
    String label,
    GridConfig config,
    Difficulty tier, {
    bool andMemo = false,
  }) async {
    onStep('serve ${config.size}x${config.size} ${tier.name}');
    final source = _coldSource();
    final loader = PoolLoader(source: source, seen: store);

    final watch = Stopwatch()..start();
    final first = await loader.serve(
      config: config,
      tier: tier,
      now: DateTime.now(),
    );
    watch.stop();
    out.add(_Sample(
      label: '$label (cold index build)',
      micros: watch.elapsedMicroseconds,
      detail: '${first.id} · ${source.tally}',
      pageWarm: poolTouched,
    ));
    poolTouched = true;

    if (!andMemo) return;

    final before = source.packReads;
    final memoWatch = Stopwatch()..start();
    final second = await loader.serve(
      config: config,
      tier: tier,
      now: DateTime.now(),
    );
    memoWatch.stop();
    out.add(_Sample(
      label: '$label (2nd serve, same loader — memoised)',
      micros: memoWatch.elapsedMicroseconds,
      detail: '${second.id} · ${source.packReads - before} further packs opened',
      pageWarm: true,
    ));
  }

  switch (_mode) {
    case 'buckets':
      await buckets('M2 availableBuckets()');
    case 'hard6':
      await serve('M3 serve 6x6 hard', GridConfig.six(), Difficulty.hard,
          andMemo: true);
    case 'easy9':
      await serve('M4 serve 9x9 easy', GridConfig.classic9(), Difficulty.easy);
    case 'all':
      await buckets('M2 availableBuckets()');
      await serve('M3 serve 6x6 hard', GridConfig.six(), Difficulty.hard,
          andMemo: true);
      await serve('M4 serve 9x9 easy', GridConfig.classic9(), Difficulty.easy);
      await buckets('M6 availableBuckets() after serving');
  }

  return out;
}

/// Renders the derived buckets in a deterministic order, so two runs are
/// diffable. ⛔ Sorted for OUTPUT only — `Set<Difficulty>` is unordered by design
/// (`AVAILABLE_BUCKETS_DESIGN.md` §1.3) and this does not imply otherwise.
String _describe(Map<GridConfig, Set<Difficulty>> buckets) {
  final keys = buckets.keys.toList()
    ..sort((a, b) => a.size.compareTo(b.size));
  return keys.map((c) {
    final tiers = buckets[c]!.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return '${c.size}x${c.size}:{${tiers.map((t) => t.name).join(',')}}';
  }).join(' ');
}

/// The one surface: the numbers, selectable, on the device itself.
///
/// ⭐ SELECTABLE IS NOT DECORATION. You cannot copy from a device console, and on
/// a profile-mode physical device there may be no console attached at all — the
/// same reason `SelectionScreen`'s mount-failure surface works this way.
class _ResultApp extends StatelessWidget {
  const _ResultApp({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: ListView(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    lines.join('\n'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
