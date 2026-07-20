import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

void main() {
  final six = GridConfig.six();
  final nine = GridConfig.classic9();

  group('canonical ordering', () {
    test('cells are sorted row-then-col regardless of input order', () {
      final cage = Cage(six, [(2, 5), (1, 0), (2, 3), (1, 4)], 12);
      expect(cage.cells, [(1, 0), (1, 4), (2, 3), (2, 5)]);
    });

    test('already-sorted input is preserved', () {
      final cage = Cage(six, [(0, 0), (0, 1), (1, 0)], 8);
      expect(cage.cells, [(0, 0), (0, 1), (1, 0)]);
    });

    test('cells list is unmodifiable', () {
      final cage = Cage(six, [(0, 0), (0, 1)], 5);
      expect(() => cage.cells.add((2, 2)), throwsUnsupportedError);
    });
  });

  group('equality and hashCode', () {
    test('same cells (any order) + same sum are equal', () {
      final a = Cage(six, [(0, 0), (0, 1), (1, 0)], 8);
      final b = Cage(six, [(1, 0), (0, 1), (0, 0)], 8);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });

    test('different sum is not equal', () {
      final a = Cage(six, [(0, 0), (0, 1)], 5);
      final b = Cage(six, [(0, 0), (0, 1)], 6);
      expect(a, isNot(equals(b)));
    });

    test('different cells is not equal', () {
      final a = Cage(six, [(0, 0), (0, 1)], 5);
      final b = Cage(six, [(0, 0), (1, 0)], 5);
      expect(a, isNot(equals(b)));
    });
  });

  group('size and contains', () {
    test('size is the cell count', () {
      expect(Cage(six, [(0, 0)], 3).size, 1);
      expect(Cage(six, [(0, 0), (0, 1), (1, 0)], 8).size, 3);
    });

    test('contains reports membership', () {
      final cage = Cage(six, [(0, 0), (0, 1), (1, 0)], 8);
      expect(cage.contains(0, 1), isTrue);
      expect(cage.contains(1, 0), isTrue);
      expect(cage.contains(2, 2), isFalse);
    });
  });

  group('sum bounds — derived from config.digits, not literals', () {
    test('minSumFor / maxSumFor on 6×6', () {
      expect(Cage.minSumFor(six, 1), 1); // {1}
      expect(Cage.maxSumFor(six, 1), 6); // {6}
      expect(Cage.minSumFor(six, 2), 3); // {1,2}
      expect(Cage.maxSumFor(six, 2), 11); // {5,6}
    });

    test('minSumFor / maxSumFor on 9×9', () {
      expect(Cage.minSumFor(nine, 2), 3); // {1,2}
      expect(Cage.maxSumFor(nine, 2), 17); // {8,9}
      expect(Cage.minSumFor(nine, 5), 15); // {1,2,3,4,5}
      expect(Cage.maxSumFor(nine, 5), 35); // {5,6,7,8,9}
    });

    test('rejects sum below the minimum (2-cell 6×6, min 3)', () {
      expect(() => Cage(six, [(0, 0), (0, 1)], 2),
          throwsA(isA<FormatException>()));
    });

    test('rejects sum above the maximum (2-cell 6×6, max 11)', () {
      expect(() => Cage(six, [(0, 0), (0, 1)], 12),
          throwsA(isA<FormatException>()));
    });

    test('accepts sum exactly at the minimum', () {
      expect(Cage(six, [(0, 0), (0, 1)], 3).sum, 3);
    });

    test('accepts sum exactly at the maximum', () {
      expect(Cage(six, [(0, 0), (0, 1)], 11).sum, 11);
    });
  });

  group('single-cell and 5-cell cages', () {
    test('single-cell cage: sum equals the lone digit', () {
      final cage = Cage(nine, [(4, 4)], 7);
      expect(cage.size, 1);
      expect(cage.sum, 7);
    });

    test('single-cell cage rejects a sum no digit can be (9×9 max 9)', () {
      expect(() => Cage(nine, [(4, 4)], 10),
          throwsA(isA<FormatException>()));
    });

    test('5-cell cage at the low bound (9×9, min 15)', () {
      final cage = Cage(nine, [(0, 0), (0, 1), (0, 2), (0, 3), (0, 4)], 15);
      expect(cage.size, 5);
    });

    test('5-cell cage at the high bound (9×9, max 35)', () {
      final cage = Cage(nine, [(0, 0), (0, 1), (0, 2), (0, 3), (0, 4)], 35);
      expect(cage.size, 5);
    });
  });

  group('structural rejections', () {
    test('rejects an empty cage', () {
      expect(() => Cage(six, [], 0), throwsA(isA<FormatException>()));
    });

    test('rejects a repeated cell', () {
      expect(() => Cage(six, [(0, 0), (0, 0)], 5),
          throwsA(isA<FormatException>()));
    });

    test('rejects a cell outside the grid', () {
      expect(() => Cage(six, [(0, 0), (0, 6)], 5),
          throwsA(isA<FormatException>()));
    });

    test('rejects more cells than there are digits (7 on 6×6)', () {
      final tooMany = [for (int c = 0; c < 7; c++) (0, c)];
      expect(() => Cage(nine, tooMany, 28), returnsNormally); // 7 fine on 9×9
      expect(() => Cage(six, tooMany, 21), throwsA(isA<FormatException>()));
    });
  });
}
