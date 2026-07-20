import 'grid_config.dart';

/// Layer 2 of the constraint model (SOLVER_DESIGN.md §1.2): the set of
/// digit-sets that could fill a cage, and the mask they induce.
///
/// ## Everything here is COMPUTED (invariant #2)
///
/// [enumerate] derives combinations from `config.digits` + cage size + target
/// at runtime. **There is no `sum → digits` lookup table anywhere in this
/// engine, and no memo cache either** — a `Map` keyed on `(size, target)`
/// would read exactly like the forbidden table under review, and buys nothing
/// measurable: a cage holds at most `config.size` cells, so the search space
/// is subsets of nine digits at worst.
///
/// The decisive evidence that this is computed rather than tabled is that the
/// SAME `(size, target)` gives DIFFERENT answers per grid size — two cells
/// summing to 11 is `{2,9} {3,8} {4,7} {5,6}` on 9x9 but only `{5,6}` on 6x6.
/// A table keyed on `(size, sum)` cannot produce both.
///
/// ## Survival — two checks, both cheap and sound (SOLVER_DESIGN.md §3)
///
/// * **PRESENCE** — every digit of the combination appears in *some* cage
///   cell's candidates. Without it, a combination could call for a digit the
///   cage can no longer supply anywhere.
/// * **PER-CELL** — every cage cell holds *some* digit of the combination.
///   Without it, a combination could survive even though one cell cannot
///   contribute to it at all.
///
/// They are complementary; neither implies the other. Note that **"a placed
/// cell's digit must appear in the combination" needs no separate rule**: a
/// placed cell has candidates `{v}`, so PER-CELL already forces `v` into every
/// survivor. The same holds for a cell merely narrowed to one candidate.
///
/// ## The feedback loop (SOLVER_DESIGN.md §1.3)
///
/// PER-CELL is what makes the cells→combinations direction bite. A two-cell
/// cage summing to 9 admits `{1,8}`; if one cell loses 1 and 8 while the other
/// keeps them, the UNION still holds both, so PRESENCE alone would keep the
/// combination alive and the mask would never shrink. PER-CELL kills it at
/// once, the mask contracts, and that pushes back on the other cell.
///
/// ## Deferred: assignability
///
/// The two checks examine each digit and each cell in isolation; they never
/// ask whether the digits can be assigned to the cells SIMULTANEOUSLY. Three
/// cells summing to 6 with candidates `{1}`, `{1}`, `{1,2,3}` pass both checks
/// even though two cells are forced onto the same digit. Catching that needs
/// Hall's-condition / augmenting-path matching, deliberately deferred by
/// SOLVER_DESIGN.md §3 until real puzzles prove it necessary. The gap is
/// pinned by `cage_combinations_test.dart`'s `deferred: assignability` group.
///
/// All methods are pure functions of their arguments — no state, no caching,
/// no dependency on `Cage` (size and target are passed directly).
class CageCombinations {
  const CageCombinations();

  /// Every set of [size] distinct digits drawn from `config.digits` that sums
  /// to [target].
  ///
  /// Depth-first over the digit list in ascending order, taking strictly
  /// increasing indices so each subset is generated exactly once and no
  /// permutations are emitted.
  List<Set<int>> enumerate(GridConfig config, int size, int target) {
    final result = <Set<int>>[];
    final digits = config.digits;

    // A cage cannot repeat a digit, so it can never need more than the range
    // provides. Sizes outside 1..digits.length simply have no combinations.
    if (size < 1 || size > digits.length) return result;

    final chosen = <int>[];

    void search(int start, int remainingCount, int remainingSum) {
      if (remainingCount == 0) {
        if (remainingSum == 0) result.add({...chosen});
        return;
      }
      for (int i = start; i < digits.length; i++) {
        // Not enough digits left to reach the required count.
        if (digits.length - i < remainingCount) break;

        final digit = digits[i];
        // digits is ascending, so once one digit overshoots, so does the rest.
        if (digit > remainingSum) break;

        chosen.add(digit);
        search(i + 1, remainingCount - 1, remainingSum - digit);
        chosen.removeLast();
      }
    }

    search(0, size, target);
    return result;
  }

  /// The combinations still viable given each cage cell's current candidates.
  ///
  /// [cellCandidates] must be in cage-cell order and have exactly [size]
  /// entries. Applies PRESENCE and PER-CELL — see the class doc for why those
  /// two and no others.
  List<Set<int>> survivors(
    GridConfig config,
    int size,
    int target,
    List<Set<int>> cellCandidates,
  ) {
    assert(
      cellCandidates.length == size,
      'Expected $size cell candidate sets, got ${cellCandidates.length}',
    );

    final available = <int>{};
    for (final cell in cellCandidates) {
      available.addAll(cell);
    }

    return [
      for (final combination in enumerate(config, size, target))
        if (_canFill(combination, cellCandidates, available)) combination,
    ];
  }

  bool _canFill(
    Set<int> combination,
    List<Set<int>> cellCandidates,
    Set<int> available,
  ) {
    // PRESENCE — the cage must still be able to supply every digit somewhere.
    for (final digit in combination) {
      if (!available.contains(digit)) return false;
    }

    // PER-CELL — every cell must be able to contribute to this combination.
    // Applied to a singleton cell, this IS the placed-digit rule.
    for (final cell in cellCandidates) {
      if (!cell.any(combination.contains)) return false;
    }

    return true;
  }

  /// The union of [combinations] — the digits any of them can still use.
  ///
  /// A digit outside this mask appears in no surviving combination, so no cell
  /// of the cage can hold it (combinations→cells, SOLVER_DESIGN.md §1.3).
  Set<int> maskOf(List<Set<int>> combinations) {
    final mask = <int>{};
    for (final combination in combinations) {
      mask.addAll(combination);
    }
    return mask;
  }

  /// The mask of the surviving combinations — the form rung 1 consumes.
  ///
  /// An EMPTY mask means no combination survives: the cage is impossible in
  /// its current state.
  Set<int> mask(
    GridConfig config,
    int size,
    int target,
    List<Set<int>> cellCandidates,
  ) =>
      maskOf(survivors(config, size, target, cellCandidates));
}
