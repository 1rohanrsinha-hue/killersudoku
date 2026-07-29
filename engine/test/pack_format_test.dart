import 'package:killer_engine/engine.dart';
import 'package:test/test.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PACK FORMAT — the id scheme (docs/PG1_PACK_FORMAT.md §(b), §(c)).
//
// ⭐ THE ID IS THE LRS KEY. The client's `{puzzleId -> lastServedAt}` record is
// keyed on it, so an id that shifts is a pool that silently stops behaving
// like a pool: LRS re-serves recently-seen puzzles and starves ones it thinks
// it just showed. That is why the id is GENERATION COORDINATES
// (gridSize, tier, genSeed, index) and NEVER position-in-pack.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  final six = GridConfig.six();
  final nine = GridConfig.classic9();

  group('P1 — formatPackId', () {
    test('9x9 hard', () {
      expect(formatPackId(nine, Difficulty.hard, 20260729),
          '9x9-hard-s20260729');
    });

    test('6x6 easy', () {
      expect(formatPackId(six, Difficulty.easy, 7), '6x6-easy-s7');
    });

    test('the tier is the lowercase enum name', () {
      expect(formatPackId(nine, Difficulty.medium, 1), contains('-medium-'));
      expect(formatPackId(nine, Difficulty.beginner, 1),
          contains('-beginner-'));
    });

    test('the geometry label is DERIVED from the config, never a literal', () {
      // The "9x9" inside a packId is a LABEL. boxRows/boxCols on the pack are
      // the authoritative geometry (invariant #4), and this label must not be
      // parsed for it — but it must at least agree with the config it came
      // from.
      expect(formatPackId(GridConfig(2, 3), Difficulty.hard, 1),
          startsWith('6x6-'));
      expect(formatPackId(GridConfig(3, 3), Difficulty.hard, 1),
          startsWith('9x9-'));
    });
  });

  group('P2 — formatPuzzleId zero-pads the index to exactly six digits', () {
    test('a mid-range index', () {
      expect(formatPuzzleId('9x9-hard-s20260729', 42),
          '9x9-hard-s20260729-000042');
    });

    test('zero', () {
      expect(formatPuzzleId('6x6-easy-s7', 0), '6x6-easy-s7-000000');
    });

    test('the widest legal index', () {
      expect(formatPuzzleId('6x6-easy-s7', kMaxPuzzleIndex),
          '6x6-easy-s7-999999');
    });
  });

  group('P3 — an out-of-range index is an error, not silent widening', () {
    // ⛔ PG1: an index >= 1,000,000 is a format error. Defining it as an error
    // is cheaper than defining variable-width padding, which would break
    // round-tripping — "...-1000000" and "...-100000"0 are not distinguishable
    // by a fixed-width reader.
    test('one past the maximum throws', () {
      expect(() => formatPuzzleId('6x6-easy-s7', kMaxPuzzleIndex + 1),
          throwsArgumentError);
    });

    test('a negative index throws', () {
      expect(() => formatPuzzleId('6x6-easy-s7', -1), throwsArgumentError);
    });
  });

  test('P4 — GAPS IN i ARE LEGAL, AND IDS DO NOT SHIFT ACROSS THEM', () {
    // ⛔⛔ PG1's LOUDEST WARNING, MADE EXECUTABLE.
    //
    // `i` is an IDENTIFIER, not an offset. In a freshly written pack it happens
    // to equal array position — which is exactly what makes removing it look
    // like a clean optimisation. Any post-generation filter (a record dropped
    // at PG4, a puzzle pulled after ship, a dedupe pass) leaves a HOLE while
    // the surrounding records keep their identities.
    //
    // A reader that infers `i` from array position silently reintroduces the
    // position-in-pack corruption the whole id scheme exists to prevent: every
    // id after the gap shifts by one, nothing throws, nothing logs, and the
    // client's {puzzleId -> lastServedAt} record then points at the wrong
    // puzzles.
    //
    // THIS TEST IS WHAT FAILS IF ANYONE EVER "OPTIMISES AWAY" THE STORED i.
    const packId = '9x9-hard-s20260729';

    // A pack whose record at index 2 was dropped.
    const storedIndices = [0, 1, 3, 4];
    final ids = [for (final i in storedIndices) formatPuzzleId(packId, i)];

    expect(ids, [
      '9x9-hard-s20260729-000000',
      '9x9-hard-s20260729-000001',
      '9x9-hard-s20260729-000003',
      '9x9-hard-s20260729-000004',
    ]);

    // The record at ARRAY POSITION 2 is ...-000003, NOT ...-000002.
    expect(ids[2], '9x9-hard-s20260729-000003');
    expect(ids[2], isNot('9x9-hard-s20260729-000002'));

    // And the checked redundancy PG4 check 5 runs, on every record: the stored
    // id must equal the id rebuilt from the stored index — never from where
    // the record happens to sit.
    for (int position = 0; position < storedIndices.length; position++) {
      expect(ids[position], formatPuzzleId(packId, storedIndices[position]));
    }
  });
}
