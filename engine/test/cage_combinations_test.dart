import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CageCombinations is layer 2 of SOLVER_DESIGN.md §1 — the set of digit-sets
// that could fill a cage. Everything is COMPUTED from cage size + target +
// the digits still available (invariant #2). There is no sum→digits table
// anywhere in this engine, and the decisive evidence is the group
// `the SAME (size, target) gives DIFFERENT answers per grid size` below: a
// table keyed on (size, sum) cannot produce both answers.
//
// SURVIVAL — two checks, both cheap and sound (SOLVER_DESIGN.md §3):
//   PRESENCE   every digit of C appears in some cage cell's candidates
//   PER-CELL   every cage cell has at least one candidate in C
//
// They are complementary, not redundant, and neither implies the other.
// Note that "a placed cell's digit must be in C" needs no separate check: a
// placed cell has candidates {v}, so PER-CELL already forces v ∈ C.
//
// Full bipartite matching (assignability) remains DEFERRED — see the
// `deferred: assignability` group at the bottom, which pins the gap.
// ═══════════════════════════════════════════════════════════════════════════

const _combos = CageCombinations();

final _six = GridConfig.six();
final _nine = GridConfig.classic9();

/// Independent brute-force enumeration, written differently on purpose: it
/// walks every subset via a bitmask rather than the DFS the implementation
/// uses. Two implementations agreeing is real evidence of computation.
Map<String, List<Set<int>>> _bruteForceBuckets(GridConfig config) {
  final digits = config.digits;
  final n = digits.length;
  final buckets = <String, List<Set<int>>>{};

  for (int mask = 0; mask < (1 << n); mask++) {
    var sum = 0;
    final set = <int>{};
    for (int i = 0; i < n; i++) {
      if (mask & (1 << i) != 0) {
        sum += digits[i];
        set.add(digits[i]);
      }
    }
    if (set.isEmpty) continue;
    buckets.putIfAbsent('${set.length}:$sum', () => []).add(set);
  }
  return buckets;
}

/// Order-independent canonical form, so comparisons do not depend on the
/// order either enumerator happens to emit.
List<String> _canon(List<Set<int>> combinations) {
  final out = [
    for (final c in combinations) (c.toList()..sort()).join(','),
  ]..sort();
  return out;
}

void main() {
  group('enumerate — known small cases', () {
    test('9x9: the locked 2-cell 17 is exactly {8,9}', () {
      expect(_canon(_combos.enumerate(_nine, 2, 17)), ['8,9']);
    });

    test('9x9: the locked 2-cell 3 is exactly {1,2}', () {
      expect(_canon(_combos.enumerate(_nine, 2, 3)), ['1,2']);
    });

    test('9x9: the locked 3-cell 6 is exactly {1,2,3}', () {
      expect(_canon(_combos.enumerate(_nine, 3, 6)), ['1,2,3']);
    });

    test('9x9: a 1-cell cage is its own target', () {
      expect(_canon(_combos.enumerate(_nine, 1, 5)), ['5']);
    });

    test('9x9: 2 cells summing to 9 has four combinations', () {
      expect(_canon(_combos.enumerate(_nine, 2, 9)),
          ['1,8', '2,7', '3,6', '4,5']);
    });

    test('6x6: the locked 2-cell 11 is exactly {5,6}', () {
      expect(_canon(_combos.enumerate(_six, 2, 11)), ['5,6']);
    });

    test('6x6: 2 cells summing to 7 has three combinations', () {
      expect(_canon(_combos.enumerate(_six, 2, 7)), ['1,6', '2,5', '3,4']);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE DECISIVE TEST for invariant #2. A hardcoded sum→digits table keyed on
  // (size, sum) returns ONE answer. The correct answer depends on the digit
  // range, so 6x6 and 9x9 must differ for the same query. Any implementation
  // that passes this is reading config.digits.
  // ═════════════════════════════════════════════════════════════════════════
  group('the SAME (size, target) gives DIFFERENT answers per grid size', () {
    test('2 cells summing to 11', () {
      final nine = _canon(_combos.enumerate(_nine, 2, 11));
      final six = _canon(_combos.enumerate(_six, 2, 11));

      expect(nine, ['2,9', '3,8', '4,7', '5,6']);
      expect(six, ['5,6'], reason: '6x6 has no 7, 8 or 9');
      expect(nine, isNot(six));
    });

    test('3 cells summing to 15', () {
      final nine = _combos.enumerate(_nine, 3, 15);
      final six = _combos.enumerate(_six, 3, 15);

      expect(_canon(six), ['4,5,6'], reason: 'the 6x6 maximum for 3 cells');
      expect(nine.length, greaterThan(1));
      expect(nine.any((c) => c.any((d) => d > 6)), isTrue,
          reason: '9x9 combinations reach digits 6x6 does not have');
      expect(_canon(nine), isNot(_canon(six)));
    });

    test('2 cells summing to 13 exists on 9x9 and not at all on 6x6', () {
      expect(_combos.enumerate(_nine, 2, 13), isNotEmpty);
      expect(_combos.enumerate(_six, 2, 13), isEmpty,
          reason: '6x6 tops out at 5+6 = 11 for two cells');
    });
  });

  group('enumerate — agrees with an independent brute force', () {
    void sweep(GridConfig config, String label) {
      test('$label: every legal (size, target) matches', () {
        final buckets = _bruteForceBuckets(config);
        for (int size = 1; size <= config.size; size++) {
          final min = Cage.minSumFor(config, size);
          final max = Cage.maxSumFor(config, size);
          for (int target = min; target <= max; target++) {
            final expected = buckets['$size:$target'] ?? <Set<int>>[];
            expect(_canon(_combos.enumerate(config, size, target)),
                _canon(expected),
                reason: 'size $size target $target');
          }
        }
      });
    }

    sweep(_six, '6x6');
    sweep(_nine, '9x9');
  });

  group('enumerate — structural guarantees', () {
    test('every combination has the right size, sum and distinct digits', () {
      for (int size = 1; size <= 5; size++) {
        final min = Cage.minSumFor(_nine, size);
        final max = Cage.maxSumFor(_nine, size);
        for (int target = min; target <= max; target++) {
          for (final c in _combos.enumerate(_nine, size, target)) {
            expect(c.length, size, reason: 'size $size target $target');
            expect(c.fold(0, (a, b) => a + b), target);
            expect(c.every(_nine.digits.contains), isTrue);
          }
        }
      }
    });

    test('no duplicate combinations are emitted', () {
      final canon = _canon(_combos.enumerate(_nine, 3, 15));
      expect(canon.toSet().length, canon.length);
    });

    test('impossible targets yield nothing', () {
      expect(_combos.enumerate(_nine, 2, 2), isEmpty, reason: 'below 1+2');
      expect(_combos.enumerate(_nine, 2, 18), isEmpty, reason: 'above 8+9');
      expect(_combos.enumerate(_six, 3, 16), isEmpty, reason: 'above 4+5+6');
    });

    test('a cage larger than the digit range yields nothing', () {
      expect(_combos.enumerate(_six, 7, 21), isEmpty);
    });
  });

  group('maskOf', () {
    test('is the union of the given combinations', () {
      expect(
          _combos.maskOf([
            {1, 2},
            {2, 3},
          ]),
          {1, 2, 3});
    });

    test('of nothing is empty', () {
      expect(_combos.maskOf(const []), isEmpty);
    });
  });

  group('survivors — nothing eliminated yet', () {
    test('all combinations survive when every cell is wide open', () {
      final open = [
        {..._nine.digits},
        {..._nine.digits},
      ];
      expect(_canon(_combos.survivors(_nine, 2, 9, open)),
          ['1,8', '2,7', '3,6', '4,5']);
    });

    test('the mask already excludes digits no combination can use', () {
      // Two cells summing to 9 can never contain 9 — it has no partner.
      final open = [
        {..._nine.digits},
        {..._nine.digits},
      ];
      final mask = _combos.mask(_nine, 2, 9, open);
      expect(mask, {1, 2, 3, 4, 5, 6, 7, 8});
      expect(mask, isNot(contains(9)),
          reason: 'combinations→cells bites even with full candidates');
    });

    test('the locked 17 narrows to {8,9}', () {
      // This is the expectation the candidate_grid locked-17 test points at.
      // CandidateGrid alone stays sum-blind by design (invariant #3 needs the
      // grader to SEE rung 1 fire); the narrowing lives here.
      final open = [
        {..._nine.digits},
        {..._nine.digits},
      ];
      expect(_combos.mask(_nine, 2, 17, open), {8, 9});
    });

    test('survivors are always a subset of the full enumeration', () {
      final narrowed = [
        {1, 2, 3},
        {..._nine.digits},
      ];
      final all = _canon(_combos.enumerate(_nine, 2, 9)).toSet();
      final live = _canon(_combos.survivors(_nine, 2, 9, narrowed));
      expect(all.containsAll(live), isTrue);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // THE PER-CELL CHECK — and why PRESENCE alone is not enough.
  //
  // A 2-cell cage summing to 9 has combinations {1,8} {2,7} {3,6} {4,5}. Cell
  // A has lost 1 and 8; cell B still holds both. The UNION of candidates
  // therefore still contains 1 and 8, so the presence filter alone keeps
  // {1,8} alive and the mask never shrinks — the cells→combinations half of
  // the feedback loop would be near-inert.
  //
  // PER-CELL kills it immediately: cell A has no candidate in {1,8}, so that
  // combination cannot fill this cage. The mask then shrinks and pushes back
  // on cell B, which is the loop closing (SOLVER_DESIGN.md §1.3).
  // ═════════════════════════════════════════════════════════════════════════
  group('survivors — per-cell usability, not just presence', () {
    final cellA = {2, 3, 4, 5, 6, 7}; // lost 1 and 8
    final cellB = {1, 2, 3, 4, 5, 6, 7, 8, 9};

    test('presence ALONE would keep {1,8} — the union still holds both', () {
      final union = {...cellA, ...cellB};
      expect(union, contains(1));
      expect(union, contains(8));
    });

    test('per-cell kills {1,8} because cell A cannot hold either digit', () {
      expect(cellA.intersection({1, 8}), isEmpty);
      expect(_canon(_combos.survivors(_nine, 2, 9, [cellA, cellB])),
          ['2,7', '3,6', '4,5']);
    });

    test('the mask shrinks and pushes back on the OTHER cell', () {
      final mask = _combos.mask(_nine, 2, 9, [cellA, cellB]);
      expect(mask, {2, 3, 4, 5, 6, 7});
      // Cell B held 1, 8 and 9; the cage now forbids all three.
      expect(mask, isNot(contains(1)));
      expect(mask, isNot(contains(8)));
      expect(mask, isNot(contains(9)));
    });
  });

  group('survivors — a singleton cell needs no separate placed-digit rule', () {
    test('a cell down to {3} forces every survivor to contain 3', () {
      // PER-CELL applied to a singleton IS the "placed digits must be in the
      // combination" rule, so no extra check exists for it.
      final survivors = _combos.survivors(_nine, 2, 9, [
        {3},
        {..._nine.digits},
      ]);
      expect(_canon(survivors), ['3,6']);
      expect(_combos.mask(_nine, 2, 9, [
        {3},
        {..._nine.digits},
      ]), {3, 6});
    });
  });

  group('survivors — contradiction', () {
    test('no survivor leaves an empty mask', () {
      // Both cells down to {1}: {1,8} dies on PRESENCE (nothing offers 8),
      // every other combination dies on PER-CELL.
      final survivors = _combos.survivors(_nine, 2, 9, [
        {1},
        {1},
      ]);
      expect(survivors, isEmpty);
      expect(_combos.maskOf(survivors), isEmpty,
          reason: 'an empty mask is how rung 1 surfaces an impossible cage');
    });
  });

  group('survivors — 6x6', () {
    test('narrowing one cell prunes combinations and the mask', () {
      // 2 cells summing to 7 on 6x6: {1,6} {2,5} {3,4}.
      final cells = [
        {1, 2},
        {..._six.digits},
      ];
      expect(_canon(_combos.survivors(_six, 2, 7, cells)), ['1,6', '2,5']);
      expect(_combos.mask(_six, 2, 7, cells), {1, 2, 5, 6});
    });

    test('a 6x6 cage cannot borrow 9x9 digits', () {
      final open = [
        {..._six.digits},
        {..._six.digits},
      ];
      expect(_combos.mask(_six, 2, 11, open), {5, 6});
    });
  });

  group('survivors — argument checking', () {
    test('cell count must match the cage size', () {
      expect(
          () => _combos.survivors(_nine, 3, 15, [
                {..._nine.digits},
                {..._nine.digits},
              ]),
          throwsA(isA<AssertionError>()));
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // DEFERRED: ASSIGNABILITY (bipartite matching), SOLVER_DESIGN.md §3.
  //
  // PRESENCE and PER-CELL are both necessary but not jointly sufficient. They
  // check each digit and each cell in isolation; they never ask whether the
  // digits can be assigned to the cells SIMULTANEOUSLY.
  //
  // Below: three cells summing to 6, so the only combination is {1,2,3}. Two
  // of the cells are down to {1}. Every digit is present somewhere, and every
  // cell can use some digit of the combination — so both checks pass. But two
  // cells forced onto the same digit cannot both be satisfied, so {1,2,3} is
  // in fact unfillable and the cage is dead.
  //
  // Catching this needs Hall's-condition / augmenting-path matching, which §3
  // deliberately defers until real puzzles prove it necessary.
  //
  // 🔁 WHEN MATCHING LANDS, THIS TEST SHOULD FLIP to expect no survivors —
  // rewrite it, do not delete it.
  // ═════════════════════════════════════════════════════════════════════════
  group('deferred: assignability is NOT checked', () {
    final cells = [
      {1},
      {1},
      {1, 2, 3},
    ];

    test('both cheap checks pass on an unassignable combination', () {
      final union = {for (final c in cells) ...c};
      for (final digit in [1, 2, 3]) {
        expect(union, contains(digit), reason: 'PRESENCE holds for $digit');
      }
      for (final cell in cells) {
        expect(cell.intersection({1, 2, 3}), isNotEmpty,
            reason: 'PER-CELL holds for $cell');
      }
    });

    test('so the combination survives, though it cannot actually be filled',
        () {
      expect(_canon(_combos.survivors(_nine, 3, 6, cells)), ['1,2,3'],
          reason: 'two cells are both forced to 1 — matching would catch it');
    });
  });
}
