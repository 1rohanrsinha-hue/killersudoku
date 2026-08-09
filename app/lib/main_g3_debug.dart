// ⚠️ THIS FILE IS A THROWAWAY DEBUG ENTRYPOINT — not a product surface, and not
// main.dart. Run it manually:
//
//     flutter run -t lib/main_g3_debug.dart
//
// WHAT IT DOES: serves ONE real puzzle from the promoted pool (app/assets/pool/)
// and mounts GameScreen on it. This is the first time a served cage board
// reaches a screen on a device, and it is what unblocks invariant #7's
// on-device prototype — kLabelInsetRatio, the value-font ratio and the cage
// stroke/dash constants are all UNTUNED and settle together on the smallest
// target screen (CAGE_BOARD_DESIGN.md §2.4, §7.1 resolution 4), as does
// GAME_SCREEN_DESIGN.md §10 item 6's large-text-scale question.
//
// ⛔ NOT COVERED BY `flutter test`. Nothing pumps this file; a widget test would
// re-assert G3b's suite against a hand-built fixture and prove nothing about the
// pool. Its gates are `flutter analyze` and a manual launch.
//
// ⛔ REPLACED BY THE SELECTION SCREEN — that is this file's removal trigger. That
// screen owns choosing a (geometry, tier) and serving it; when it lands, DELETE
// this file rather than keeping it as a second way in.
//
// ⚠️ EACH LAUNCH SERVES A DIFFERENT PUZZLE, and a tuning session needs to know
// that. `serve` stamps the served id into SharedPreferences (2s-debounced), so
// the next launch gets the next UNSEEN puzzle. Good for the prototype — you want
// to see many cage shapes, box-spanning cages and long sum labels — but if you
// are A/B-ing a constant (tweak kLabelInsetRatio, relaunch, compare) YOU WILL
// NOT GET THE SAME BOARD BACK.
//
// ⏸ If you need the same board twice, that is a future launch-arg addition —
// re-serving a specific id THROUGH the loader. NOT built here, and ⛔ do NOT
// bypass the loader to hard-code a fixed puzzle: exercising the real serve path
// is the entire point of this harness.
//
// ⏸ IT DOES NOT SETTLE THE PoolLoader LIFETIME (§10 item 2). One loader, one
// serve, discarded when main() returns. A debug entrypoint constructing one
// loader for one puzzle says nothing about where a production loader lives or
// how long it survives; the measurement docs/STEP8_POOL_LOADER.md asks for is
// still unmade.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import 'app_theme.dart';
import 'pool/asset_pack_source.dart';
import 'pool/seen_state_store_prefs.dart';
import 'screens/game_screen.dart';

/// How long the whole pre-`runApp` prelude gets before it is called hung.
///
/// ⛔ A TIMEOUT AND A try/catch COVER DIFFERENT FAILURES, AND BOTH ARE REQUIRED.
/// `CLAUDE.md` states the rule for any pre-`runApp` sequence: every step must be
/// "individually failure-tolerant AND time-bounded, because an unbounded await
/// before runApp is the black-screen-before-first-frame hazard and a native call
/// that HANGS is not caught by a try/catch". The catch below turns a THROW into
/// a readable screen; only this turns a HANG into one.
///
/// 15s is far above any legitimate cold read — `serve` parses 20 pack files for
/// 9x9-medium, about 1 MB — and low enough that a wedged platform channel fails
/// visibly instead of showing black forever.
const Duration _preludeTimeout = Duration(seconds: 15);

Future<void> main() async {
  // Required before ANY of the work below: rootBundle (AssetPackSource) and
  // SharedPreferences (PrefsSeenStateStore) both need the binding up. There is
  // no in-repo precedent for this — main.dart does no async pre-runApp work.
  WidgetsFlutterBinding.ensureInitialized();

  // ⭐ HELD ONCE, PASSED TWICE. `ServedPuzzle` carries the id and the puzzle and
  // NOT the tier, and `KillerPuzzle` has no tier either — so the caller
  // re-supplies to `GameScreen` exactly what it handed to `serve`. Worth knowing
  // for the selection screen: the tier is CALLER-HELD, not round-tripped.
  //
  // ⛔ 9x9 medium is a SERVABLE pair — 20 packs, 4,140 puzzles in the shipped
  // manifest. `serve` throws StateError for a (geometry, tier) the manifest
  // lists no pack for, and `Difficulty` still carries `beginner` and `expert`
  // that this pool cannot serve. Do not "try" one of those here.
  const tier = Difficulty.medium;
  final config = GridConfig.classic9();

  // Updated before each await so a failure can name WHICH step died. The
  // difference between "the pool is broken" and "SharedPreferences is broken"
  // is the whole diagnostic value of this harness on a device.
  var step = 'load the seen-state store';

  try {
    final ready = await () async {
      final store = await PrefsSeenStateStore.load();
      final loader = PoolLoader(source: AssetPackSource(), seen: store);

      step = 'serve ${config.size}x${config.size} ${tier.name} from the pool';
      // ⚠️ EXHAUSTION IS NOT AN ERROR HERE, recorded so it is known rather than
      // discovered: when every id in a tier has been seen, `_select` falls
      // through to LRS and re-serves the least-recently-served puzzle. It never
      // throws and never returns null — CLAUDE.md's pool-exhaustion decision is
      // "NEVER a hard stop, NEVER a 'you've run out' state". At 4,140 puzzles
      // you will not reach it in a tuning session anyway.
      final served = await loader.serve(
        config: config,
        tier: tier,
        now: DateTime.now(),
      );

      step = 'extract the solution from ${served.id}';
      // ⭐ THIS IS THE NON-NULL SEAM (GAME_SCREEN_DESIGN.md §4.1(iii)), and the
      // harness is where it lives. `KillerPuzzle.solution` is nullable on the
      // type — the generator legitimately produces puzzles without one — while
      // `PoolLoader._decode` requires the record's `s` and throws rather than
      // serving a solution-less puzzle. The guarantee is real but the TYPE does
      // not carry it, so it is discharged once, here.
      //
      // ⛔ NOT a bare `!`. A debug harness should say WHICH invariant broke, not
      // die on an anonymous null check.
      final solution = served.puzzle.solution ??
          (throw StateError(
            'served puzzle ${served.id} has no solution — the loader guarantee '
            'was violated, which means a corrupt pack reached _decode',
          ));

      return (served: served, solution: solution);
    }()
        .timeout(_preludeTimeout);

    debugPrint(
      'G3c: served ${ready.served.id} — ${config.size}x${config.size} '
      '${tier.name}, ${ready.served.puzzle.cages.length} cages',
    );
    runApp(_HarnessApp(
      puzzle: ready.served.puzzle,
      solution: ready.solution,
      tier: tier,
    ));
  } catch (error, stack) {
    // ⛔ THE POINT OF CATCHING AT ALL: every line above runs BEFORE runApp, so
    // an uncaught throw means no first frame — a black screen, with the reason
    // only in a console that a profile-mode device may not have attached. That
    // defeats the one thing this harness exists to do.
    runApp(_HarnessErrorApp(step: step, error: error, stack: stack));
  }
}

/// The success path: the shipping theme, and G3b's screen on a real puzzle.
class _HarnessApp extends StatelessWidget {
  const _HarnessApp({
    required this.puzzle,
    required this.solution,
    required this.tier,
  });

  final KillerPuzzle puzzle;
  final Board solution;
  final Difficulty tier;

  @override
  Widget build(BuildContext context) => MaterialApp(
        // The banner sits over the top-right corner, and this harness exists to
        // judge layout at the edges. Off.
        debugShowCheckedModeBanner: false,
        // ⛔ `AppTheme.light`, NOT a bare MaterialApp default. The prototype is
        // judging the board AS IT WILL SHIP; a default ColorScheme would render
        // non-shipping colours and make every ink judgement worthless.
        // `GameScreen` reads Theme.of(context).colorScheme and `SudokuGrid`
        // resolves `GridColors` from Theme.brightness.
        theme: AppTheme.light,
        home: GameScreen(
          puzzle: puzzle,
          solution: solution,
          difficulty: tier,
        ),
      );
}

/// The failure path: WHAT broke and WHERE, legibly, on the device itself.
class _HarnessErrorApp extends StatelessWidget {
  const _HarnessErrorApp({
    required this.step,
    required this.error,
    required this.stack,
  });

  final String step;
  final Object error;
  final StackTrace stack;

  /// Enough trace to place the failure without the trace itself overflowing.
  static const int _framesShown = 15;

  @override
  Widget build(BuildContext context) {
    final timedOut = error is TimeoutException;
    final frames = '$stack'.split('\n').take(_framesShown).join('\n');
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // ⭐ THE SAME THEME AS THE SUCCESS PATH, deliberately: if this screen
      // rendered on a bare default, a THEME failure would look like a POOL
      // failure and send the next hour in the wrong direction.
      theme: AppTheme.light,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              children: [
                const Text(
                  'G3c harness failed',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  timedOut
                      ? 'Timed out after ${_preludeTimeout.inSeconds}s trying to '
                          '$step. A hang, not a throw — check the platform '
                          'channel or the asset bundle.'
                      : 'Failed while trying to $step.',
                  style: const TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 16),
                // ⭐ SELECTABLE, because you cannot copy from a device console
                // and the asset key inside a PackNotFoundException IS the
                // diagnosis.
                SelectableText(
                  '$error',
                  style: const TextStyle(
                    fontSize: 14,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 16),
                SelectableText(
                  frames,
                  style: const TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
