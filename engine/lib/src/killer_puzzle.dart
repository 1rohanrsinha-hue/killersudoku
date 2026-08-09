import 'board.dart';
import 'cage.dart';
import 'grid_config.dart';
import 'unit.dart';

/// A Killer Sudoku puzzle: geometry, cages, the player's board, and (once
/// generated) the solution.
///
/// This is the ONLY type in the engine that serializes. `Board` deliberately
/// has no `toJson`, so a save without its cages is not expressible — CLAUDE.md
/// invariant #5 enforced by the type system rather than by discipline.
class KillerPuzzle {
  /// Version of the serialized shape. Bump when the schema changes, and handle
  /// the older value in [fromJson] rather than rejecting saves already sitting
  /// on players' devices.
  static const int schemaVersion = 1;

  final GridConfig config;
  final List<Cage> cages;
  final Board board;
  final Board? solution;

  /// Creates a puzzle.
  ///
  /// Throws [FormatException] if a cell is claimed by two cages, or if the
  /// board or solution geometry disagrees with [config].
  ///
  /// Deliberately permissive about coverage: cages need NOT cover every cell,
  /// because a partially-built partition must be representable while the
  /// generator is still growing cages. Completeness is checked on demand via
  /// [coversAllCells] / [isCompletePartition], which the generator gates on.
  KillerPuzzle({
    required this.config,
    required List<Cage> cages,
    required this.board,
    this.solution,
  }) : cages = List.unmodifiable(cages) {
    if (board.config != config) {
      throw FormatException(
        'Board geometry ${board.config} does not match puzzle geometry $config',
      );
    }
    final s = solution;
    if (s != null && s.config != config) {
      throw FormatException(
        'Solution geometry ${s.config} does not match puzzle geometry $config',
      );
    }
    // Building the index also detects overlaps, so membership has exactly one
    // canonical source: the cages list. Built eagerly so a malformed puzzle
    // throws at construction rather than on the first cageOf() call.
    _cageIndex = _buildIndex();
  }

  late final List<Cage?> _cageIndex;

  List<Cage?> _buildIndex() {
    final index = List<Cage?>.filled(config.totalCells, null);
    for (final cage in cages) {
      for (final (r, c) in cage.cells) {
        final i = r * config.size + c;
        final existing = index[i];
        if (existing != null) {
          throw FormatException(
            'Cell ($r,$c) is claimed by two cages: $existing and $cage',
          );
        }
        index[i] = cage;
      }
    }
    return index;
  }

  /// The cage containing ([row], [col]), or null if the cell is uncaged.
  ///
  /// Derived from [cages] — there is no second membership store to drift out
  /// of sync with it.
  Cage? cageOf(int row, int col) {
    assert(row >= 0 && row < config.size);
    assert(col >= 0 && col < config.size);
    return _cageIndex[row * config.size + col];
  }

  // ── Units ────────────────────────────────────────────────────────────────
  // The no-repeat abstraction shared by the distinct-digit techniques. See
  // unit.dart for what does and does NOT belong on it — geometry-dependent
  // techniques (pointing pairs, box-line, Rule of 45) query GridConfig
  // directly and must not be routed through this list.

  late final List<Unit> _allUnits = _buildUnits();

  List<Unit> _buildUnits() {
    final units = <Unit>[];
    final rows = config.rows();
    for (int i = 0; i < rows.length; i++) {
      units.add(Unit(UnitKind.row, i, rows[i]));
    }
    final cols = config.cols();
    for (int i = 0; i < cols.length; i++) {
      units.add(Unit(UnitKind.column, i, cols[i]));
    }
    final boxes = config.boxes();
    for (int i = 0; i < boxes.length; i++) {
      units.add(Unit(UnitKind.box, i, boxes[i]));
    }
    // Cage units derive from the same `cages` list that backs _cageIndex, so
    // membership has one canonical source and cannot drift.
    for (int i = 0; i < cages.length; i++) {
      units.add(Unit(UnitKind.cage, i, cages[i].cells));
    }
    return List.unmodifiable(units);
  }

  /// Every unit in the puzzle: rows, then columns, then boxes, then cages.
  List<Unit> get allUnits => _allUnits;

  late final List<List<Unit>> _unitsOfCell = _buildUnitsOfCell();

  List<List<Unit>> _buildUnitsOfCell() {
    final perCell = List.generate(config.totalCells, (_) => <Unit>[]);
    for (final unit in _allUnits) {
      for (final (r, c) in unit.cells) {
        perCell[r * config.size + c].add(unit);
      }
    }
    return List.unmodifiable(
      perCell.map(List<Unit>.unmodifiable).toList(),
    );
  }

  /// The units containing ([row], [col]) — its row, column and box, plus its
  /// cage if it has one. Four units for a caged cell, three for an uncaged one.
  List<Unit> unitsOf(int row, int col) {
    assert(row >= 0 && row < config.size);
    assert(col >= 0 && col < config.size);
    return _unitsOfCell[row * config.size + col];
  }

  late final List<Set<(int, int)>> _unitPeers = _buildUnitPeers();

  List<Set<(int, int)>> _buildUnitPeers() {
    final peers = List.generate(config.totalCells, (_) => <(int, int)>{});
    for (int r = 0; r < config.size; r++) {
      for (int c = 0; c < config.size; c++) {
        final set = peers[r * config.size + c];
        for (final unit in unitsOf(r, c)) {
          set.addAll(unit.cells);
        }
        set.remove((r, c));
      }
    }
    return List.unmodifiable(
      peers.map(Set<(int, int)>.unmodifiable).toList(),
    );
  }

  /// Every cell sharing a unit with ([row], [col]) — row, column, box AND
  /// cage mates.
  ///
  /// ⚠️ This is the KILLER-AWARE peer set. `Board.peersOf` is the CLASSIC one
  /// (row/column/box only) and deliberately knows nothing about cages. The
  /// names are kept distinct because silently calling the classic version from
  /// Killer propagation is the false-result trap CLAUDE.md invariant #1 exists
  /// to prevent — the code would compile and quietly ignore every cage.
  ///
  /// Killer propagation must use this. Classic solved-grid generation
  /// (pipeline step 1, which has no cages) uses `Board.peersOf`.
  Set<(int, int)> unitPeersOf(int row, int col) {
    assert(row >= 0 && row < config.size);
    assert(col >= 0 && col < config.size);
    return _unitPeers[row * config.size + col];
  }

  /// True when every cell belongs to some cage.
  bool get coversAllCells => !_cageIndex.contains(null);

  /// The total of every cage's target sum.
  int get totalCageSum => cages.fold(0, (a, cage) => a + cage.sum);

  /// True when the cage sums total what a full grid must total.
  ///
  /// Derived from [GridConfig.regionSum]: the whole grid is `size` regions of
  /// `regionSum` each (405 on 9x9, 126 on 6x6). A partition covering every
  /// cell whose sums do not reach this total is malformed.
  bool get hasConsistentSumTotal =>
      totalCageSum == config.size * config.regionSum;

  /// The generator's gate: a finished partition covers every cell and its sums
  /// add up.
  bool get isCompletePartition => coversAllCells && hasConsistentSumTotal;

  /// True when [board] is a finished, legal solution to THIS puzzle — complete,
  /// no repeat in any unit, and every cage on its target sum.
  ///
  /// ⛔ THIS IS THE WIN CONDITION, AND `Board.isSolved` IS NOT. That getter is
  /// classic-only: completeness plus a `peersOf` sweep over rows, columns and
  /// boxes, cage-blind by design. **A filled grid that satisfies the classic
  /// three while violating every cage sum returns `true` from it** — invariant
  /// #1's failure shape one layer up, in a place neither existing guard sees.
  /// `CLAUDE.md`'s containment seam 4 names `Board.peersOf` and
  /// `Board.isValidPlacement`, and CAGE_BOARD_DESIGN.md §6.7's grep is
  /// `isValidPlacement\|peersOf` — and `isSolved` matches neither, because the
  /// classic logic sits one call deeper inside `board.dart`, where it is a
  /// LEGAL caller. See GAME_SCREEN_DESIGN.md §3.
  ///
  /// ⛔ NOT NAMED `isSolved`. Two exported members already carry that name with
  /// two different meanings — `Board.isSolved` (classic) and
  /// `CandidateGrid.isSolved` (which is `board.isComplete`, promising "solved"
  /// and checking only "filled"). A third would make the name useless. The
  /// chosen form also reads correctly where it is called: the puzzle judges the
  /// board.
  ///
  /// ⚠️ EXHAUSTIVE ONLY ON A COMPLETE COVER, and that is a real precondition
  /// rather than a formality. [KillerPuzzle] is deliberately permissive about
  /// coverage, so on a partial partition clause 3 below simply does not
  /// constrain the uncaged cells and this can return `true` for a grid no cage
  /// vouches for. Every SERVED puzzle covers every cell by construction (KPZ1
  /// encodes a partition; PG4 validated the pool), so the precondition is
  /// satisfied upstream — and [coversAllCells] is asserted here to say so out
  /// loud in debug.
  ///
  /// ⚠️ THE ASSERT IS [coversAllCells], NOT [isCompletePartition]. The latter
  /// also demands [hasConsistentSumTotal], which is the GENERATOR's gate and a
  /// different question: a puzzle whose cage sums do not total correctly is
  /// unsolvable, not ill-formed for this check, and asserting it here would
  /// reject legitimate inputs for an unrelated reason.
  ///
  /// ⛔ DELIBERATELY NOT `board == solution` ELEMENT-WISE. On a uniquely
  /// solvable puzzle the two are equivalent — the unique solution is the only
  /// solved grid — but that form makes winning a property of the STORED ANSWER
  /// rather than of the grid, so a corrupt stored solution would give a wrong
  /// verdict in both directions with nothing to catch it; and it re-couples the
  /// win to a solution being present, which the screen deliberately keeps
  /// independent. GAME_SCREEN_DESIGN.md §3.3 records this as rejected; the
  /// equivalence is worth knowing as a future cross-check and building that
  /// cross-check is not licensed by it.
  bool isSolvedBy(Board board) {
    assert(
      board.config == config,
      'Board geometry ${board.config} does not match puzzle geometry $config',
    );
    assert(
      coversAllCells,
      'isSolvedBy is exhaustive only when every cell lies in a cage; this '
      'puzzle leaves some cell uncaged, so its cage sums cannot constrain the '
      'whole grid',
    );

    // 1. Complete. Cheapest, and every clause below assumes it.
    if (!board.isComplete) return false;

    // 2. No repeat in ANY unit — rows, columns, boxes AND cages. Routing
    //    through `allUnits` is what makes the cage a fourth unit kind here as
    //    everywhere else, rather than a special case bolted on afterwards.
    for (final unit in allUnits) {
      final seen = <int>{};
      for (final (r, c) in unit.cells) {
        if (!seen.add(board.valueAt(r, c))) return false;
      }
    }

    // 3. Every cage on its target. `Unit` carries no sum by design — it is
    //    purely the no-repeat abstraction — so this joins back through `cages`
    //    rather than through the unit list.
    //
    // ⛔ PER CAGE, NOT IN AGGREGATE. Comparing `totalCageSum` against
    // `config.size * config.regionSum` would pass any grid whose errors cancel,
    // and a complete board's cell total is that number no matter how the digits
    // are arranged — so the aggregate form is not a weaker check, it is no
    // check at all.
    for (final cage in cages) {
      var total = 0;
      for (final (r, c) in cage.cells) {
        total += board.valueAt(r, c);
      }
      if (total != cage.sum) return false;
    }

    return true;
  }

  /// True when the digit in ([row], [col]) REPEATS within one of its units —
  /// row, column, box or CAGE. CAGE_BOARD_DESIGN.md §5.2 channel A.
  ///
  /// ⛔ THIS IS THE ONE DEFINITION OF CHANNEL A, AND BEING THE ONLY ONE IS THE
  /// POINT. `GridPainter` held this rule privately, where the game screen —
  /// which builds the painter indirectly and keeps no reference to it — could
  /// not reach it. The screen's shake fires off the SAME rule that reddens the
  /// digit, so a second copy would let the ink and the animation disagree about
  /// what a conflict is. GAME_SCREEN_DESIGN.md §4.4, §10 item 1.
  ///
  /// ⛔ NOT `Board.isValidPlacement` / `Board.peersOf`. Those are the CLASSIC,
  /// cage-blind peer checks `CLAUDE.md`'s containment seam 4 confines to
  /// `board.dart` and `solved_grid_builder.dart`; on a Killer board they
  /// compile, render, and quietly ignore every cage. [unitPeersOf] returns
  /// row ∪ column ∪ box ∪ cage in ONE set with the cell itself already removed,
  /// so a single membership sweep covers all four unit kinds.
  ///
  /// ⭐ THE CLASSIC THREE ARE PRESERVED, NOT REPLACED. A row, column or box
  /// duplicate repeats exactly as it always did and the cage ADDS a fourth
  /// surface — CAGE_BOARD_DESIGN.md §7 resolution #6. The narrow reading, in
  /// which only cage repeats count, would silently drop the classic three.
  ///
  /// ⚠️ THIS ANSWERS "DOES THIS DIGIT REPEAT", NOT "SHOULD INK SHOW". The
  /// `showErrors` setting and the never-redden-a-given rule are DISPLAY
  /// decisions and stay at the call site (§4.4): a given sitting in a real
  /// repeat still repeats, and the mistake channel must not become silenceable
  /// by a display preference.
  ///
  /// ⚠️ CHANNEL B IS NOT HERE AND MUST NOT BE ADDED. A cage whose total is
  /// provably wrong reddens its BORDER and no digit, because there is no single
  /// guilty cell to blame (§5.2, §5.3).
  ///
  /// ⛔ NO COVERAGE PRECONDITION, DELIBERATELY — UNLIKE [isSolvedBy]. A repeat
  /// question is well posed on ANY partition: an uncaged cell simply has three
  /// units instead of four, and the answer for it is the classic one. Asserting
  /// [coversAllCells] here would reject the partial-cover boards the render
  /// tests are built on and buy no correctness.
  bool digitRepeatsAt(Board board, int row, int col) {
    assert(
      board.config == config,
      'Board geometry ${board.config} does not match puzzle geometry $config',
    );

    final v = board.valueAt(row, col);

    // ⛔ THE EMPTY GUARD IS CORRECTNESS, NOT AN EARLY-OUT. Empty reads as 0, so
    // without it a query on a blank cell matches every other blank peer at
    // 0 == 0 and the whole board reports a repeat.
    if (v == 0) return false;

    for (final (peerRow, peerCol) in unitPeersOf(row, col)) {
      if (board.valueAt(peerRow, peerCol) == v) return true;
    }
    return false;
  }

  KillerPuzzle copyWith({Board? board, Board? solution}) => KillerPuzzle(
        config: config,
        cages: cages,
        board: board ?? this.board.copy(),
        solution: solution ?? this.solution?.copy(),
      );

  // ── Serialization ────────────────────────────────────────────────────────
  // Returns/accepts plain JSON-encodable structures. Encoding to a String is
  // the app layer's job (shared_preferences), so the engine stays free of
  // dart:convert.

  Map<String, dynamic> toJson() => {
        'v': schemaVersion,
        'boxRows': config.boxRows,
        'boxCols': config.boxCols,
        'cells': board.toCellList(),
        'solution': solution?.toCellList(),
        'cages': [
          for (final cage in cages)
            {
              'sum': cage.sum,
              'cells': [
                for (final (r, c) in cage.cells) [r, c],
              ],
            },
        ],
      };

  /// Rebuilds a puzzle from [json].
  ///
  /// Throws [FormatException] on any malformed input. This is real validation,
  /// not asserts: saves come back from device storage where they can be
  /// truncated, corrupted, or written by an older build, and asserts are
  /// stripped in release AOT — a bad blob must throw, never silently produce a
  /// broken board.
  factory KillerPuzzle.fromJson(Map<String, dynamic> json) {
    final version = _requireInt(json, 'v');
    if (version != schemaVersion) {
      throw FormatException(
        'Unsupported save version $version (expected $schemaVersion)',
      );
    }

    final boxRows = _requireInt(json, 'boxRows');
    final boxCols = _requireInt(json, 'boxCols');
    if (boxRows < 1 || boxCols < 1) {
      throw FormatException('Invalid box shape ${boxRows}x$boxCols');
    }
    final config = GridConfig(boxRows, boxCols);

    final cells = _requireCellValues(json, 'cells', config);
    final board = Board.fromList(config, cells);

    Board? solution;
    final rawSolution = json['solution'];
    if (rawSolution != null) {
      final values = _requireCellValues(json, 'solution', config);
      if (values.contains(0)) {
        throw const FormatException('Solution contains empty cells');
      }
      solution = Board.fromList(config, values);
    }

    final rawCages = json['cages'];
    if (rawCages is! List) {
      throw FormatException('Expected "cages" to be a list, got $rawCages');
    }
    final cages = <Cage>[];
    for (final rawCage in rawCages) {
      if (rawCage is! Map) {
        throw FormatException('Expected a cage object, got $rawCage');
      }
      final cage = Map<String, dynamic>.from(rawCage);
      final sum = _requireInt(cage, 'sum');
      final rawCells = cage['cells'];
      if (rawCells is! List) {
        throw FormatException('Expected cage "cells" to be a list, got $rawCells');
      }
      final cageCells = <(int, int)>[];
      for (final pair in rawCells) {
        if (pair is! List || pair.length != 2) {
          throw FormatException('Expected a [row,col] pair, got $pair');
        }
        final r = pair[0];
        final c = pair[1];
        if (r is! int || c is! int) {
          throw FormatException('Cage cell coordinates must be ints, got $pair');
        }
        cageCells.add((r, c));
      }
      // Cage's own constructor validates bounds, size and sum plausibility.
      cages.add(Cage(config, cageCells, sum));
    }

    // The KillerPuzzle constructor validates cage overlap.
    return KillerPuzzle(
      config: config,
      cages: cages,
      board: board,
      solution: solution,
    );
  }

  static int _requireInt(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! int) {
      throw FormatException('Expected int at "$key", got $value');
    }
    return value;
  }

  static List<int> _requireCellValues(
    Map<String, dynamic> json,
    String key,
    GridConfig config,
  ) {
    final raw = json[key];
    if (raw is! List) {
      throw FormatException('Expected "$key" to be a list, got $raw');
    }
    if (raw.length != config.totalCells) {
      throw FormatException(
        'Expected ${config.totalCells} values at "$key", got ${raw.length}',
      );
    }
    final values = <int>[];
    for (final v in raw) {
      if (v is! int) {
        throw FormatException('Cell value must be an int, got $v');
      }
      if (v < 0 || v > config.size) {
        throw FormatException('Cell value $v is out of range 0..${config.size}');
      }
      values.add(v);
    }
    return values;
  }

  @override
  String toString() =>
      'KillerPuzzle($config, ${cages.length} cages, '
      'solution: ${solution == null ? 'absent' : 'present'})';
}
