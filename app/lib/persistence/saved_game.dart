import 'package:flutter/foundation.dart';
import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE SAVED-GAME ENVELOPE — commit 1 of the persistence rung.
//
// ⛔ IT NESTS `KillerPuzzle.toJson()`; IT NEVER FLATTENS IT. `Board` has no
// `toJson` by design ("A `Board` intentionally has NO serialization. Only
// `KillerPuzzle` serializes, so a save without its cages is not expressible"),
// which is CLAUDE.md invariant #5 enforced by the type system. Copying `cells`
// and `cages` up to the top level would re-implement cage serialization here by
// hand and dissolve exactly that guarantee. The nested map is carried verbatim.
//
// ⛔ TWO INDEPENDENT SCHEMA VERSIONS, NOT ONE MERGED. This envelope owns [v];
// the nested map owns `KillerPuzzle.schemaVersion`. The engine's version already
// ships inside pool packs and is not the app's to bump — merging them would
// force an engine bump for a purely app-side field addition, and the reverse.
// Two gates, each failing loudly, is the cheaper half of that trade.
//
// ⚠️ THE POSTURE SEAM — TWO LAYERS, AND THEY ANSWER DIFFERENTLY ON PURPOSE:
//
//   INNER (engine boundary): `KillerPuzzle.fromJson`, `Cage`'s factory and the
//   `KillerPuzzle` constructor's overlap check all THROW `FormatException`.
//   Nothing here softens that; the throws are what make the outer null mean
//   something.
//
//   OUTER (app boundary): [fromJson] catches and returns null. A corrupt save
//   must never brick startup — the same posture `PrefsSeenStateStore._decode`
//   takes, and the same one Splendid's `PersistedGameState.fromJson` takes by
//   returning null. Losing a save costs one game; throwing costs the app.
// ═══════════════════════════════════════════════════════════════════════════

/// One entry on the undo or redo stack: a board and its notes at that step.
///
/// ⭐ NO CAGE STATE, MIRRORING `_GameSnapshot`. Cages are immutable for the life
/// of a puzzle — the player writes digits and notes into cells, never into a
/// cage — so a snapshot has no partition to carry. The cages live ONCE, on the
/// envelope's nested puzzle, rather than being duplicated per stack entry.
class SavedSnapshot {
  const SavedSnapshot({required this.board, required this.notes});

  final Board board;
  final List<List<Set<int>>> notes;

  Map<String, dynamic> toJson() => {
        'board': board.toCellList(),
        'notes': _notesToJson(notes),
      };
}

/// A complete in-progress game, serializable to plain JSON.
class SavedGame {
  const SavedGame({
    required this.puzzle,
    required this.difficulty,
    required this.board,
    required this.notes,
    required this.undo,
    required this.redo,
    required this.paused,
    required this.mistakeCount,
    required this.hintsRemaining,
    required this.elapsedMs,
  });

  /// Version of THIS envelope's shape. Independent of the nested puzzle's.
  static const int schemaVersion = 1;

  /// The pristine served puzzle: geometry, cages, the givens board, the
  /// solution. Never mutated by play — [board] carries what the player did.
  final KillerPuzzle puzzle;

  /// The tier, persisted as [Difficulty.name].
  ///
  /// ⚠️ IT CARRIES RESTORE WEIGHT AND IS NOT DECORATION. Rebuilding the game
  /// screen needs it, and an unparseable value means the save cannot be
  /// reconstituted — so an unknown name is a REJECTION here, not a skip.
  /// *(Splendid's restore returns false on an unparseable difficulty and clears
  /// the save; this envelope reaches the same outcome one layer earlier.)*
  final Difficulty difficulty;

  /// The PLAY board — givens plus whatever the player has entered.
  final Board board;

  /// `[row][col]` -> the pencil marks in that cell.
  final List<List<Set<int>>> notes;

  final List<SavedSnapshot> undo;
  final List<SavedSnapshot> redo;

  final bool paused;
  final int mistakeCount;
  final int hintsRemaining;

  /// Wall time spent on this board, in milliseconds.
  ///
  /// ⏸ DEFINED HERE, WRITTEN BY NOBODY YET. `_GameScreenState` holds a single
  /// `final Stopwatch`, and the offset field that the save/restore arithmetic
  /// needs (`_elapsedAtRestore`, Splendid's shape) does NOT exist yet. It is
  /// owed to the restore commit, not to this one. The field is defined now so
  /// the envelope shape is settled before anything writes through it.
  final int elapsedMs;

  Map<String, dynamic> toJson() => {
        'v': schemaVersion,
        'puzzle': puzzle.toJson(),
        'difficulty': difficulty.name,
        'board': board.toCellList(),
        'notes': _notesToJson(notes),
        'undo': [for (final s in undo) s.toJson()],
        'redo': [for (final s in redo) s.toJson()],
        'paused': paused,
        'mistakeCount': mistakeCount,
        'hintsRemaining': hintsRemaining,
        'elapsedMs': elapsedMs,
      };

  /// Rebuilds a saved game, or returns null if [json] is malformed in any way.
  ///
  /// ⛔ NULL IS THE ONLY FAILURE FORM AT THIS BOUNDARY — no exception escapes.
  /// See the posture note at the top of this file. The decode it wraps throws
  /// freely, and that is what makes a null here mean "unusable", never
  /// "partially applied".
  static SavedGame? fromJson(Map<String, dynamic> json) {
    try {
      return _decode(json);
    } catch (error) {
      debugPrint('SavedGame: unreadable save, discarding ($error)');
      return null;
    }
  }

  /// The throwing core.
  ///
  /// ⚠️ THE ORDER IS FORCED, NOT STYLISTIC. `puzzle` must decode FIRST, because
  /// every other field is validated against `puzzle.config` — a cell list's
  /// length and a note digit's range are only meaningful against a geometry,
  /// and this envelope deliberately does NOT duplicate the box dimensions the
  /// nested map already carries. *(The same forced ordering `PoolLoader._decode`
  /// records for `p` before `s`.)*
  static SavedGame _decode(Map<String, dynamic> json) {
    final version = _requireInt(json, 'v');
    if (version != schemaVersion) {
      throw FormatException(
        'Unsupported save version $version (expected $schemaVersion)',
      );
    }

    final puzzle = KillerPuzzle.fromJson(_requireMap(json, 'puzzle'));
    final config = puzzle.config;

    // ── UNRECOGNISED TIER: the right type, an unknown NAME, and it THROWS.
    //
    // ⭐ A NULL-RETURNING LOOKUP, NEVER `Difficulty.values.byName`. `byName`
    // throws `ArgumentError`, which is not a `FormatException` and would report
    // a malformed save as a programming error. The house idiom (PoolLoader's
    // availableBuckets) is a type test then a map lookup; the only difference
    // here is that an unknown name is fatal rather than skippable, because a
    // save whose tier cannot be named cannot rebuild a game screen.
    final rawDifficulty = json['difficulty'];
    if (rawDifficulty is! String) {
      throw FormatException(
        'Expected "difficulty" to be a string, got $rawDifficulty',
      );
    }
    final byName = <String, Difficulty>{
      for (final d in Difficulty.values) d.name: d,
    };
    final difficulty = byName[rawDifficulty];
    if (difficulty == null) {
      throw FormatException('Unknown difficulty "$rawDifficulty"');
    }

    return SavedGame(
      puzzle: puzzle,
      difficulty: difficulty,
      board: Board.fromList(config, _requireCells(json['board'], config)),
      notes: _requireNotes(json['notes'], config),
      undo: _requireSnapshots(json['undo'], 'undo', config),
      redo: _requireSnapshots(json['redo'], 'redo', config),
      paused: _requireBool(json, 'paused'),
      mistakeCount: _requireInt(json, 'mistakeCount'),
      hintsRemaining: _requireInt(json, 'hintsRemaining'),
      elapsedMs: _requireInt(json, 'elapsedMs'),
    );
  }
}

List<List<List<int>>> _notesToJson(List<List<Set<int>>> notes) => [
      for (final row in notes)
        [
          for (final cell in row) (cell.toList()..sort()),
        ],
    ];

Map<String, dynamic> _requireMap(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! Map) {
    throw FormatException('Expected a map at "$key", got $value');
  }
  return Map<String, dynamic>.from(value);
}

int _requireInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int) {
    throw FormatException('Expected int at "$key", got $value');
  }
  return value;
}

bool _requireBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! bool) {
    throw FormatException('Expected bool at "$key", got $value');
  }
  return value;
}

/// Validates a flat row-major cell list against [config].
///
/// ⛔ THIS EXISTS BECAUSE `Board.fromList` VALIDATES BY ASSERT, AND ASSERTS ARE
/// STRIPPED IN RELEASE AOT. Its length and range checks are `assert`s, so in a
/// release build a corrupt list would sail through and produce a silently broken
/// board. `KillerPuzzle.fromJson` guards its OWN board with an equivalent throw
/// (`_requireCellValues`) — but nothing guards the undo/redo snapshot boards,
/// which do not pass through that helper. **A corrupt snapshot must never reach
/// `Board.fromList`**, and this is the only thing standing between it and one.
List<int> _requireCells(dynamic raw, GridConfig config) {
  if (raw is! List) {
    throw FormatException('Expected a cell list, got $raw');
  }
  if (raw.length != config.totalCells) {
    throw FormatException(
      'Expected ${config.totalCells} cells, got ${raw.length}',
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

/// Validates `[row][col] -> [digits]` against [config].
///
/// ⚠️ A NOTE DIGIT'S FLOOR IS 1, NOT 0 — unlike a cell value, where 0 is the
/// empty marker. There is no such thing as a pencil mark for "empty", so a 0
/// here is corruption rather than a blank.
List<List<Set<int>>> _requireNotes(dynamic raw, GridConfig config) {
  if (raw is! List || raw.length != config.size) {
    throw FormatException('Expected ${config.size} note rows, got $raw');
  }
  final notes = <List<Set<int>>>[];
  for (final rawRow in raw) {
    if (rawRow is! List || rawRow.length != config.size) {
      throw FormatException('Expected ${config.size} note cells, got $rawRow');
    }
    final row = <Set<int>>[];
    for (final rawCell in rawRow) {
      if (rawCell is! List) {
        throw FormatException('Expected a note digit list, got $rawCell');
      }
      final cell = <int>{};
      for (final d in rawCell) {
        if (d is! int) {
          throw FormatException('Note digit must be an int, got $d');
        }
        if (d < 1 || d > config.size) {
          throw FormatException(
            'Note digit $d is out of range 1..${config.size}',
          );
        }
        cell.add(d);
      }
      row.add(cell);
    }
    notes.add(row);
  }
  return notes;
}

/// Validates one undo/redo stack.
///
/// ⛔ EVERY ENTRY IS VALIDATED, NOT SAMPLED, and a bad entry rejects the WHOLE
/// save rather than being dropped. A stack with a hole in it would let Undo walk
/// the player into a board that never existed — worse than losing the save.
/// *(This is the one place the envelope is deliberately LESS tolerant than
/// `PrefsSeenStateStore`, whose per-entry skip is right for a convenience
/// record and wrong for an undo history.)*
List<SavedSnapshot> _requireSnapshots(
  dynamic raw,
  String key,
  GridConfig config,
) {
  if (raw is! List) {
    throw FormatException('Expected "$key" to be a list, got $raw');
  }
  final snapshots = <SavedSnapshot>[];
  for (final rawEntry in raw) {
    if (rawEntry is! Map) {
      throw FormatException('Expected a $key entry map, got $rawEntry');
    }
    final entry = Map<String, dynamic>.from(rawEntry);
    snapshots.add(
      SavedSnapshot(
        board: Board.fromList(config, _requireCells(entry['board'], config)),
        notes: _requireNotes(entry['notes'], config),
      ),
    );
  }
  return snapshots;
}
