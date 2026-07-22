import 'dart:math';

import 'package:killer_engine/engine.dart';
// ⚠️ DELIBERATE src IMPORT. SolvedGridBuilder is NOT exported from
// engine.dart — it is the CLASSIC (cage-blind) half of the engine and must
// stay unreachable from the Killer uniqueness/grading paths (CLAUDE.md
// invariant #1). Reaching it requires naming src/ explicitly, which is the
// point: this import line is the only one in the repo that does so besides
// the generator's. See the file header of solved_grid_builder.dart for the
// four containment seams.
import 'package:killer_engine/src/solved_grid_builder.dart';
import 'package:test/test.dart';

const _builder = SolvedGridBuilder();

/// Every property below must hold for ANY box shape. Running the same group
/// against both sizes is what catches geometry that only works on one of them
/// — and 6x6 numbers here are DERIVED from the config (regionSum 21, digits
/// 1..6), never transferred from the 9x9 case.
void builderGroup(String label, GridConfig Function() make) {
  group('SolvedGridBuilder ($label)', () {
    late GridConfig cfg;
    setUp(() => cfg = make());

    // ── It builds a genuinely solved grid ────────────────────────────────

    test('produces a complete board — no empty cells', () {
      final board = _builder.build(cfg, Random(1));
      expect(board.isComplete, isTrue);
      expect(board.toCellList().contains(0), isFalse);
    });

    test('produces a CLASSICALLY valid board (isSolved)', () {
      final board = _builder.build(cfg, Random(2));
      expect(board.isSolved, isTrue);
    });

    test('every cell holds a digit in range', () {
      final board = _builder.build(cfg, Random(3));
      for (final v in board.toCellList()) {
        expect(cfg.digits.contains(v), isTrue, reason: 'value $v out of range');
      }
    });

    test('every region holds every digit exactly once', () {
      final board = _builder.build(cfg, Random(4));
      for (final region in cfg.regions()) {
        final seen = <int>{};
        for (final (r, c) in region) {
          seen.add(board.valueAt(r, c));
        }
        expect(seen.length, cfg.size, reason: 'region $region repeats a digit');
        expect(seen, cfg.digits.toSet());
      }
    });

    test('every region sums to config.regionSum', () {
      // The Rule-of-45 target, DERIVED: 45 on 9x9, 21 on 6x6. A solved grid
      // that fails this would break rungs 3 and 5 at their foundation.
      final board = _builder.build(cfg, Random(5));
      for (final region in cfg.regions()) {
        var total = 0;
        for (final (r, c) in region) {
          total += board.valueAt(r, c);
        }
        expect(total, cfg.regionSum, reason: 'region $region');
      }
    });

    test('the board carries the requested geometry', () {
      expect(_builder.build(cfg, Random(6)).config, cfg);
    });

    // ── Seeded determinism (CLAUDE.md invariant #6) ──────────────────────

    test('same seed produces the identical grid', () {
      final a = _builder.build(cfg, Random(42));
      final b = _builder.build(cfg, Random(42));
      expect(a.toCellList(), b.toCellList());
    });

    test('same seed reproduces across many draws, not just the first', () {
      // Guards against a builder that only consults the rng once (e.g. a
      // shuffled digit order at the root and fixed order below it) — that
      // would still pass the test above while collapsing the reachable grid
      // space the generator's maxSolvedGrids redraw depends on.
      for (final seed in [0, 1, 7, 99, 12345]) {
        expect(
          _builder.build(cfg, Random(seed)).toCellList(),
          _builder.build(cfg, Random(seed)).toCellList(),
          reason: 'seed $seed did not reproduce',
        );
      }
    });

    test('different seeds produce different grids', () {
      final grids = <String>{};
      for (var seed = 0; seed < 8; seed++) {
        grids.add(_builder.build(cfg, Random(seed)).toCellList().join(','));
      }
      // Distinctness, not "all 8 distinct": the assertion that matters is
      // that the seed actually steers the search, and this cannot go flaky.
      expect(grids.length, greaterThan(1));
    });

    // ── The shared-stream property the generator's loop rests on ─────────

    test('CONSUMES the rng stream rather than re-seeding it', () {
      // The generator threads ONE Random through solved-grid construction and
      // every cage-partition attempt (invariant #6). Its maxSolvedGrids
      // redraw calls build() a second time with that SAME object and must get
      // a DIFFERENT grid. A builder that internally re-seeded would hand back
      // the same grid forever and silently burn the whole attempt budget on
      // one solved grid.
      final rng = Random(11);
      final first = _builder.build(cfg, rng).toCellList();
      final second = _builder.build(cfg, rng).toCellList();
      expect(first, isNot(second));
    });

    test('advancing the shared stream is itself deterministic', () {
      // Attempt N of the generator's loop is only reproducible if the whole
      // sequence of draws is. Two runs of the same two-call sequence must
      // agree call-for-call.
      List<List<int>> twoDraws() {
        final rng = Random(11);
        return [
          _builder.build(cfg, rng).toCellList(),
          _builder.build(cfg, rng).toCellList(),
        ];
      }

      final a = twoDraws();
      final b = twoDraws();
      expect(a[0], b[0]);
      expect(a[1], b[1]);
    });

    test('does not mutate the caller — returns a fresh board each call', () {
      final rng = Random(13);
      final first = _builder.build(cfg, rng);
      final snapshot = first.toCellList();
      _builder.build(cfg, rng);
      expect(first.toCellList(), snapshot);
    });
  });
}

void main() {
  builderGroup('6x6', GridConfig.six);
  builderGroup('9x9', GridConfig.classic9);

  group('perf smoke (solved grid)', () {
    test('9x9 solved-grid construction is cheap', () {
      // Context for step 7's loop, which may build up to maxSolvedGrids grids
      // per request. If this is not negligible next to the uniqueness gate,
      // the generator's cost model is wrong. Printed deliberately — the
      // number is the deliverable, the bound is only a canary.
      const runs = 20;
      final watch = Stopwatch()..start();
      for (var seed = 0; seed < runs; seed++) {
        _builder.build(GridConfig.classic9(), Random(seed));
      }
      watch.stop();

      print('[perf] 9x9 solved grid: '
          '${(watch.elapsedMicroseconds / runs / 1000).toStringAsFixed(2)} ms '
          'per grid over $runs seeds');

      expect(watch.elapsed, lessThan(const Duration(seconds: 30)),
          reason: 'canary: solved-grid construction should not be slow');
    });
  });
}
