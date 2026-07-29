import 'dart:typed_data';

import 'board.dart';
import 'cage.dart';
import 'grid_config.dart';
import 'killer_puzzle.dart';
import 'pack_format.dart';

// ═══════════════════════════════════════════════════════════════════════════
// KPZ1 — the canonical byte layout (docs/PG1_PACK_FORMAT.md §(a)).
//
// ⭐ THE ENTIRE VALUE OF THIS LAYOUT IS THAT THESE BYTES NEVER MOVE. The pool's
// content hash is taken over them, and that hash answers exactly one question:
// does a deterministic pipeline still produce the byte-identical puzzle it
// produced before? A change here is therefore NOT a refactor — it stales every
// stored hash and fires the PG4 drift tripwire across the whole pool.
//
//   offset   size          field
//   ──────   ────────────  ────────────────────────────────────────────────
//   0        4             magic          'K','P','Z','1'
//   4        1             layoutVersion
//   5        1             boxRows
//   6        1             boxCols
//   7        2             cageCount      (big-endian)
//   9        ...           cages[] in CANONICAL CAGE ORDER:
//                            2  sum          (big-endian)
//                            1  cellCount
//                            n  cellIndex[]  row * size + col, STRICTLY ASCENDING
//   ...      ceil(N/2)     givenGrid      one nibble per cell, row-major,
//                                         HIGH nibble of each byte FIRST
//
// `size = boxRows * boxCols` and `N = size * size` are DERIVED, NEVER STORED —
// CLAUDE.md invariant #4 expressed in the layout itself rather than merely
// respected by it.
//
// ── ⛔ WHAT THE BYTES DELIBERATELY EXCLUDE ─────────────────────────────────
//
// Solution, tier, id, genSeed, index, rung, timestamps, pack metadata. The hash
// covers the puzzle's MATHEMATICAL CONTENT ONLY: geometry, partition, sums,
// givens.
//
// ⚠️ THE TIER EXCLUSION IS LOAD-BEARING. If tier were hashed, a
// TierTable recalibration would invalidate every hash in the pool WITHOUT A
// SINGLE PUZZLE HAVING CHANGED. The tripwire still catches a genuine
// recalibration, because tier is an INPUT to regeneration.
//
// ── ⛔ THIS FILE HAS NO `package:` IMPORT, AND THAT IS A CHECKED BAR ────────
//
// The canonical-bytes builder ships INSIDE the app (the pool loader must decode
// packs), so it must stay dependency-free. The `crypto` package is a DEV
// dependency used only by engine/tool/, and the digest is computed tool-side.
// Intra-package imports are relative, so this single grep is the whole
// verification:
//
//   grep -nE "^import 'package:" engine/lib/src/kpz1.dart  ← prints nothing
//
// ⚠️ ANCHOR IT TO LINE START. An unanchored grep for the same string matches
// THIS COMMENT and can therefore never come back clean — a check that cannot
// pass is not a check. `^` is what a `//` line can never satisfy.
//
// ── ⚠️ DECODE THROWS FormatException AND NEVER ASSERTS ─────────────────────
//
// Asserts are stripped in release AOT, and THE APP DECODES PACKS IN RELEASE. A
// guard written as an assert would vanish in exactly the build where a corrupt
// or truncated pack matters. Same discipline KillerPuzzle.fromJson already
// follows, for the same reason.
// ═══════════════════════════════════════════════════════════════════════════

/// Encodes and decodes the canonical KPZ1 byte layout.
class Kpz1 {
  const Kpz1();

  static const int _magic0 = 0x4B; // 'K'
  static const int _magic1 = 0x50; // 'P'
  static const int _magic2 = 0x5A; // 'Z'
  static const int _magic3 = 0x31; // '1'

  /// The fixed prefix: magic, layout version, geometry, cage count.
  static const int _headerBytes = 9;

  /// The canonical bytes for [puzzle] — geometry, partition, sums and givens.
  ///
  /// The solution is not read and cannot be: it is excluded from the layout by
  /// PG1's settled decision 3, and every field the record carries alongside
  /// these bytes (`id`, `i`, `s`, `h`, `r`) is absent from [KillerPuzzle], so
  /// the exclusion holds by signature rather than by care.
  Uint8List encode(KillerPuzzle puzzle) {
    final config = puzzle.config;
    final size = config.size;

    // ⚠️ THE ENCODER SORTS. `KillerPuzzle.cages` order is CONSTRUCTION order —
    // whatever the partitioner's growth sequence produced — and a hash taken
    // over that would be stable only by accident. Cages in a partition are
    // disjoint, so their minimum cell indices are distinct and this order is
    // total with no tie-break needed.
    final cages = List<Cage>.of(puzzle.cages)
      ..sort((a, b) => _minCellIndex(a, size).compareTo(_minCellIndex(b, size)));

    if (cages.length > 0xFFFF) {
      throw FormatException(
        'cageCount ${cages.length} exceeds the two-byte field',
      );
    }

    final out = BytesBuilder(copy: false);
    out.addByte(_magic0);
    out.addByte(_magic1);
    out.addByte(_magic2);
    out.addByte(_magic3);
    out.addByte(kCanonicalLayoutVersion);
    out.addByte(config.boxRows);
    out.addByte(config.boxCols);
    out.addByte((cages.length >> 8) & 0xFF);
    out.addByte(cages.length & 0xFF);

    for (final cage in cages) {
      out.addByte((cage.sum >> 8) & 0xFF);
      out.addByte(cage.sum & 0xFF);
      out.addByte(cage.size);
      // Emitted in Cage's own stored order, which is row-major and therefore
      // already strictly ascending as cell indices — PG1 finding F1, pinned by
      // kpz1_test.dart's E4 at the site that PROVIDES the property.
      var previous = -1;
      for (final (r, c) in cage.cells) {
        final index = r * size + c;
        assert(index > previous,
            'Cage cells must be stored strictly ascending (F1)');
        previous = index;
        out.addByte(index);
      }
    }

    out.add(packCells(puzzle.board, config, allowEmpty: true));
    return out.takeBytes();
  }

  /// Decodes canonical bytes back into a puzzle.
  ///
  /// ⚠️ The returned puzzle's `solution` is ALWAYS `null` — KPZ1 does not carry
  /// one. The record pairs these bytes with a separately packed solution field,
  /// and reporting `null` rather than an all-zero board is what stops a caller
  /// mistaking "not carried here" for "no solution exists".
  ///
  /// Throws [FormatException] on anything malformed.
  KillerPuzzle decode(Uint8List bytes) {
    if (bytes.length < _headerBytes) {
      throw FormatException(
        'KPZ1 blob is ${bytes.length} bytes, too short to hold the '
        '$_headerBytes-byte header',
      );
    }
    if (bytes[0] != _magic0 ||
        bytes[1] != _magic1 ||
        bytes[2] != _magic2 ||
        bytes[3] != _magic3) {
      throw FormatException(
        'bad magic: expected KPZ1, got '
        '${String.fromCharCodes(bytes.sublist(0, 4))}',
      );
    }
    final layoutVersion = bytes[4];
    if (layoutVersion != kCanonicalLayoutVersion) {
      throw FormatException(
        'unsupported KPZ1 layoutVersion $layoutVersion; this build reads '
        '$kCanonicalLayoutVersion',
      );
    }

    final boxRows = bytes[5];
    final boxCols = bytes[6];
    if (boxRows < 1 || boxCols < 1) {
      throw FormatException('degenerate geometry ${boxRows}x$boxCols');
    }
    // DERIVED, never read from the blob.
    final config = GridConfig(boxRows, boxCols);
    final size = config.size;
    final totalCells = config.totalCells;

    final cageCount = (bytes[7] << 8) | bytes[8];

    final cages = <Cage>[];
    var offset = _headerBytes;
    for (int i = 0; i < cageCount; i++) {
      if (offset + 3 > bytes.length) {
        throw FormatException(
          'cage $i of $cageCount: blob ends before its 3-byte header — '
          'cageCount disagrees with the cages present',
        );
      }
      final sum = (bytes[offset] << 8) | bytes[offset + 1];
      final cellCount = bytes[offset + 2];
      offset += 3;

      if (cellCount < 1) {
        throw FormatException('cage $i declares $cellCount cells');
      }
      if (offset + cellCount > bytes.length) {
        throw FormatException(
          'cage $i of $cageCount: blob ends before its $cellCount cell '
          'indices — cageCount disagrees with the cages present',
        );
      }

      final cells = <(int, int)>[];
      var previous = -1;
      for (int k = 0; k < cellCount; k++) {
        final index = bytes[offset + k];
        if (index >= totalCells) {
          throw FormatException(
            'cage $i cell index $index is outside the $totalCells-cell grid',
          );
        }
        // Checked BEFORE Cage is constructed, so this message wins over the
        // factory's repeat-cell message on the equal-adjacent case — the two
        // are different defects and must not be reported as one.
        if (index <= previous) {
          throw FormatException(
            'cage $i cell indices are not strictly ascending: $index follows '
            '$previous',
          );
        }
        previous = index;
        cells.add((index ~/ size, index % size));
      }
      offset += cellCount;

      // Cage's own factory validates cell bounds, repeats, size against the
      // digit count, and the sum against minSumFor/maxSumFor. NOT
      // re-implemented here — one definition of what a legal cage is.
      cages.add(Cage(config, cells, sum));
    }

    final givenBytes = (totalCells + 1) ~/ 2;
    if (bytes.length - offset != givenBytes) {
      throw FormatException(
        'expected $givenBytes givenGrid bytes after the cages, found '
        '${bytes.length - offset}',
      );
    }

    final board = unpackCells(
      Uint8List.sublistView(bytes, offset),
      config,
      allowEmpty: true,
    );

    return KillerPuzzle(config: config, cages: cages, board: board);
  }

  /// Packs a board into `ceil(N/2)` bytes, one nibble per cell, row-major,
  /// HIGH nibble of each byte first.
  ///
  /// ⭐ ONE NIBBLE PACKER, TWO CALLERS — `givenGrid` inside the canonical bytes
  /// (`allowEmpty: true`, where `0x0` means "not a given") and the record's
  /// packed solution outside them (`allowEmpty: false`, where every cell holds
  /// `1..size`). One definition of the scheme, so the two cannot drift.
  ///
  /// When `N` is odd the final LOW nibble is padding and is left `0x0`, which
  /// falls out of writing only `N` nibbles rather than being a special case.
  Uint8List packCells(
    Board board,
    GridConfig config, {
    required bool allowEmpty,
  }) {
    final n = config.totalCells;
    final out = Uint8List((n + 1) ~/ 2);
    for (int i = 0; i < n; i++) {
      final v = board.valueAt(i ~/ config.size, i % config.size);
      if (v == 0 && !allowEmpty) {
        throw FormatException(
          'cell $i is empty, but this run allows no empty cell',
        );
      }
      if (v < 0 || v > config.size) {
        throw FormatException(
          'cell $i holds $v, which exceeds the ${config.size} available digits',
        );
      }
      if (i.isEven) {
        out[i >> 1] = v << 4;
      } else {
        out[i >> 1] |= v;
      }
    }
    return out;
  }

  /// The inverse of [packCells].
  ///
  /// Throws [FormatException] if the run is the wrong length, a nibble exceeds
  /// the digit count, a cell is empty when [allowEmpty] is false, or an odd-`N`
  /// padding nibble is non-zero.
  Board unpackCells(
    Uint8List bytes,
    GridConfig config, {
    required bool allowEmpty,
  }) {
    final n = config.totalCells;
    final expected = (n + 1) ~/ 2;
    if (bytes.length != expected) {
      throw FormatException(
        'expected $expected packed bytes for a ${config.size}x${config.size} '
        'grid, got ${bytes.length}',
      );
    }

    // ⛔ CHECKED, NOT IGNORED. The loop below never reads this nibble, so
    // without an explicit guard TWO DISTINCT BYTE STRINGS would decode to the
    // same puzzle — which a canonical layout may not permit, because the hash
    // is taken over the bytes rather than over the decoded value.
    if (n.isOdd && (bytes[expected - 1] & 0x0F) != 0) {
      throw FormatException(
        'the odd-N padding nibble must be 0x0, found '
        '0x${(bytes[expected - 1] & 0x0F).toRadixString(16)}',
      );
    }

    final cells = List<int>.filled(n, 0);
    for (int i = 0; i < n; i++) {
      final b = bytes[i >> 1];
      final v = i.isEven ? (b >> 4) & 0x0F : b & 0x0F;
      if (v > config.size) {
        throw FormatException(
          'cell $i holds nibble $v, which exceeds the ${config.size} available '
          'digits',
        );
      }
      if (v == 0 && !allowEmpty) {
        throw FormatException(
          'cell $i is empty, but this run allows no empty cell',
        );
      }
      cells[i] = v;
    }
    return Board.fromList(config, cells);
  }

  /// The smallest cell index a cage covers — its canonical sort key.
  ///
  /// Reads `cells.first` because `Cage` stores cells row-major (PG1 finding
  /// F1). That dependency is deliberate and pinned by a test rather than
  /// defended against here: computing the minimum independently would hide the
  /// very coupling the format documents as load-bearing.
  int _minCellIndex(Cage cage, int size) {
    final (r, c) = cage.cells.first;
    return r * size + c;
  }
}
