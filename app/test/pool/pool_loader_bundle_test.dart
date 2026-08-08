import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/pool/asset_pack_source.dart';
import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE LOADER, END TO END, THROUGH THE REAL ASSET BUNDLE — G1.
//
// GAME_SCREEN_DESIGN.md §9.2's real-bundle case. Every other test of the `s`
// wiring lives in engine/test/pool_loader_test.dart group 10 and runs against
// a synthetic in-memory fixture; this is the only one that asserts the
// guarantee against the SHIPPED ARTIFACT.
//
// ⭐ WHY THAT DISTINCTION IS WORTH A SEPARATE FILE. The engine group proves the
// loader reads `s` correctly from a record THE TEST ITSELF BUILT — which is
// the right test for the parsing, and no test at all of whether the 388 packs
// committed at `e628b2e` actually carry the field the parser now requires. If
// they did not, the engine group would stay green and every serve on device
// would throw.
//
// ⛔ THIS IS A SEPARATE FILE FROM asset_pack_source_test.dart ON PURPOSE, and
// it must stay one. That file's subject is the path REBASE and the error
// contract, and its own real-bundle test is flagged in CLAUDE.md as the only
// thing standing between a one-line `app/pubspec.yaml` "tidy" and a pool that
// loads nothing. Crowding it with an unrelated subject makes it likelier that
// someone edits it for the wrong reason.
//
// ⚠️ WHAT THIS DOES NOT TEST: the pool's own correctness. That the solutions
// are unique, complete and element-wise right was established by PG4 check 2
// over the whole artifact (docs/pg4_result.md), and re-deriving a weaker
// version of it here would be a check that LOOKS like validation and is not.
// The subject here is the WIRING — that a real pack's real `s` reaches a
// served puzzle's `solution`.
//
// ⚠️ IF THIS CANNOT PASS UNDER `flutter test` on a future toolchain, the note
// at the head of asset_pack_source_test.dart applies verbatim: DO NOT delete
// it and DO NOT weaken it into a fake. Move the check on device and record
// here that it moved.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('REAL BUNDLE — a served puzzle carries its solution', () {
    // ⚠️ 6×6 MEDIUM IS CHOSEN FOR COST, NOT FOR COVERAGE, and nothing about
    // this bucket is special. `PoolLoader` builds a tier index by reading every
    // pack the manifest lists for that (geometry, tier) — and the listed counts
    // are 6×6 medium 8, 9×9 easy 11, 6×6 easy 19, 9×9 medium 20, 9×9 hard 48,
    // 6×6 hard 81. The cheapest bucket is 8 asset reads instead of 81, which is
    // the whole reason it is here. A future reader must NOT infer that medium
    // is the only tier whose records carry `s`.
    final config = GridConfig.six();

    test('serve() returns a puzzle whose solution came from the pack',
        () async {
      // NO injected source and NO fake bundle — AssetPackSource reads what the
      // pubspec actually bundled, exactly as it will on device.
      final loader = PoolLoader(
        source: AssetPackSource(),
        seen: InMemorySeenStateStore(),
      );

      final served = await loader.serve(
        config: config,
        tier: Difficulty.medium,
        now: DateTime.utc(2026, 8, 8),
      );

      expect(served.id, isNotEmpty, reason: 'the LRS key must be real');

      // ⛔ THE CHECK. Before G1 this was null on every serve — the loader read
      // `p` alone — and the screen's mistake channel, loss condition and hint
      // all read it. A null here is not a degraded game; it is a crash at the
      // first digit entered.
      final solution = served.puzzle.solution;
      expect(solution, isNotNull,
          reason: 'the loader did not populate the solution from `s`');
      expect(solution!.config, config);
      expect(solution.isComplete, isTrue,
          reason: 'a solution with an empty cell would make every entry '
              'in that cell a mistake');

      // ⭐ THE COMPANION ASSERTION, and it is not padding. "The solution is
      // complete" would pass just as happily if the loader had written the
      // solution into BOTH slots — which is the one corruption that turns the
      // whole board into an already-solved grid.
      expect(served.puzzle.board.isComplete, isFalse,
          reason: 'the served board is the puzzle, not the solution');
    });
  });
}
