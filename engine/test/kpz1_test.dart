import 'dart:typed_data';

import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// KPZ1 — the canonical byte layout (docs/PG1_PACK_FORMAT.md §(a)).
//
// ⭐ THE WHOLE VALUE OF THIS LAYOUT IS THAT THESE BYTES NEVER MOVE. The content
// hash is taken over them, and the hash's only job is to answer "does a
// deterministic pipeline still produce the byte-identical puzzle it produced
// before?" A change here is not a refactor — it stales every hash in the pool
// and fires the PG4 tripwire across the board.
//
// ── ⛔ TWO NON-TESTS, AND WHY THEY ARE ABSENT ──────────────────────────────
//
// Stated so a later reader does not re-add them as "missing coverage":
//
//   * A MASK/VALUE DISAGREEMENT is UNREPRESENTABLE. There is no separate mask
//     field — the mask IS `givenGrid[i] != 0`, one canonical source. A given
//     with no value, or a value with no mask bit, is not invalid-but-testable;
//     it is unconstructible. A test would assert against a field that does not
//     exist.
//   * VERSION INDEPENDENCE is not asserted. `kPackFormatVersion`,
//     `kCanonicalLayoutVersion` and `KillerPuzzle.schemaVersion` are three
//     versions doing three jobs, and all reading 1 today is a coincidence of
//     timing. A test asserting `1 == 1` three times pins nothing and churns on
//     any legitimate bump. The claim lives in pack_format.dart's doc comment.
// ═══════════════════════════════════════════════════════════════════════════

const Kpz1 kpz1 = Kpz1();

final GridConfig six = GridConfig.six();
final GridConfig nine = GridConfig.classic9();

/// Builds a puzzle with [givens] written onto an otherwise empty board.
///
/// ⚠️ The cage sets below are deliberately PARTIAL — `KillerPuzzle` is
/// permissive about coverage on purpose, and KPZ1 encodes whatever partition it
/// is handed. Completeness is PG4 check 1's business, not the codec's.
KillerPuzzle _puzzle(
  GridConfig config,
  List<Cage> cages, {
  Map<(int, int), int> givens = const {},
  Board? solution,
}) {
  final board = Board.empty(config);
  givens.forEach((cell, v) => board.setValue(cell.$1, cell.$2, v));
  return KillerPuzzle(
    config: config,
    cages: cages,
    board: board,
    solution: solution,
  );
}

/// A FULL board of digits 1..size.
///
/// ⚠️ NOT A VALID SOLVED GRID, and deliberately so. `KillerPuzzle` validates a
/// solution's GEOMETRY and nothing else, and every test below that uses one is
/// about the codec IGNORING it. A real solved grid would invite the reader to
/// think the content mattered.
Board _fullBoard(GridConfig config, {int shift = 0}) => Board.fromList(
      config,
      List<int>.generate(
        config.totalCells,
        (i) => ((i + shift) % config.size) + 1,
      ),
    );

List<Cage> _sixCages() => [
      Cage(six, [(0, 0), (0, 1)], 5),
      Cage(six, [(0, 2), (1, 2)], 7),
      Cage(six, [(1, 0), (2, 0), (2, 1)], 9),
      Cage(six, [(3, 4), (3, 5)], 6),
    ];

List<Cage> _nineCages() => [
      Cage(nine, [(0, 0), (0, 1), (1, 0)], 12),
      Cage(nine, [(0, 2), (0, 3)], 9),
      Cage(nine, [(4, 4), (4, 5), (5, 4)], 15),
      Cage(nine, [(8, 7), (8, 8)], 11),
    ];

/// Nibble at cell [i], high-nibble-first, read off a packed byte run.
int _nibbleAt(Uint8List bytes, int offset, int i) {
  final b = bytes[offset + (i >> 1)];
  return i.isEven ? (b >> 4) & 0x0F : b & 0x0F;
}

/// Where `givenGrid` starts: the 9-byte header plus every cage's bytes.
int _givenGridOffset(List<Cage> cages) =>
    9 + cages.fold(0, (a, c) => a + 3 + c.size);

void main() {
  group('E1 — header bytes are exact', () {
    test('9x9 magic, layout version, geometry, big-endian cage count', () {
      final cages = _nineCages();
      final bytes = kpz1.encode(_puzzle(nine, cages));

      expect(bytes[0], 0x4B, reason: 'K');
      expect(bytes[1], 0x50, reason: 'P');
      expect(bytes[2], 0x5A, reason: 'Z');
      expect(bytes[3], 0x31, reason: '1');
      expect(bytes[4], kCanonicalLayoutVersion);
      expect(bytes[5], 3, reason: 'boxRows');
      expect(bytes[6], 3, reason: 'boxCols');
      // BIG-ENDIAN: high byte first. A little-endian writer would put the
      // count in byte 8 and 0 in byte 7 and pass every length check.
      expect(bytes[7], 0);
      expect(bytes[8], cages.length);
    });

    test('6x6 carries its own geometry, never 9x9 defaults', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      expect(bytes[5], 2, reason: 'boxRows');
      expect(bytes[6], 3, reason: 'boxCols');
    });

    // ⚠️ NEITHER TWO-BYTE FIELD CAN HAVE ITS HIGH BYTE EXERCISED BY A REAL
    // PUZZLE. The largest legal cage count is 81 (all singletons at 9x9) and
    // the largest legal cage sum is 45 (the Rule of 45) — both below 256, so
    // the second byte is headroom.
    //
    // ⭐ THAT DOES NOT WEAKEN THE PIN, because a small value is byte-SWAPPED
    // between the two conventions rather than identical: 4 is (0x00, 0x04) big-
    // endian and (0x04, 0x00) little-endian. Asserting the POSITIONS pins the
    // writer, round-tripping pins the reader, and feeding the reader the
    // swapped form pins that it rejects it. No high byte required.
    test('cageCount is written AND read BIG-endian', () {
      // ⛔ WHY NOT A CRAFTED OUT-OF-RANGE COUNT: setting (0x01, 0x00) gives 256
      // big-endian and 1 little-endian — and BOTH throw FormatException (256
      // walks off the end of the blob; 1 leaves trailing bytes that fail the
      // givenGrid length check). `throwsFormatException` therefore cannot tell
      // the two readings apart, so such a test would pass while pinning
      // nothing. The discriminator below is already latent in the data.
      final cages = _sixCages();
      final bytes = kpz1.encode(_puzzle(six, cages));
      expect(cages.length, 4);

      // WRITER: 4 is (0x00, 0x04) big-endian and (0x04, 0x00) little-endian.
      // The two are byte-swapped and both look legal, so these two positions
      // alone pin which convention the encoder used.
      expect(bytes[7], 0x00);
      expect(bytes[8], 0x04);

      // READER: a little-endian reader handed (0x00, 0x04) reads 0x0400 = 1024
      // cages and runs off the end. A successful round trip therefore pins the
      // reader to the same convention as the writer.
      expect(kpz1.decode(bytes).cages.length, 4);

      // NEGATIVE CONTROL: the little-endian encoding of 4 must NOT decode. It
      // reads as 1024 under the correct convention and is rejected.
      final littleEndian = Uint8List.fromList(bytes)
        ..[7] = 0x04
        ..[8] = 0x00;
      expect(() => kpz1.decode(littleEndian), throwsFormatException);
    });

    test('a cage sum is written AND read BIG-endian', () {
      final bytes = Uint8List.fromList(kpz1.encode(_puzzle(six, _sixCages())));

      // WRITER: the first cage in canonical order is [(0,0),(0,1)] sum 5, so
      // bytes 9..10 are (0x00, 0x05) big-endian and (0x05, 0x00) little-endian.
      expect(bytes[9], 0x00);
      expect(bytes[10], 0x05);

      // READER: unlike cageCount, the sum field HAS a clean crafted
      // discriminator — (0x01, 0x02) is 258 big-endian and 513 little-endian,
      // both out of a 2-cell 6x6 cage's 3..11 range, so both throw but with
      // DIFFERENT numbers in the message. The message text is the
      // discriminator here, not incidental coupling.
      bytes[9] = 0x01;
      bytes[10] = 0x02;
      expect(
        () => kpz1.decode(bytes),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('258'))),
      );
    });
  });

  group('E2 — total length is exactly derived', () {
    test('9x9: header + cages + 41 given bytes', () {
      final cages = _nineCages();
      final bytes = kpz1.encode(_puzzle(nine, cages));
      final expected = 9 + cages.fold(0, (a, c) => a + 3 + c.size) + 41;
      expect(bytes.length, expected);
    });

    test('6x6: header + cages + 18 given bytes, NO padding case at all', () {
      final cages = _sixCages();
      final bytes = kpz1.encode(_puzzle(six, cages));
      final expected = 9 + cages.fold(0, (a, c) => a + 3 + c.size) + 18;
      expect(bytes.length, expected);
      // 36 is even, so 6x6 has no padding nibble to get wrong. This length
      // assertion IS that claim; there is no nibble to check.
      expect(six.totalCells.isEven, isTrue);
    });
  });

  group('E3 — the encoder SORTS and never trusts the incoming list order', () {
    test('shuffled cage list produces byte-identical output', () {
      final ordered = _sixCages();
      final shuffled = [ordered[2], ordered[0], ordered[3], ordered[1]];

      final a = kpz1.encode(_puzzle(six, ordered));
      final b = kpz1.encode(_puzzle(six, shuffled));
      expect(b, orderedEquals(a));
    });

    test('emitted cage order is ascending by minimum cell index', () {
      final shuffled = [
        Cage(six, [(3, 4), (3, 5)], 6),
        Cage(six, [(0, 0), (0, 1)], 5),
        Cage(six, [(1, 0), (2, 0), (2, 1)], 9),
      ];
      final bytes = kpz1.encode(_puzzle(six, shuffled));

      // Walk the cage run and collect each cage's first cell index.
      final firsts = <int>[];
      var off = 9;
      final count = (bytes[7] << 8) | bytes[8];
      for (int i = 0; i < count; i++) {
        final cellCount = bytes[off + 2];
        firsts.add(bytes[off + 3]);
        off += 3 + cellCount;
      }
      expect(firsts, [0, 6, 22]);
      expect(firsts, orderedEquals(List<int>.of(firsts)..sort()));
    });
  });

  group('E4 — THE Cage CELL-SORT PIN (PG1 finding F1: REQUIRED)', () {
    // ⭐ KPZ1's byte stability RESTS on Cage's factory sorting cells row-major
    // before storing. That was an internal nicety; this format promotes it to
    // load-bearing, because relaxing it would silently change every stored
    // hash. Pinned HERE, at the site that provides the property — not merely
    // observed downstream where it is consumed.
    test('cells come back strictly ascending by row*size+col', () {
      final cage = Cage(nine, [(4, 7), (0, 2), (4, 1), (0, 8)], 20);
      final indices = [for (final (r, c) in cage.cells) r * nine.size + c];
      expect(indices, [2, 8, 37, 43]);
      for (int i = 1; i < indices.length; i++) {
        expect(indices[i], greaterThan(indices[i - 1]));
      }
    });

    test('same cell set, different input order, identical KPZ1 bytes', () {
      final a = Cage(nine, [(0, 0), (0, 1), (1, 0)], 12);
      final b = Cage(nine, [(1, 0), (0, 1), (0, 0)], 12);
      expect(kpz1.encode(_puzzle(nine, [a])),
          orderedEquals(kpz1.encode(_puzzle(nine, [b]))));
    });
  });

  test('E5 — cell indices within each cage are strictly ascending in the bytes',
      () {
    for (final (config, cages) in [(six, _sixCages()), (nine, _nineCages())]) {
      final bytes = kpz1.encode(_puzzle(config, cages));
      var off = 9;
      final count = (bytes[7] << 8) | bytes[8];
      for (int i = 0; i < count; i++) {
        final cellCount = bytes[off + 2];
        for (int k = 1; k < cellCount; k++) {
          expect(bytes[off + 3 + k], greaterThan(bytes[off + 3 + k - 1]),
              reason: 'cage $i on ${config.size}x${config.size}');
        }
        off += 3 + cellCount;
      }
    }
  });

  test('E6 — givenGrid packs HIGH nibble first', () {
    final cages = _sixCages();
    final bytes = kpz1.encode(
      _puzzle(six, cages, givens: {(0, 0): 4, (0, 1): 2}),
    );
    final off = _givenGridOffset(cages);
    // A low-nibble-first writer would emit 0x24 here. Silent, and it would
    // move every hash in the pool.
    expect(bytes[off], 0x42);
  });

  test('E7 — odd N: the final low nibble is PADDING and is zero', () {
    final cages = _nineCages();
    // A given on the LAST cell (80, even index) occupies the final HIGH
    // nibble, which is the only way the padding nibble is adjacent to real
    // data. If padding were ever written non-zero, this is where it shows.
    final bytes = kpz1.encode(_puzzle(nine, cages, givens: {(8, 8): 7}));
    expect(nine.totalCells.isOdd, isTrue);
    expect(bytes.last & 0x0F, 0x0);
    expect((bytes.last >> 4) & 0x0F, 7);
  });

  test('E8 — a givens-free puzzle encodes an all-zero givenGrid', () {
    final cages = _nineCages();
    final bytes = kpz1.encode(_puzzle(nine, cages));
    final off = _givenGridOffset(cages);
    expect(bytes.sublist(off), everyElement(0));
  });

  test('E9 — a 12-given 9x9 encodes exactly 12 non-zero nibbles', () {
    final cages = _nineCages();
    // Twelve DISTINCT cells inside the 9x9 grid — rows 0..3, so no index runs
    // off the board. The givens need not relate to the cages: KPZ1 encodes the
    // partition and the givens independently.
    final givens = <(int, int), int>{
      for (int i = 0; i < 12; i++) (i ~/ 3, (i * 5) % 9): (i % 9) + 1,
    };
    final bytes = kpz1.encode(_puzzle(nine, cages, givens: givens));
    final off = _givenGridOffset(cages);

    var nonZero = 0;
    for (int i = 0; i < nine.totalCells; i++) {
      if (_nibbleAt(bytes, off, i) != 0) nonZero++;
    }
    // The quantity PG4 check 5 compares against pack.givens.
    expect(nonZero, 12);
  });

  group('E10 — the canonical bytes EXCLUDE the solution', () {
    // ⭐ Hash equality follows from BYTE equality, and this commit carries no
    // crypto — so asserting the bytes is both the stronger claim and the local
    // one. If tier were ever hashed, a TierTable recalibration would invalidate
    // every hash in the pool without a single puzzle having changed; the same
    // reasoning excludes the solution, which is derivable.
    test('null, present, and a DIFFERENT solution all encode identically', () {
      final cages = _sixCages();
      final givens = {(0, 0): 4, (2, 3): 1};

      final none = kpz1.encode(_puzzle(six, cages, givens: givens));
      final one = kpz1.encode(
        _puzzle(six, cages, givens: givens, solution: _fullBoard(six)),
      );
      final other = kpz1.encode(
        _puzzle(six, cages,
            givens: givens, solution: _fullBoard(six, shift: 3)),
      );

      expect(one, orderedEquals(none));
      expect(other, orderedEquals(none));
    });

    // E11 is not an executed test and cannot be: tier, genSeed, index and
    // hardestRung are excluded BY SIGNATURE. `encode` takes a KillerPuzzle,
    // which carries none of them, so there is no state to vary. Recorded here
    // rather than left to be inferred from the absence of a test.
  });

  group('D1 — round trip', () {
    for (final (label, config, cages) in [
      ('6x6', six, _sixCages()),
      ('9x9', nine, _nineCages()),
    ]) {
      test('$label: encode -> decode -> encode is byte-identical', () {
        final givens = {(0, 0): 3, (1, 2): 5};
        final original = _puzzle(config, cages,
            givens: givens, solution: _fullBoard(config));
        final first = kpz1.encode(original);
        final decoded = kpz1.decode(first);
        expect(kpz1.encode(decoded), orderedEquals(first));
      });

      test('$label: decoded geometry, cages, sums and givens match', () {
        final givens = {(0, 0): 3, (1, 2): 5};
        final decoded =
            kpz1.decode(kpz1.encode(_puzzle(config, cages, givens: givens)));

        expect(decoded.config, config);
        expect(decoded.cages.length, cages.length);
        expect(decoded.cages.toSet(), cages.toSet());
        expect(decoded.board.valueAt(0, 0), 3);
        expect(decoded.board.valueAt(1, 2), 5);
        expect(decoded.board.valueAt(5, 5), 0);
      });

      test('$label: decoded solution is EXPLICITLY null, not an empty board',
          () {
        final decoded = kpz1.decode(
          kpz1.encode(_puzzle(config, cages, solution: _fullBoard(config))),
        );
        // ⛔ NOT "isEmpty", NOT "all zeros". A decoder returning an all-zero
        // Board would pass a naive round trip — re-encoding ignores the
        // solution — while telling pg3_pack.dart that a solution is PRESENT
        // when KPZ1 never carried one. `s` is a separate record field
        // (settled decision 3); null is the only honest report.
        expect(decoded.solution, isNull);
      });
    }
  });

  test('D2 — size and N are DERIVED on decode, never read', () {
    final decoded = kpz1.decode(kpz1.encode(_puzzle(six, _sixCages())));
    expect(decoded.config.boxRows, 2);
    expect(decoded.config.boxCols, 3);
    expect(decoded.config.size, 6);
    expect(decoded.config.totalCells, 36);
  });

  group('malformed input — every guard REACHABLE from the bytes', () {
    Uint8List mutate(Uint8List bytes, int index, int value) {
      final copy = Uint8List.fromList(bytes);
      copy[index] = value;
      return copy;
    }

    test('D3 — a nibble value exceeding size', () {
      final cages = _sixCages();
      final bytes = kpz1.encode(_puzzle(six, cages));
      final bad = mutate(bytes, _givenGridOffset(cages), 0x70);
      expect(
        () => kpz1.decode(bad),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('exceeds'))),
      );
    });

    test('D4 — a non-zero padding nibble on odd N', () {
      final bytes = kpz1.encode(_puzzle(nine, _nineCages()));
      final bad = mutate(bytes, bytes.length - 1, 0x01);
      // ⛔ Without this guard two DISTINCT byte strings decode to the same
      // puzzle — which a canonical layout may not permit, because the hash is
      // taken over the bytes.
      expect(
        () => kpz1.decode(bad),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('padding'))),
      );
    });

    test('D5 — cageCount larger than the cages present (truncated)', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      expect(() => kpz1.decode(mutate(bytes, 8, 9)),
          throwsA(isA<FormatException>()));
    });

    test('D5 — cageCount smaller than the cages present (trailing bytes)', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      expect(
        () => kpz1.decode(mutate(bytes, 8, 2)),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('givenGrid'))),
      );
    });

    test('D6 — cell indices equal within a cage', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      // First cage is [(0,0),(0,1)] -> indices 0,1 at offsets 12,13.
      expect(
        () => kpz1.decode(mutate(bytes, 12, bytes[13])),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('ascending'))),
      );
    });

    test('D6 — cell indices descending within a cage', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      expect(
        () => kpz1.decode(mutate(bytes, 12, bytes[13] + 1)),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('ascending'))),
      );
    });

    test('D7 — bad magic', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      expect(
        () => kpz1.decode(mutate(bytes, 3, 0x32)),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('magic'))),
      );
    });

    test('D7 — unknown layout version names the version', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      expect(
        () => kpz1.decode(mutate(bytes, 4, 2)),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('2'))),
      );
    });

    test('D7 — a blob too short to hold a header', () {
      expect(() => kpz1.decode(Uint8List(8)),
          throwsA(isA<FormatException>()));
    });

    test('D9 — cage sum validation is Cage\'s, not re-implemented', () {
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      // First cage sum lives at bytes 9..10, big-endian. 0x00FF is far outside
      // a 2-cell 6x6 cage's 3..11 range.
      final bad = mutate(mutate(bytes, 9, 0x00), 10, 0xFF);
      expect(
        () => kpz1.decode(bad),
        throwsA(isA<FormatException>().having(
            (e) => e.message, 'message', contains('achievable range'))),
      );
    });

    test('D8 — every guard THROWS FormatException rather than asserting', () {
      // ⛔ THE TRAP THIS PINS: asserts are stripped in release AOT, and the APP
      // DECODES PACKS IN RELEASE. A guard written as an assert would vanish in
      // exactly the build where a corrupt pack matters. This suite runs under
      // --enable-asserts, where an assert-based guard WOULD still fire — so
      // asserting the type is what distinguishes the two.
      final bytes = kpz1.encode(_puzzle(six, _sixCages()));
      final corruptions = <Uint8List>[
        mutate(bytes, 3, 0x32),
        mutate(bytes, 4, 2),
        mutate(bytes, 8, 9),
        mutate(bytes, 12, bytes[13]),
        mutate(bytes, _givenGridOffset(_sixCages()), 0x70),
      ];
      for (final bad in corruptions) {
        expect(() => kpz1.decode(bad), throwsFormatException);
        expect(() => kpz1.decode(bad), isNot(throwsA(isA<AssertionError>())));
      }
    });
  });

  group('the shared nibble packer — one definition, two callers', () {
    test('D10 — a solution round-trips on both geometries', () {
      for (final config in [six, nine]) {
        final board = _fullBoard(config);
        final packed = kpz1.packCells(board, config, allowEmpty: false);
        expect(packed.length, (config.totalCells + 1) ~/ 2);
        if (config.totalCells.isOdd) {
          expect(packed.last & 0x0F, 0x0, reason: 'odd-N padding nibble');
        }
        final back = kpz1.unpackCells(packed, config, allowEmpty: false);
        expect(back.toCellList(), orderedEquals(board.toCellList()));
      }
    });

    test('D11 — a zero is rejected under allowEmpty: false', () {
      // The two modes must stay honest: givenGrid means 0x0 = "not a given";
      // a solution has no empty cell at all.
      final board = _fullBoard(six);
      board.setValue(2, 2, 0);
      expect(
        () => kpz1.packCells(board, six, allowEmpty: false),
        throwsA(isA<FormatException>()
            .having((e) => e.message, 'message', contains('empty'))),
      );

      final packed = kpz1.packCells(Board.empty(six), six, allowEmpty: true);
      expect(
        () => kpz1.unpackCells(packed, six, allowEmpty: false),
        throwsA(isA<FormatException>()),
      );
    });

    test('unpackCells rejects a run of the wrong length', () {
      expect(
        () => kpz1.unpackCells(Uint8List(17), six, allowEmpty: true),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
