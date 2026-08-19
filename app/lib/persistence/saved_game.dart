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
    required this.isReplay,
    required this.gameStarted,
    // ⚠️ DEFAULTED, NOT `required`, AND THAT IS A DELIBERATE ASYMMETRY WITH
    // EVERY OTHER FIELD HERE. The envelope gained this field BEFORE the
    // gameplay that writes it: `GameScreen._persist` does not pass it yet, and
    // making it required would have forced that screen into this commit. 0 is
    // also exactly the decode default for a pre-v3 save, so an omitted argument
    // and an old save reconstruct the same value rather than two different ones.
    //
    // ⏸ TIGHTEN TO `required` WHEN THE GRANT LANDS — once `_persist` passes it,
    // the default stops protecting anything and starts hiding an omission.
    this.hintsGranted = 0,
    required this.elapsedMs,
  });

  /// Version of THIS envelope's shape. Independent of the nested puzzle's.
  ///
  /// ⭐ 3 SINCE THE REWARDED-HINT RUNG — [hintsGranted] joined the envelope, so
  /// the per-game cap on ad-granted hints survives a resume. Without persisting
  /// it the cap would reset on every relaunch and a player could refill it by
  /// backgrounding, which is the hole the cap exists to close.
  ///
  /// ⭐ 2 SINCE THE STATS RUNG — [isReplay] and [gameStarted] joined the
  /// envelope. ⛔ AND THE GATE IN [_decode] WAS RELAXED IN THE SAME CHANGE,
  /// WHICH IS NOT SEPARABLE FROM THE BUMP: at 1 the check was strict equality,
  /// so raising this number ALONE would have rejected every existing save
  /// before a single field was read, and `SavedGameStore.load` would then have
  /// removed the key. See [_decode].
  ///
  /// ⚠️ THE v3 BUMP NEEDED NO SUCH RELAXATION — it inherits the range gate the
  /// stats rung installed, so a v1 or v2 save still decodes. What it adds is one
  /// more version-branched default in [_decode], following that rung's shape.
  static const int schemaVersion = 3;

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

  /// Rewarded-ad hints GRANTED this game — the anti-farm counter, not a budget.
  ///
  /// ⛔ IT COUNTS UP AND IS NEVER SPENT, WHICH IS WHAT MAKES IT DIFFERENT FROM
  /// [hintsRemaining]. That field is a balance the player draws down; this one
  /// is a tally of how many the ad path has added, and it only ever rises. The
  /// per-game ceiling is checked against THIS value, so spending a granted hint
  /// does not buy another grant.
  ///
  /// ⛔ IT IS PERSISTED FOR ONE REASON: A CAP THAT RESET ON RESUME WOULD NOT BE
  /// A CAP. Left in memory only, a player could background the app and reopen it
  /// to refill the allowance indefinitely. That is why adding it is a schema
  /// change rather than a screen-local field.
  ///
  /// ⚠️ ITS WRITER DOES NOT EXIST YET. `GameScreen._persist` does not pass this
  /// and `_restoreFromSnapshot` does not read it; both land with the gameplay
  /// wiring. Until then every save carries the constructor default, 0 — which is
  /// also what a pre-v3 save decodes to, so the two paths agree.
  final int hintsGranted;

  /// True when this run MAY NOT SET A BEST TIME — a replay OR a reset.
  ///
  /// ⚠️ THE NAME IS NARROWER THAN THE MEANING, AND THAT IS A KNOWN COST. This
  /// read *"True when this game is a REPLAY of a board the player has already
  /// seen — the game-over dialog's 'Play this again'"*, which was the whole
  /// truth until P4c (`f8fc5bd`) gave `Settings > Reset current game` the same
  /// flag. **Both paths run through `_restartAttempt`, both set it, and both
  /// therefore reach `recordGameCompleted` with `eligibleForBestTime: false`.**
  ///
  /// ⛔ THE KEY STAYED `isReplay` DELIBERATELY: renaming it is a SCHEMA change
  /// (this envelope is at v2 and every shipped save carries the old key), and a
  /// bump plus a decode branch buys nothing behavioural. **The alternative —
  /// a separate `ineligibleForBestTime` field — was considered and declined for
  /// exactly that cost.**
  ///
  /// ⚠️ WHAT THE TWO PATHS DO NOT SHARE IS THE STARTED GATE: a replay re-arms
  /// `_gameStarted` (its first digit counts a new game), a reset does not (the
  /// game was already counted). That difference is NOT carried here — it lives
  /// in [gameStarted], which is why both fields ride the envelope.
  ///
  /// ⛔ IT RIDES THE ENVELOPE SO A RESUMED REPLAY STAYS A REPLAY. Without it the
  /// flag dies at the background boundary: the player replays a lost board,
  /// enters a digit, backgrounds, resumes, wins — and that run is scored as a
  /// fresh game, free to take a best time on a board it had already seen.
  /// **The same now holds for a reset that is backgrounded and resumed.**
  /// *(Splendid persists the same field for the same reason, from its own v4,
  /// and its restore is what it calls the gap-closing line.)*
  ///
  /// ⭐ ITS READER EXISTS AND IS SINGULAR. This read *"⏸ WRITTEN AND READ BACK,
  /// WITH NO CONSUMER YET"* — the stats write landed, and `_checkWin`'s
  /// `eligibleForBestTime: !isReplay` is the one and only place it is read.
  final bool isReplay;

  /// True once the player has entered their first DIGIT in this session.
  ///
  /// ⛔ PERSISTED SO THE RESTORE CAN BE HONEST, AND THAT IS THE WHOLE REASON THE
  /// FIELD EXISTS. `_restoreFromSnapshot` used to force `_gameStarted = true` on
  /// every resume, so a save carrying only pencil marks — which `_persist`
  /// legitimately writes, since it is not gated on that flag — came back already
  /// "started". The first real digit then never armed the once-per-game gate,
  /// and the game could complete having never been counted as started.
  /// *(Splendid restores its own `gameStarted` from the snapshot rather than
  /// forcing it, which is why it does not have this failure.)*
  final bool gameStarted;

  /// Wall time spent on this board, in milliseconds.
  ///
  /// ⭐ WRITTEN AND READ BACK SINCE THE PERSISTENCE RUNG'S RESTORE COMMIT.
  /// ⚠️ THIS READ *"DEFINED HERE, WRITTEN BY NOBODY YET … the offset field that
  /// the save/restore arithmetic needs (`_elapsedAtRestore`, Splendid's shape)
  /// does NOT exist yet. It is owed to the restore commit, not to this one."*
  /// That commit landed: the offset field exists, `_persist` writes
  /// `_stopwatch.elapsed + _elapsedAtRestore` through here, and
  /// `_restoreFromSnapshot` seeds it back.
  ///
  /// ⛔ THE ORIGINAL REASONING IS KEPT BECAUSE IT IS STILL WHY THE FIELD IS
  /// SHAPED THIS WAY: defining it before anything wrote through it is what
  /// settled the envelope in one commit instead of two.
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
        'hintsGranted': hintsGranted,
        'isReplay': isReplay,
        'gameStarted': gameStarted,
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
    // ── THE VERSION GATE — A RANGE, AND IT WAS STRICT EQUALITY UNTIL THE STATS
    // RUNG ────────────────────────────────────────────────────────────────────
    //
    // ⛔ THE RELAXATION IS LOAD-BEARING, NOT TIDYING, AND IT IS NOT SEPARABLE
    // FROM THE VERSION BUMP. Under `!=` a bump to 2 rejects every v1 save
    // BEFORE a single field is read; [fromJson] then returns null, and
    // `SavedGameStore.load` treats a null as corrupt and REMOVES the key. A
    // player's in-progress board would be silently deleted on the first launch
    // after the bump — to avoid writing two values that are already known.
    //
    // ⚠️ IT STILL FAILS LOUDLY ON EVERYTHING IT CANNOT READ: an unknown version,
    // and a NEWER one (a save written by a later build and read by an older
    // one, where the fields this decode requires may mean something else).
    // **What it stops doing is failing on a version it knows how to migrate.**
    // The file header's "two gates, each failing loudly" still holds; this gate
    // now distinguishes "cannot read" from "older shape".
    final version = _requireInt(json, 'v');
    if (version < 1 || version > schemaVersion) {
      throw FormatException(
        'Unsupported save version $version (expected 1..$schemaVersion)',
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
      // ── THE TWO FIELDS THE STATS RUNG ADDED, DECODED BY VERSION ────────────
      //
      // ⛔ v1 PREDATES THEM AND GETS DEFAULTS THAT ARE THE HONEST
      // RECONSTRUCTION OF WHAT SUCH A SAVE ALREADY MEANT, NOT A GUESS: it
      // cannot have been a replay, because nothing could flag one; and `true`
      // is exactly the value its own restore forced. A v1 save therefore
      // resumes precisely as it did before the bump.
      //
      // ⛔ AT v2 BOTH ARE REQUIRED and go through the THROWING `_requireBool`,
      // so a corrupt NEW save that lost a key still fails loudly instead of
      // quietly reading as a fresh, never-started game. **That asymmetry is the
      // point of gating on the version rather than on key-absence** — absence
      // alone cannot tell an old save from a damaged new one.
      isReplay: version >= 2 ? _requireBool(json, 'isReplay') : false,
      gameStarted: version >= 2 ? _requireBool(json, 'gameStarted') : true,
      // ── THE FIELD THE REWARDED-HINT RUNG ADDED, DECODED BY VERSION ─────────
      //
      // ⛔ THE SAME SHAPE AS THE TWO ABOVE, AND FOR THE SAME REASONS. A pre-v3
      // save gets 0, which is the honest reconstruction rather than a guess: no
      // save written before this version could have granted a rewarded hint,
      // because nothing could grant one. So an old game resumes with a FULL cap
      // — correct, and not farmable.
      //
      // ⛔ AT v3 IT IS REQUIRED and goes through the THROWING `_requireInt`, so
      // a corrupt NEW save that lost the key — or carries a string, a null or a
      // double — fails loudly instead of quietly reading as a game with no
      // grants and a full allowance. **That asymmetry is the point of gating on
      // the version rather than on key-absence**, exactly as the stats rung's
      // note above says: absence alone cannot tell an old save from a damaged
      // new one.
      hintsGranted: version >= 3 ? _requireInt(json, 'hintsGranted') : 0,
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
