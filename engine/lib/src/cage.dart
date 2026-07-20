import 'grid_config.dart';

/// An immutable Killer cage: a set of cells plus the sum its digits must total.
///
/// The cage is the fourth unit type (row, column, box, cage) — see
/// SOLVER_DESIGN.md §1.1. Like the other three it carries a no-repeat
/// constraint; unlike them it also carries a sum.
///
/// Cells are stored in canonical order (row, then column) so that equality and
/// serialization are deterministic regardless of construction order.
///
/// Sum bounds are DERIVED from [GridConfig.digits] at construction — there is
/// no `sum -> digits` lookup table anywhere in this engine (CLAUDE.md
/// invariant #2). A size-k cage can total no less than the k smallest digits
/// and no more than the k largest.
class Cage {
  final List<(int, int)> cells;
  final int sum;

  Cage._(this.cells, this.sum);

  /// Creates a cage, validating it against [config].
  ///
  /// Throws [FormatException] if the cage is empty, holds more cells than
  /// there are digits, repeats a cell, places a cell outside the grid, or
  /// carries a sum no combination of distinct digits could produce.
  ///
  /// Validation throws rather than asserts because this same path builds cages
  /// from deserialized save data, and asserts are stripped in release AOT.
  factory Cage(GridConfig config, List<(int, int)> cells, int sum) {
    if (cells.isEmpty) {
      throw const FormatException('Cage must contain at least one cell');
    }
    if (cells.length > config.size) {
      throw FormatException(
        'Cage of ${cells.length} cells exceeds the ${config.size} available '
        'digits; a cage cannot repeat a digit',
      );
    }

    for (final (r, c) in cells) {
      if (r < 0 || r >= config.size || c < 0 || c >= config.size) {
        throw FormatException('Cage cell ($r,$c) is outside the grid');
      }
    }

    final unique = cells.toSet();
    if (unique.length != cells.length) {
      throw FormatException('Cage repeats a cell: $cells');
    }

    final min = minSumFor(config, cells.length);
    final max = maxSumFor(config, cells.length);
    if (sum < min || sum > max) {
      throw FormatException(
        'Cage of ${cells.length} cells cannot sum to $sum; '
        'the achievable range is $min..$max',
      );
    }

    final sorted = List<(int, int)>.of(cells)
      ..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));

    return Cage._(List.unmodifiable(sorted), sum);
  }

  /// The smallest total a cage of [cageSize] distinct digits can reach.
  static int minSumFor(GridConfig config, int cageSize) =>
      config.digits.take(cageSize).fold(0, (a, b) => a + b);

  /// The largest total a cage of [cageSize] distinct digits can reach.
  static int maxSumFor(GridConfig config, int cageSize) =>
      config.digits.reversed.take(cageSize).fold(0, (a, b) => a + b);

  int get size => cells.length;

  bool contains(int row, int col) => cells.contains((row, col));

  @override
  bool operator ==(Object other) {
    if (other is! Cage) return false;
    if (sum != other.sum || cells.length != other.cells.length) return false;
    for (int i = 0; i < cells.length; i++) {
      if (cells[i] != other.cells[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(sum, Object.hashAll(cells));

  @override
  String toString() => 'Cage(sum: $sum, cells: $cells)';
}
