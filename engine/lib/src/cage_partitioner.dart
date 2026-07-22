import 'dart:math';

import 'board.dart';
import 'cage.dart';
import 'cage_size_profile.dart';
import 'grid_config.dart';

/// How the partitioner chooses the starting cell of each new cage.
///
/// A named strategy rather than a hardcoded rule, for the same reason the
/// rung→tier mapping is a table: this is a knob we expect to TUNE against the
/// generated pool, and tuning it must be a parameter swap, not a refactor.
enum SeedPolicy {
  /// Seed at an unassigned cell with the FEWEST unassigned orthogonal
  /// neighbours, ties broken randomly. Consumes holes first, so cells get
  /// stranded — and forced into singleton cages — far less often than with
  /// random seeding, while keeping cage shapes organic. The default.
  mostConstrained,

  /// Seed at the first unassigned cell in reading order. Simpler and
  /// consumes no randomness, but grows raster-shaped cages. Kept as the
  /// swappable fallback so the choice above can be measured rather than
  /// assumed.
  readingOrder,
}

/// Partitions a solved grid into Killer cages.
///
/// This is the genuinely novel piece of the engine — Splendid has no analog,
/// because classic Sudoku generation digs holes where Killer draws cages
/// (TRANSFER_MANIFEST.md, `generator.dart`).
///
/// ## The algorithm: seed and grow
///
/// Repeatedly: pick a seed cell ([SeedPolicy]), draw a target size from the
/// [CageSizeProfile], then annex orthogonal neighbours until the cage reaches
/// that size or no eligible neighbour remains. Undersized cages are fine and
/// expected — a cage hemmed in by already-assigned cells simply stops early.
///
/// ## No-duplicate-digit is an invariant BY CONSTRUCTION
///
/// A cell is eligible to join a cage only if its digit in the SOLVED GRID is
/// not already present in that cage — see [_frontier], which is the single
/// gate every annexation passes through. There is no build-then-validate
/// step and no post-hoc rejection for duplicates, because a duplicate can
/// never be created in the first place.
///
/// Two consequences worth stating, since later commits rely on them:
/// * every cage's digits are DISTINCT, so its sum necessarily lies within
///   `Cage.minSumFor`..`Cage.maxSumFor` and [Cage]'s constructor can never
///   throw on a cage built here;
/// * the solved grid is by construction *a* valid filling of the finished
///   partition. Whether it is the ONLY one is the separate question Commit
///   R's uniqueness gate answers.
///
/// ## Determinism (CLAUDE.md invariant #6)
///
/// Every random choice indexes a `List` built by a fixed-order scan. Sets are
/// used for MEMBERSHIP ONLY and are never indexed or iterated to make a
/// choice — a `LinkedHashSet`'s order depends on insertion order, which is
/// exactly the kind of accidental order-sensitivity that would make attempt N
/// of Commit R's re-partition loop irreproducible. There are three
/// `nextInt` call sites in this file and each is annotated with the list it
/// indexes.
///
/// The passed `Random` is CONSUMED, never re-seeded: Commit R re-partitions
/// on the same object, and each attempt must differ.
class CagePartitioner {
  const CagePartitioner({this.seedPolicy = SeedPolicy.mostConstrained});

  final SeedPolicy seedPolicy;

  /// Partitions [solution] into cages, or returns null if the attempt failed
  /// its singleton budget.
  ///
  /// Null is a CHEAP failure, deliberately not an exception: Commit R's loop
  /// re-partitions on rejection, and rejecting here costs one attempt rather
  /// than aborting the whole generation request. It happens before any
  /// uniqueness or grading work, which is the point — it is the cheapest gate
  /// in the pipeline.
  List<Cage>? partition(
    GridConfig config,
    Board solution,
    CageSizeProfile profile,
    Random rng,
  ) {
    final total = config.totalCells;
    final assigned = List<bool>.filled(total, false);
    // Cell → index of the cage growing on it. -1 until claimed.
    final owner = List<int>.filled(total, -1);
    // Cage cells and cage digit sets, in CREATION order. The digit sets are
    // membership-only: they answer "is this digit already here", and are
    // never iterated to make a choice.
    final cells = <List<(int, int)>>[];
    final digits = <Set<int>>[];

    var unassigned = total;
    while (unassigned > 0) {
      final seed = _pickSeed(config, assigned, rng);
      final target = profile.drawSize(rng); // ← nextInt #1, over the weights list

      final index = cells.length;
      final cageCells = <(int, int)>[seed];
      final cageDigits = <int>{solution.valueAt(seed.$1, seed.$2)};
      assigned[_at(config, seed)] = true;
      owner[_at(config, seed)] = index;
      unassigned--;

      while (cageCells.length < target) {
        final frontier =
            _frontier(config, solution, assigned, cageCells, cageDigits);
        if (frontier.isEmpty) break; // hemmed in; an undersized cage is fine

        // ← nextInt #2, over `frontier`: a List built by a fixed-order scan
        //   (cage cells in insertion order x directions N,E,S,W), deduped
        //   through a set used ONLY for membership.
        final pick = frontier[rng.nextInt(frontier.length)];
        cageCells.add(pick);
        cageDigits.add(solution.valueAt(pick.$1, pick.$2));
        assigned[_at(config, pick)] = true;
        owner[_at(config, pick)] = index;
        unassigned--;
      }

      cells.add(cageCells);
      digits.add(cageDigits);
    }

    final absorbed =
        _absorbSingletons(config, solution, cells, digits, owner, profile);

    // CAP-AND-REJECT, after absorption has done what it can. With
    // maxSingletons at 0 this is absolute: a partition still holding a
    // singleton is rejected, never returned with the singleton in it.
    var singletons = 0;
    for (final group in absorbed) {
      if (group.length == 1) singletons++;
    }
    if (singletons > profile.maxSingletons) return null;

    return [
      for (final group in absorbed)
        Cage(config, group, _sumOf(group, solution)),
    ];
  }

  // ── Seeding ──────────────────────────────────────────────────────────────

  (int, int) _pickSeed(GridConfig config, List<bool> assigned, Random rng) {
    if (seedPolicy == SeedPolicy.readingOrder) {
      for (int r = 0; r < config.size; r++) {
        for (int c = 0; c < config.size; c++) {
          if (!assigned[_at(config, (r, c))]) return (r, c);
        }
      }
      throw StateError('_pickSeed called with no unassigned cell');
    }

    // mostConstrained: fewest unassigned orthogonal neighbours. Candidates
    // are collected into a LIST by a reading-order scan, so the tie-break
    // below indexes a deterministically ordered sequence.
    var best = config.size + 1;
    final candidates = <(int, int)>[];
    for (int r = 0; r < config.size; r++) {
      for (int c = 0; c < config.size; c++) {
        if (assigned[_at(config, (r, c))]) continue;
        var free = 0;
        for (final n in _neighbours(config, (r, c))) {
          if (!assigned[_at(config, n)]) free++;
        }
        if (free < best) {
          best = free;
          candidates
            ..clear()
            ..add((r, c));
        } else if (free == best) {
          candidates.add((r, c));
        }
      }
    }
    if (candidates.isEmpty) {
      throw StateError('_pickSeed called with no unassigned cell');
    }
    // ← nextInt #3, over `candidates`: a List built by a reading-order scan.
    return candidates[rng.nextInt(candidates.length)];
  }

  // ── Growth ───────────────────────────────────────────────────────────────

  /// The cells eligible to join the cage described by [cageCells] /
  /// [cageDigits].
  ///
  /// **This is the no-duplicate-digit gate**, and the only way a cell ever
  /// enters a cage. A neighbour qualifies only if it is unassigned AND its
  /// solved-grid digit is absent from the cage. Because eligibility is
  /// checked HERE — at join time — rather than after the cage is built, a
  /// duplicate is unrepresentable rather than merely rejected.
  ///
  /// Order is fixed: cage cells in insertion order, then neighbours in
  /// N,E,S,W order. `seen` deduplicates but never decides — it is asked
  /// `contains`, never iterated.
  List<(int, int)> _frontier(
    GridConfig config,
    Board solution,
    List<bool> assigned,
    List<(int, int)> cageCells,
    Set<int> cageDigits,
  ) {
    final frontier = <(int, int)>[];
    final seen = <(int, int)>{};
    for (final cell in cageCells) {
      for (final n in _neighbours(config, cell)) {
        if (assigned[_at(config, n)]) continue;
        if (cageDigits.contains(solution.valueAt(n.$1, n.$2))) continue; // ← no-dup
        if (seen.add(n)) frontier.add(n);
      }
    }
    return frontier;
  }

  // ── Singleton policy: absorb, then (in `partition`) cap-and-reject ───────

  /// Merges each size-1 cage into an adjacent cage where that is legal,
  /// returning the surviving cages in creation order.
  ///
  /// Fully DETERMINISTIC — no randomness. Singletons are visited in creation
  /// order and each merges into the first eligible neighbouring cage in
  /// N,E,S,W order.
  ///
  /// A merge is legal only when it preserves every invariant the partition
  /// already guarantees:
  /// * **no duplicate digit** — the host must not already hold the
  ///   singleton's digit;
  /// * **maxSize** — the host must have room, re-checked on each merge so two
  ///   absorptions cannot push one cage over the cap between them;
  /// * **connectivity** — automatic, and worth stating: the singleton is
  ///   orthogonally adjacent to a cell OF THE HOST (that is how the host was
  ///   found), so the merged blob is connected. Killer cages must be
  ///   contiguous to render as one polygon (invariant #7), and this is the
  ///   only step that could have broken that.
  ///
  /// A singleton with no eligible neighbour simply survives; the caller's
  /// cap-and-reject decides whether the partition is still acceptable.
  List<List<(int, int)>> _absorbSingletons(
    GridConfig config,
    Board solution,
    List<List<(int, int)>> cells,
    List<Set<int>> digits,
    List<int> owner,
    CageSizeProfile profile,
  ) {
    final dissolved = List<bool>.filled(cells.length, false);

    for (int i = 0; i < cells.length; i++) {
      if (dissolved[i] || cells[i].length != 1) continue;

      final cell = cells[i].first;
      final digit = solution.valueAt(cell.$1, cell.$2);

      for (final n in _neighbours(config, cell)) {
        final host = owner[_at(config, n)];
        if (host == i || host < 0 || dissolved[host]) continue;
        if (cells[host].length + 1 > profile.maxSize) continue; // maxSize
        if (digits[host].contains(digit)) continue; // no-dup

        cells[host].add(cell);
        digits[host].add(digit);
        owner[_at(config, cell)] = host;
        dissolved[i] = true;
        break;
      }
    }

    return [
      for (int i = 0; i < cells.length; i++)
        if (!dissolved[i]) cells[i],
    ];
  }

  // ── Geometry helpers ─────────────────────────────────────────────────────

  int _at(GridConfig config, (int, int) cell) =>
      cell.$1 * config.size + cell.$2;

  /// The in-bounds orthogonal neighbours of [cell], always N, E, S, W.
  ///
  /// The fixed order is load-bearing for determinism, not cosmetic.
  List<(int, int)> _neighbours(GridConfig config, (int, int) cell) {
    final (r, c) = cell;
    final size = config.size;
    return [
      if (r > 0) (r - 1, c),
      if (c < size - 1) (r, c + 1),
      if (r < size - 1) (r + 1, c),
      if (c > 0) (r, c - 1),
    ];
  }

  int _sumOf(List<(int, int)> group, Board solution) =>
      group.fold(0, (a, cell) => a + solution.valueAt(cell.$1, cell.$2));
}
