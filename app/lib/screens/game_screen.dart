// The game screen — it renders a served puzzle, plays, and ends.
//
// Selection, digits, notes, erase and undo/redo drive the board; a completed
// correct grid wins, accumulated mistakes lose, and a hint fills from the
// solution.
//
// ⛔ THE WIN DIALOG LEADS OUT — "New Game" pops back to the selection screen and
// "Close" dismisses onto the finished board; THE GAME-OVER DIALOG CARRIES AN
// IN-PLACE REPLAY ACTION that restarts this puzzle instead. ⚠️ THIS READ "THE
// WIN DIALOG IS DISMISS-ONLY … terminal navigation is absent from both dialogs",
// which that action retired. What is still absent is a new-game exit from the
// GAME-OVER dialog. ⭐ THIS READ "`_persist()` is call-wired but body-empty, so
// nothing here survives a relaunch" — THE PERSISTENCE RUNG FALSIFIED IT:
// `_persist` has a body, every mutating path saves, and a resumed game comes
// back with its board, notes, stacks, counters and clock. What is still absent
// is the game-over dialog's new-game exit, which is named at its own site.
//
// COPY-ADAPTED from Splendid's `GameScreen` / `_GameScreenState` (its
// app/lib/main.dart), per docs/TRANSFER_MANIFEST.md — but under the
// copy-as-scaffold discipline rather than copy-clean, because Splendid
// interleaves ads, analytics, stats, settings, the timer and confetti INTO its
// input path. The structure transfers; those do not. See GAME_SCREEN_DESIGN.md
// §8.1 for the exclusion set.
//
// ⭐ THE INPUT SURFACE WAS MOUNTED-BUT-HIDDEN IN G3b AND IS LIVE NOW, and the
// order matters: the board is `AspectRatio(1)` inside a `Flexible`, so its side
// is min(availableWidth, availableHeight), and on a height-bound device the pad
// and control row are part of what sets it. G3b mounted them at full height
// under a `Visibility(maintainSize:)` so the board would be the SAME SIZE once
// they went live. G3d removed that wrapper and wired the callbacks into the SAME
// widgets — it did not re-compose them. `kBoardSideAtSE` in the test suite is
// what holds that: ⛔ if it ever goes red, find what changed the board size.
// Never re-pin the number.

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

// ⛔ THE SEAM, NOT THE SDK. This screen imports the `analytics` GLOBAL and must
// NEVER import firebase_analytics — the indirection exists so gameplay code has
// exactly one thing to talk to, and so consent can be revoked in one place
// rather than at four call sites (analytics_service.dart's header).
// ⛔ THE `ads` GLOBAL ONLY — this screen builds no `AdRequest` and names no ad
// unit id. Both of those live behind `AdService`, which is the seam's whole
// point (`ad_service.dart`'s header: the interface IS the gate).
import '../ads/ad_service.dart';
import '../analytics/analytics_service.dart';
import '../app_background.dart';
import '../auth/user_scope.dart';
import '../board/cage_perimeter.dart';
import '../board/sudoku_grid.dart';
import '../auth/auth_service.dart';
import '../persistence/saved_game.dart';
import '../persistence/saved_game_store.dart';
import '../settings/game_settings_store.dart';
import '../stats/stats_store.dart';
import 'game_controls.dart';
import 'settings_screen.dart';
import 'number_pad.dart';
import 'win_confetti.dart';

/// The win applause, named RELATIVE to the `assets/` prefix [AssetSource]
/// prepends — so this resolves to `assets/sounds/applause.mp3`.
///
/// ⛔ DO NOT WRITE THE `assets/` PREFIX HERE. It would resolve to
/// `assets/assets/sounds/applause.mp3`, which fails at play time and nowhere
/// earlier — and [_playApplause] swallows that failure, so the only symptom
/// would be a silent win.
const _kApplauseAsset = 'sounds/applause.mp3';

/// One undo/redo entry: a deep copy of the board and the notes.
///
/// ⭐ NO CAGE STATE, AND THAT IS CORRECT (§2.3). Cages are immutable for the life
/// of the puzzle — the player writes digits and notes into cells, never into a
/// cage — so a snapshot has no partition to copy and `_pushUndo` does not
/// deep-copy one.
class _GameSnapshot {
  const _GameSnapshot(this.board, this.notes);

  final Board board;
  final List<List<Set<int>>> notes;
}

/// Plays one already-served puzzle.
///
/// ⛔ IT RECEIVES; IT DOES NOT SERVE. There is no generation path and no
/// `PoolLoader` here. On-device generation is not a v1 feature — a single 9x9
/// givens-free uniqueness call runs 4-22 s — so Splendid's `_initFresh`
/// synchronous-generation fallback is deliberately NOT ported (invariant #8,
/// GAME_SCREEN_DESIGN.md §5.1). A per-tap loader in the screen would also
/// rebuild the manifest and a tier index — up to 81 asset reads for 6x6-hard —
/// on every single game.
class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.puzzle,
    required this.solution,
    required this.difficulty,
    this.showErrors = true,
    this.timerVisible = true,
    this.sameNumberHighlight = true,
    this.mistakeLimit = 3,
    this.hintBudget = 3,
    this.resumeFrom,
    this.userScope,
    this.accountEmail,
  });

  /// The signed-in account's email, forwarded to [SettingsScreen] when the gear
  /// is tapped. **Tests only** — production passes nothing and it resolves
  /// through [AuthService] at the tap.
  ///
  /// ⛔ IT EXISTS BECAUSE `SettingsScreen.initState` READS
  /// `FirebaseAuth.instance`, WHICH THROWS WITH NO FIREBASE APP. Same seam,
  /// same shape and same reason as `SelectionScreen.accountEmail`: supplied
  /// means test, null means production.
  ///
  /// ⚠️ THIS IS THE **SECOND** IDENTITY VALUE ON THIS SCREEN ([userScope] is the
  /// first), AND IT ARMS A TRIGGER WITHOUT FIRING IT. CLAUDE.md's
  /// identity-accretion rule collapses these into ONE identity object at the
  /// THIRD — so **whoever adds a third must do that collapse rather than
  /// threading another parameter through the same pushes.** Recorded here
  /// because this is the commit that made the count two.
  final String? accountEmail;

  /// The account whose saved game and statistics this screen writes. **Tests
  /// only** — production reaches this screen through `SelectionScreen`, which
  /// threads its own already-resolved scope in.
  ///
  /// ⛔ OPTIONAL, NOT REQUIRED, AND THAT IS LOAD-BEARING RATHER THAN
  /// CONVENIENT: `game_settings_store_test.dart` CONSTRUCTS a `GameScreen` and
  /// never pumps it, purely to read its defaulted fields. A required parameter
  /// would force an edit there for a screen that never mounts, never runs
  /// `initState`, and so never resolves a scope at all.
  final String? userScope;

  /// The served puzzle: geometry, cages, and the pristine givens board.
  final KillerPuzzle puzzle;

  /// ⚠️ NON-NULL BY CONSTRUCTION, WHICH IS THE POINT (§4.1(iii)).
  /// `KillerPuzzle.solution` is nullable on the type — the generator legitimately
  /// produces puzzles without one — but `PoolLoader._decode` requires the
  /// record's `s` and throws rather than serving a solution-less puzzle. The
  /// guarantee is enforced ONCE, at that seam, so this screen carries no
  /// nullable-solution path anywhere.
  ///
  /// ⏸ STILL NOT READ. It is the mistake channel's input and arrives with G4.
  final Board solution;

  /// The tier, for the status header's label and (later) the stats key.
  final Difficulty difficulty;

  /// ⛔ RESOLVED BY THE CALLER, NEVER LOADED HERE (§10 items 3 and 4).
  /// `SelectionScreen._onPlay` reads `GameSettingsStore` on every tap and
  /// threads all three in (SET2) — Splendid's shape, for Splendid's stated
  /// reason: `initState` seeds `_hintsRemaining` from [hintBudget]
  /// SYNCHRONOUSLY, so an async load inside this screen would race its own
  /// fresh-init.
  ///
  /// ⚠️ THE DEFAULTS ARE WHAT A CALLER THAT OMITS THEM GETS, NOT WHAT A GAME
  /// RUNS ON. On the product path `_onPlay` always passes resolved values, and
  /// `GameSettingsStore.load()` is total — it falls back per field rather than
  /// returning nothing — so these literals are reachable only from a caller
  /// that leaves them out, which today means tests. They are pinned equal to
  /// `GameSettings`' own defaults by a test that CONSTRUCTS this widget and
  /// asks it (`game_settings_store_test.dart`), not by a literal-vs-literal
  /// assertion.
  ///
  /// ⚠️ ALL THREE ARE CONSUMED, AND HAVE BEEN SINCE G4 — this comment claimed
  /// otherwise until SET2. [showErrors] gates the ink through `SudokuGrid`;
  /// [mistakeLimit] drives `_checkLoss`, the status table and the game-over
  /// dialog; [hintBudget] seeds `_hintsRemaining` in `initState` and is the
  /// status table's denominator.
  final bool showErrors;

  /// Whether the header renders the clock. ⚠️ DISPLAY ONLY — the `Stopwatch`
  /// and its tick run either way, because tracking is what a best time needs
  /// and it must not depend on whether the player is shown the number.
  final bool timerVisible;

  /// Whether selecting a filled cell tints the other cells holding that digit.
  final bool sameNumberHighlight;

  final int mistakeLimit;
  final int hintBudget;

  /// A saved game to resume, or null for a fresh one.
  ///
  /// ⛔ NULLABLE AND NOT REQUIRED, WHICH IS WHAT KEEPS THE FRESH PATH THE DEFAULT.
  /// Every existing caller — `SelectionScreen._onPlay`, every test — omits it and
  /// gets exactly the behaviour it had before commit 4.
  ///
  /// ⚠️ THE BUDGETS ABOVE ARE IGNORED ON THIS PATH. [_restoreFromSnapshot] takes
  /// `hintsRemaining` from the snapshot, so a resumed game keeps the budget it
  /// STARTED with even if the settings screen has since changed it. Splendid
  /// records the same rule at its own `resumeFrom`.
  final SavedGame? resumeFrom;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

/// TWO MIXINS: `SingleTickerProviderStateMixin` for [_shakeController] (which
/// G3d now actually fires), and `WidgetsBindingObserver` for the lifecycle
/// split (see the block below).
///
/// `WidgetsBindingObserver` IS MIXED IN. `didChangeAppLifecycleState` drives the
/// lifecycle split: autosave-on-`inactive` via [_persist], anti-cheat
/// pause-on-`paused` via [_onPause], both gated on [_gameStarted]. Returning from
/// background does NOT auto-resume — the game stays paused with the overlay up
/// (deliberate anti-cheat, per docs/lifecycle_observer_prediction.md).
///
/// ⭐ AND AHEAD OF ALL OF IT SITS THE REWARDED-AD GUARD, which returns early
/// while [_rewardedAdShowing] so an ad's Activity transition is never read as the
/// player leaving. The seen-state flush is NOT here: it belongs to
/// `SelectionScreen`, which owns that store.
///
/// ⚠️ THIS BLOCK USED BARE COMMIT NUMBERS ("commit 3", "commit 4", "commit 5"),
/// AND THEY WERE AMBIGUOUS: the persistence rung and the AdMob rung each have a
/// commit 3 and a commit 5, so the same words named different changes. Features
/// are named directly instead.
class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // ── Immutable inputs: GETTERS, never copied fields ────────────────────────
  //
  // ⭐ ONE SOURCE FOR EACH, WHICH IS ALSO WHAT KEEPS THE PORT CHEAP. Splendid
  // copies `_config = widget.config` in `initState` because its geometry arrives
  // as its own parameter; Killer's arrives inside the puzzle, so a stored copy
  // would be a second source that could disagree. `GridPainter` already derives
  // its `config` from `puzzle.config` for exactly this reason.
  KillerPuzzle get _puzzle => widget.puzzle;
  GridConfig get _config => _puzzle.config;

  // ── The THREE display settings: FIELDS, seeded from `widget` and re-read ────
  //
  // ⭐ THEY BECAME FIELDS AT P4b, AND `_showErrors` WAS A GETTER UNTIL THEN
  // (`bool get _showErrors => widget.showErrors;`). A pushed settings route
  // writes `GameSettingsStore`; `widget.*` cannot change, because the route is
  // not rebuilt — so a gear over a getter would offer a control that silently
  // does nothing until the next game, which is exactly the objection that kept
  // the gear off this screen in the first place. [_openSettings] re-reads these
  // three on return.
  //
  // ⛔ EXACTLY THREE, AND THE OTHER TWO ARE NOT AN OVERSIGHT. `mistakeLimit` and
  // `hintBudget` stay `widget.` reads because P4a FREEZES them mid-game: this
  // screen seeds `_hintsRemaining` at construction, so a re-read could not reach
  // the running board and would only desynchronise the status table from the
  // budget the game is actually being played at. *(Splendid re-applies exactly
  // the same set — its four minus the `soundEnabled` Killer does not have.)*
  //
  // ⛔ SEEDED IN `initState` BEFORE THE RESTORE FORK, NOT IN [_initFresh], WHICH
  // ONLY THE FRESH PATH CALLS. A resumed game needs them too, and they are
  // DISPLAY settings that belong to the session rather than to the save — the
  // envelope carries none of them.
  late bool _showErrors;
  late bool _timerVisible;
  late bool _sameNumberHighlight;

  /// "Easy", "Medium", "Hard" — Splendid's derivation, ported.
  String get _difficultyLabel {
    final n = widget.difficulty.name;
    return n[0].toUpperCase() + n.substring(1);
  }

  // ── Screen-owned state ────────────────────────────────────────────────────

  /// The player's in-progress grid.
  ///
  /// ⭐ A COPY, NOT `_puzzle.board` MUTATED IN PLACE (§1.2). `GridPainter`'s
  /// `shouldRepaint` omits `puzzle` on the stated grounds that it is "immutable
  /// for the life of a game"; mutating the served board would make that
  /// rationale false. `_puzzle.board` therefore stays the pristine givens grid.
  ///
  /// ⚠️ NOT `final`, AND UNDO IS WHY. `_undo`/`_redo` REBIND this to a snapshot's
  /// board rather than copying values into the existing one — Splendid's shape,
  /// ported. Nothing depends on the reference's identity: `shouldRepaint` reads
  /// `_boardVersion`, not the board.
  late Board _board;

  /// Which cells came with the puzzle, captured at serve.
  ///
  /// ⚠️ NOT DERIVABLE LATER even though [_board] is a copy — the widget's own
  /// contract says so, and depending on this screen's copy discipline to make it
  /// derivable would couple that contract to a caller's implementation detail.
  late final List<List<bool>> _isGiven;

  /// ⚠️ NOT `final`, for the same reason as [_board]: undo/redo rebind it.
  late List<List<Set<int>>> _notes;

  /// The base cage outline, derived ONCE from immutable data (§6).
  late final List<PerimeterEdge> _cageRuns;

  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;

  /// The win celebration's controller — owned here, rendered by [WinConfetti].
  ///
  /// ⛔ CONSTRUCTED UNCONDITIONALLY, EVEN UNDER REDUCE-MOTION. The gate is on
  /// the MOUNT (see `build`), never on this field or on [ConfettiController.play].
  /// A controller nothing listens to is inert, and gating its construction would
  /// push a nullable through `initState`, `dispose` and [_checkWin] to save
  /// nothing.
  late final ConfettiController _confettiController;

  /// The applause player, built at the FIRST win and never before.
  ///
  /// ⛔ NULLABLE AND LAZY — THE EXACT INVERSE OF [_confettiController] ABOVE,
  /// AND THE REASONING DOES NOT TRANSFER. A [ConfettiController] nothing listens
  /// to is inert; an [AudioPlayer] opens a platform channel the moment it is
  /// constructed. Lazy construction is what keeps every game that is never won
  /// off audio entirely — measured, not assumed: a throwaway probe drove a
  /// non-winning screen and counted zero players constructed.
  AudioPlayer? _applausePlayer;

  /// False once applause has failed; it is never retried after that.
  ///
  /// ⚠️ THIS EARNS ITS KEEP BECAUSE OF REPLAY. The game-over dialog restarts
  /// this same puzzle, so one [State] can reach [_checkWin] more than once —
  /// without the flag a dead speaker would be retried on every win.
  bool _audioReady = true;

  (int, int)? _selected;

  /// Notes mode — the [NotesToggle]'s state, owned here because the toggle is
  /// stateless and reports rather than remembers.
  bool _notesMode = false;

  /// ⛔ THE MONOTONIC REPAINT PROXY, AND THE ONLY THING THAT DIRTIES THE PAINTER
  /// (§2.5). `Board` is mutable and mutated in place, so `old.board != board` can
  /// never fire in `shouldRepaint` — the reference is identical across a move.
  /// EVERY mutating `setState` bumps this, without exception. A mutable
  /// structure that does not produces a silently stale board, not a crash.
  int _boardVersion = 0;

  /// The cell the shake animation is anchored to, or null.
  (int, int)? _shakingCell;

  /// True once the player has entered their first DIGIT (§2.4) — not on opening
  /// the puzzle, and ⚠️ NOT on a note (the gate sits below the notes branch,
  /// deliberately).
  ///
  /// ITS CONSUMERS ARE G4's stats "started" event, the abandon-confirm dialog,
  /// AND [didChangeAppLifecycleState], which will neither save nor pause an
  /// unstarted game. ⛔ THAT HANDLER'S REWARDED-AD GUARD RUNS **BEFORE** THIS
  /// GATE, so a mid-ad `resumed` still releases the clock freeze on a game this
  /// flag has never armed. ⚠️ By the rule above that INCLUDES a notes-only
  /// game: notes alone do not arm this, so backgrounding a board carrying only
  /// pencil marks writes nothing. It is armed in `_onDigit` because the arming is
  /// a mutation-path rule, and retrofitting it later would mean re-reading that
  /// method's branch structure to find the one correct line.
  bool _gameStarted = false;

  /// True when this game is a REPLAY — [_onPlayAgain] has restarted the board
  /// the player has already seen.
  ///
  /// ⛔ TWO WRITE SITES, AND BOTH ARE LEGITIMATE: [_onPlayAgain] sets it, and
  /// [_restoreFromSnapshot] restores it, so a replay that is backgrounded and
  /// resumed comes back AS a replay. *(Splendid's field carries the same pair
  /// and names its restore as the second one.)* ⚠️ A DESIGN THAT ALLOWS ONLY THE
  /// FIRST IS DESCRIBING SPLENDID BEFORE ITS OWN v4, and ships the hole that
  /// second site exists to close.
  ///
  /// ⛔ NOTHING CLEARS IT, AND THAT IS CORRECT RATHER THAN AN OVERSIGHT. Once
  /// this board has been replayed, every later completion on this [State] is a
  /// completion of a board the player has already seen. A genuinely fresh game
  /// is a fresh screen. *(Splendid needs a clearing write only because its reset
  /// serves a SECOND caller — Settings > "Reset current game" — which Killer
  /// does not have.)*
  ///
  /// ⏸ NO READER YET. Its only consumer is the best-time eligibility gate,
  /// which arrives with the stats write; until then it is written, persisted and
  /// read back, which is what lets that behaviour be pinned in advance.
  bool _isReplay = false;

  /// Whether the completion just recorded set a NEW best time for this
  /// (geometry, tier).
  ///
  /// ⛔ IT IS THE VALUE `StatsStore.recordGameCompleted` RETURNED, STORED
  /// VERBATIM AND NEVER RE-DERIVED. That method decides the stored best and the
  /// returned bool in one expression, so this field cannot disagree with what is
  /// on disk — and a second comparison here, against a record read back, is
  /// exactly the defect that shape exists to make impossible.
  ///
  /// ⚠️ ONLY MEANINGFUL WHILE THE COMPLETION DIALOG IS UP. It is assigned
  /// immediately before that dialog is raised and reset by [_onPlayAgain]; no
  /// other path reads it.
  bool _isNewBestTime = false;

  /// The game is over, one way or the other.
  ///
  /// ⛔ DECLARED WITH THEIR WRITERS, WHICH IS WHY THEY DID NOT EXIST BEFORE.
  /// G3b deliberately left these out rather than shipping writerless fields: a
  /// field nothing assigns reads as a working guard while guarding nothing —
  /// the same trap a silent `_persist()` would be — and `prefer_final_fields`
  /// would have forced the absurd `final bool _completed = false`.
  /// [_checkWin] and [_checkLoss] are the only writers.
  bool _completed = false;
  bool _failed = false;

  /// The player has paused. The board is hidden and input is refused.
  ///
  /// ⛔ NOT A TERMINAL STATE, AND IT SITS HERE ONLY BECAUSE IT READS LIKE ONE.
  /// [_completed] and [_failed] are absorbing — nothing clears them — while this
  /// flips both ways, so a guard written as `_completed || _failed || _paused`
  /// is a guard against "input is refused right now", NOT against "the game is
  /// over". Anything that must fire once per finished game keys off the other
  /// two.
  ///
  /// ⭐ PERSISTED, AND THIS READ "IN-SESSION, DELIBERATELY NOT PERSISTED …
  /// Killer has no save at all yet". The persistence rung falsified all of it:
  /// `SavedGame` carries `paused`, and `_restoreFromSnapshot` seeds this field
  /// from the snapshot, so a game paused when it was backgrounded comes back
  /// paused — which is the same reason Splendid ships `paused` in its own save
  /// (its persisted_game_state.dart). It landed with resume, alongside elapsed,
  /// exactly as this comment predicted it would.
  ///
  /// ⭐ AND THE LIFECYCLE AUTO-PAUSE EXISTS. This read "NO LIFECYCLE AUTO-PAUSE.
  /// `WidgetsBindingObserver` is still not mixed in … backgrounding the app does
  /// NOT pause the game and the clock keeps running." The observer is mixed in
  /// as of the persistence rung: `didChangeAppLifecycleState` runs `_onPause` on
  /// `AppLifecycleState.paused`, so backgrounding a started game DOES pause it
  /// and freeze the clock. ⚠️ The manual button remains the other way in — the
  /// two share `_onPause` rather than duplicating a pause path.
  bool _paused = false;

  /// Wrong digits placed this game — the LOSS channel.
  ///
  /// ⛔ THIS IS NOT THE CONFLICT CHANNEL. See [_onDigit]: a mistake is
  /// "disagrees with the solution"; a conflict is "repeats within a unit". They
  /// are independent signals and must not be wired to each other.
  int _mistakeCount = 0;

  /// ⚠️ `late`, AND SEEDED IN `initState` — NOT a field initializer. A field
  /// initializer has no `this`, so it cannot read `widget.hintBudget`.
  late int _hintsRemaining;

  /// Rewarded-ad hints GRANTED this game — the anti-farm counter.
  ///
  /// ⛔ IT COUNTS UP AND IS NEVER SPENT, WHICH IS THE WHOLE DIFFERENCE FROM
  /// [_hintsRemaining]. That one is a balance the player draws down; this is a
  /// tally of how many the ad path has added. The per-game ceiling is checked
  /// against THIS value, so spending a granted hint does not buy another grant.
  ///
  /// ⛔ IT IS SEEDED ON BOTH PATHS, AND THE SYMMETRY IS THE CORRECTNESS
  /// PROPERTY. `_initFresh` sets 0; `_restoreFromSnapshot` takes the snapshot's.
  /// Seeding only one would let a resume arrive with a cap that disagrees with
  /// what the player actually spent — in the resume direction, a farmable one.
  late int _hintsGranted;

  /// The per-game ceiling on ad-granted hints.
  ///
  /// ⛔ WITHOUT IT THE OFFER IS UNLIMITED: nothing stops a player watching
  /// rewarded ads back to back until the board is effectively solved for them,
  /// which makes the hint budget — and the mistake limit it partners —
  /// meaningless. 2 matches the port source.
  ///
  /// ⚠️ A NAMED CONST, NEVER A BARE LITERAL AT THE GATE. It is read at three
  /// sites (the button's gate, the grant's re-check, and both preload gates), and
  /// three literals would be three chances to disagree.
  static const _kMaxRewardedHintsPerGame = 2;

  /// True from just before a rewarded ad is handed to the SDK until it is off
  /// screen.
  ///
  /// ⛔ DELIBERATELY NOT [_paused]. That flag drives the anti-cheat overlay and
  /// blocks digit entry, neither of which belongs on a player who CHOSE to watch
  /// an ad — they would come back to a "Tap to resume" wall they never asked
  /// for. This one only freezes the clock.
  ///
  /// ⭐ IT HAS TWO JOBS, AND THE SECOND IS NOW WIRED. This read "ITS SECOND JOB
  /// IS NOT WIRED YET ... the NEXT commit". Besides freezing the clock around the
  /// ad, it is the FIRST thing [didChangeAppLifecycleState] reads: on Android a
  /// fullscreen ad presents in `google_mobile_ads`' own Activity, so that handler
  /// fires mid-ad and would otherwise read the ad as the player leaving. See the
  /// guard's own comment for why it sits above the `_gameStarted` gate.
  bool _rewardedAdShowing = false;

  final List<_GameSnapshot> _undoStack = [];
  final List<_GameSnapshot> _redoStack = [];

  // ── The clock ─────────────────────────────────────────────────────────────
  //
  // ⭐ THE CLOCK PERSISTS, AND THIS BANNER READ THE OPPOSITE: "IN-SESSION ONLY.
  // Nothing here is persisted, `_persist()` is untouched, and there is no
  // `elapsedMs` anywhere … a backgrounded game keeps counting." All four claims
  // were falsified by the persistence rung.
  //
  // As built: `_persist` writes `elapsedMs` as `_stopwatch.elapsed +
  // _elapsedAtRestore`, `_restoreFromSnapshot` seeds that offset back, and the
  // observer pauses the game on `AppLifecycleState.paused` — so a backgrounded
  // game stops counting rather than running on. ⚠️ The offset exists BECAUSE
  // `_stopwatch` is `final`: see [_elapsedAtRestore] for why that is the design
  // rather than a workaround.

  /// Wall time spent on this board, started on MOUNT.
  ///
  /// ⚠️ ON MOUNT, NOT ON THE FIRST MOVE — Splendid's behaviour, ported. It
  /// therefore DISAGREES with [_gameStarted], which arms on the first digit
  /// (§2.4): a player who opens a board and stares at it is not "started" for
  /// stats but is accumulating time. The two answer different questions and
  /// must not be wired to each other.
  final Stopwatch _stopwatch = Stopwatch();

  /// The account every store call on this screen is scoped to.
  ///
  /// ⛔ RESOLVED ONCE IN `initState` AND HELD — deliberately NOT a getter
  /// re-evaluated at each of the five call sites, which is the port source's
  /// shape. Two reasons, both specific to this screen:
  ///
  ///   OBSERVABILITY  four of the five call sites are async and three are
  ///                  `unawaited`. A scope resolved there would throw into a
  ///                  discarded future, and the suite would stay green. Resolved
  ///                  in `initState` it throws where `pumpWidget` rethrows it.
  ///   CORRECTNESS    a game outlives a sign-out: this screen is pushed ABOVE
  ///                  `AuthGate`, so signing out elsewhere leaves it mounted
  ///                  while `currentUser` goes null. A re-evaluated getter would
  ///                  start writing this player's board and stats into
  ///                  `kGuestScope` mid-game.
  late final String _scope;

  /// Elapsed time carried in from a RESUMED session.
  ///
  /// ⛔ THIS FIELD EXISTS BECAUSE [_stopwatch] IS `final`, AND THAT IS THE WHOLE
  /// DESIGN. Splendid's is `late Stopwatch` and its restore REASSIGNS it
  /// (`_stopwatch = Stopwatch()`, its main.dart:816) — uncopyable here. Killer
  /// keeps one stopwatch for the life of the screen, mutated in place, and
  /// carries restored time in this offset instead.
  ///
  /// ⛔ EVERY READ OF ELAPSED IS `_stopwatch.elapsed + _elapsedAtRestore`. There
  /// are FOUR: the tick ([_startTicker]), the freeze ([_stopClock]), the replay
  /// zero ([_restartClock]) and the save ([_persist]). Miss one and the displayed
  /// time and the saved time disagree.
  Duration _elapsedAtRestore = Duration.zero;

  /// Drives [_elapsed] once a second. Null once the clock has been stopped.
  Timer? _ticker;

  /// What the header's clock reads.
  ///
  /// ⛔ A NOTIFIER, AND THE TICK MUST NEVER BE A `setState` — THIS IS THE ONE
  /// PLACE KILLER DELIBERATELY DIVERGES FROM SPLENDID'S TIMER. Splendid's
  /// periodic callback is `setState(() {})` with an empty body (its
  /// app/lib/main.dart:766-768 and three sibling sites), which rebuilds the
  /// WHOLE screen subtree every second to advance two digits. Killer cannot
  /// afford that: `GridPainter` repaints a cage board — perimeter runs, sum
  /// labels, notes and two conflict channels — against Splendid's flat grid.
  ///
  /// ⭐ WHAT REBUILDS ON A TICK, EXACTLY: the `ValueListenableBuilder` in the
  /// header centre slot, and nothing else. `SudokuGrid`, `GridPainter`, the
  /// control row and the number pad are all outside that builder and none of
  /// them listens to this, so a tick cannot reach them. `_boardVersion` is
  /// untouched by the clock, so even a stray board rebuild could not repaint.
  final ValueNotifier<Duration> _elapsed = ValueNotifier(Duration.zero);

  @override
  void initState() {
    super.initState();
    // ⛔ FIRST, BEFORE ANY PATH THAT COULD TOUCH A STORE. Resolved here it
    // throws synchronously out of `initState` if it cannot be resolved, so
    // `pumpWidget` rethrows and the failure is impossible to miss. Resolved
    // lazily at the first store call it would surface inside an async, often
    // `unawaited`, path where a swallowed error leaves the suite green. See
    // [_scope].
    _scope = widget.userScope ?? currentUserScope();
    // ⛔ BEFORE THE FORK, because both branches need them and neither the
    // snapshot nor `_initFresh` carries them — see the field declarations.
    _showErrors = widget.showErrors;
    _timerVisible = widget.timerVisible;
    _sameNumberHighlight = widget.sameNumberHighlight;
    // ⛔ THE FORK IS SPLENDID'S SHAPE VERBATIM (its main.dart:503-509): a failed
    // restore CLEARS the save and falls back to a fresh game, rather than leaving
    // a corrupt blob to re-fail on every launch. [_restoreFromSnapshot] returns
    // false rather than throwing precisely so this branch can exist.
    if (widget.resumeFrom != null) {
      if (!_restoreFromSnapshot(widget.resumeFrom!)) {
        unawaited(SavedGameStore(_scope).clear());
        _initFresh();
      }
    } else {
      _initFresh();
    }

    // ⛔ AFTER THE FORK, NOT INSIDE `_initFresh` — these run on EVERY mount,
    // restored or fresh. The shake and confetti controllers are screen lifetime,
    // not game state, and an observer registered on only one branch would leave a
    // resumed game with no lifecycle handling at all.
    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _shakeAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 6.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 6.0, end: -6.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -6.0, end: 3.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: 3.0, end: -2.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -2.0, end: 0.0), weight: 1),
    ]).animate(_shakeController);
    // ⚠️ THE DURATION LIVES WITH THE OTHER TUNING VALUES, in win_confetti.dart,
    // not as a literal here — the controller is constructed on this side of the
    // seam only because the screen owns its lifecycle.
    _confettiController = ConfettiController(
      duration: kWinConfettiDuration,
    );
    WidgetsBinding.instance.addObserver(this);
    // ⛔ AFTER THE FRESH/RESTORE FORK, WHICH IS WHAT MAKES ONE CALL SITE
    // CORRECT FOR BOTH. `_hintsGranted` is seeded by whichever branch ran, so
    // the cap gate inside reads a real value — placed inside `_initFresh` it
    // would miss the resume path, and inside `_restoreFromSnapshot` it would
    // miss a fresh game.
    //
    // ⚠️ FIRE-AND-FORGET, LIKE EVERY OTHER AD CALL: loading is not showing, so
    // this touches no ad-frequency rule, and nothing on screen waits for it.
    _maybePreloadRewarded();
  }

  /// Seeds a FRESH game — everything the restore path takes from a snapshot
  /// instead.
  ///
  /// ⚠️ IT DOES NOT TOUCH THE CONTROLLERS OR THE OBSERVER. Those are screen
  /// lifetime and live in [initState] after the fork, so they are constructed
  /// exactly once whichever branch runs.
  void _initFresh() {
    _board = _puzzle.board.copy();
    _isGiven = List.generate(
      _config.size,
      (r) => List.generate(_config.size, (c) => !_puzzle.board.isEmpty(r, c)),
    );
    // ⛔ `List.generate` PER CELL, NEVER `List.filled`. A filled list stores ONE
    // Set reference in every slot, so the first note written would appear in all
    // 81 cells at once. G3d writes notes for real now, so this is live.
    _notes = List.generate(
      _config.size,
      (_) => List.generate(_config.size, (_) => <int>{}),
    );
    // ⛔ ONCE, HERE — NEVER IN `build` (§6). `SudokuGrid` is a StatelessWidget
    // rebuilt on every selection change and every keystroke, and
    // `cageOutlineRuns` runs `validatePerimeter` (which asserts) plus real
    // per-cage emission, dedupe and merge work.
    _cageRuns = cageOutlineRuns(_config, _puzzle.cages);
    // ⚠️ HERE, NOT AT THE DECLARATION. `widget` is an instance member, so a
    // field initializer cannot reach it — which is why [_hintsRemaining] is
    // `late`. Splendid seeds its equivalent in `_initFresh` for the same reason.
    _hintsRemaining = widget.hintBudget;
    // ⛔ 0, AND THIS IS ONE HALF OF A PAIR. [_restoreFromSnapshot] seeds the
    // same field from the snapshot; if either path is missed the cap and the
    // counter disagree. A fresh game has been granted nothing.
    _hintsGranted = 0;

    _stopwatch.start();
    _startTicker();
  }

  /// Rebuilds this screen's state from [snap], or returns false if it cannot.
  ///
  /// ⛔ IT RETURNS `bool` RATHER THAN THROWING, so [initState] can clear the save
  /// and fall back to a fresh game. Splendid's does the same and for the same
  /// reason: a snapshot that survived `SavedGame.fromJson` can still disagree
  /// with the puzzle this screen was handed — a save from a 9x9 game reaching a
  /// 6x6 board would index out of range on the first read.
  ///
  /// ⛔ IT NEVER REASSIGNS [_stopwatch]. Splendid restores by replacing its
  /// `late Stopwatch`; Killer's is `final`, so restored time rides in
  /// [_elapsedAtRestore] instead. That is the whole substance of the C-bars.
  bool _restoreFromSnapshot(SavedGame snap) {
    // ⚠️ THE GEOMETRY CHECK IS THE ONLY STRUCTURAL ONE THAT CAN FAIL HERE.
    // `SavedGame.fromJson` already validated the blob against its OWN nested
    // puzzle; what it cannot know is whether that puzzle matches the one this
    // widget was constructed with.
    if (snap.board.config != _config) return false;
    if (snap.notes.length != _config.size) return false;

    _board = snap.board.copy();
    _isGiven = List.generate(
      _config.size,
      (r) => List.generate(_config.size, (c) => !_puzzle.board.isEmpty(r, c)),
    );
    // Deep-copied per cell, matching [_initFresh]'s `List.generate` discipline —
    // a shared `Set` would let one cell's note appear in every cell.
    _notes = List.generate(
      _config.size,
      (r) => List.generate(_config.size, (c) => Set<int>.of(snap.notes[r][c])),
    );
    _cageRuns = cageOutlineRuns(_config, _puzzle.cages);

    _undoStack.addAll(
      snap.undo.map((s) => _GameSnapshot(s.board.copy(), _copyNotes(s.notes))),
    );
    _redoStack.addAll(
      snap.redo.map((s) => _GameSnapshot(s.board.copy(), _copyNotes(s.notes))),
    );

    _mistakeCount = snap.mistakeCount;
    // ⛔ FROM THE SNAPSHOT, NEVER `widget.hintBudget` — a resumed game keeps the
    // budget it started with even if the settings screen has changed since.
    _hintsRemaining = snap.hintsRemaining;
    // ⛔ THE OTHER HALF OF THE PAIR [_initFresh] SEEDS. This is what makes the
    // cap unfarmable: without it a resume would arrive at 0 granted and the
    // player could background-and-reopen to refill the allowance. A pre-v3 save
    // decodes to 0 here, which is correct — nothing could have granted a hint
    // before the field existed.
    _hintsGranted = snap.hintsGranted;
    // ⛔ FROM THE SNAPSHOT, NOT FORCED — AND THIS LINE READ `_gameStarted = true`
    // UNTIL THE STATS RUNG. The forced value had a real reason, kept here
    // because it is what the honest restore now has to answer for: a restored
    // game is already in progress, and the lifecycle handler's `_gameStarted`
    // gate would otherwise refuse to save it until the player entered another
    // digit.
    //
    // ⛔ BUT IT WAS WRONG ABOUT ONE CASE, AND THAT CASE IS REACHABLE: `_persist`
    // is NOT gated on `_gameStarted`, so a board carrying only pencil marks is
    // legitimately saved. Forcing `true` brought it back already "started", the
    // first real digit never armed the once-per-game gate, and the game could
    // complete having never been counted as started.
    //
    // ⚠️ WHAT THE HONEST FORM GIVES UP, STATED RATHER THAN GLOSSED: a game
    // backgrounded BEFORE its first digit now resumes with this `false`.
    // Autosave is unaffected — again because `_persist` is not gated on it — and
    // a test pins exactly that rather than leaving it reasoned.
    _gameStarted = snap.gameStarted;
    // ⭐ THE SECOND WRITE SITE (see the field): a resumed replay stays a replay,
    // and stays ineligible for a best time once that gate exists.
    _isReplay = snap.isReplay;
    _paused = snap.paused;
    _boardVersion = 1;

    // ── C1: the offset is seeded here, and nowhere else on this path ─────────
    _elapsedAtRestore = Duration(milliseconds: snap.elapsedMs);

    // ── C3: the ticker gate ──────────────────────────────────────────────────
    // ⛔ `_startTicker()`, NEVER A HAND-WRITTEN `Timer.periodic`. Splendid's
    // restore inlines its own (its main.dart:818-821), which is the whole-subtree
    // per-second rebuild Killer's clock exists to avoid — and the locked bar
    // scores the PATH, not just the observable outcome.
    //
    // ⛔ AND NEVER `_onResume()`: that carries a terminal guard and calls
    // `setState`, neither of which is correct during `initState`.
    if (!snap.paused) {
      _stopwatch.start();
      _startTicker();
    }
    // A saved-paused restore leaves `_ticker` null and the clock frozen at the
    // restored value — which this flush is what makes visible.
    _elapsed.value = _stopwatch.elapsed + _elapsedAtRestore;
    return true;
  }

  @override
  void dispose() {
    // ⛔ FIRST, AND PAIRED WITH `initState`'s `addObserver`. An observer that
    // outlives its `State` keeps receiving lifecycle events and would drive
    // `setState` on a disposed element. It leads the teardown for the same
    // reason the ticker cancel does: stop the inbound signal before dismantling
    // what it touches.
    WidgetsBinding.instance.removeObserver(this);
    // ⛔ THE TICKER MUST BE CANCELLED HERE. A `Timer.periodic` outlives its
    // State — it holds the callback, and the callback holds `this` — so leaving
    // it running writes a disposed notifier once a second, forever.
    _ticker?.cancel();
    _elapsed.dispose();
    _shakeController.dispose();
    _confettiController.dispose();
    // ⚠️ NULL ON EVERY GAME THAT WAS NEVER WON — that is what lazy construction
    // buys, so this is a guard rather than a formality. `unawaited` because
    // `dispose` is async and this one is not.
    final applause = _applausePlayer;
    if (applause != null) unawaited(applause.dispose());
    super.dispose();
  }

  /// Starts the once-a-second tick.
  ///
  /// ⛔ THE ONE DEFINITION OF THE TICK, AND FACTORING IT IS THE POINT — it is
  /// created from `initState` AND from [_onResume], and a second hand-written
  /// copy is exactly how a `setState` tick would creep back in. Whatever this
  /// body is, both paths get it.
  ///
  /// ⚠️ IT WRITES THE NOTIFIER AND NEVER CALLS `setState` — see [_elapsed]; that
  /// is the whole reason the clock does not repaint the cage board. It reads the
  /// stopwatch rather than accumulating a count, so a dropped or late callback
  /// self-corrects on the next one instead of leaving the clock permanently
  /// slow.
  ///
  /// The leading cancel makes it safe to call on a live ticker: a second
  /// scheduled timer would tick the notifier twice a second and never be
  /// cancellable, since only the last handle is kept.
  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _elapsed.value = _stopwatch.elapsed + _elapsedAtRestore,
    );
  }

  /// Stops the clock and freezes the display at THIS instant.
  ///
  /// ⛔ IT IS NOT TERMINAL-ONLY — [_onPause] uses it too, and nothing here may
  /// assume the game is over. Every line is reversible on purpose:
  /// `Stopwatch.stop` preserves elapsed so `start()` resumes from it, and
  /// nulling `_ticker` is exactly what [_startTicker] undoes. ⚠️ ANYTHING
  /// TERMINAL-ONLY — a stats write, a one-shot event, a permanent freeze flag —
  /// MUST NOT BE ADDED HERE; it would fire on every pause, silently. Its callers
  /// are [_checkWin], [_checkLoss] and [_onPause].
  ///
  /// ⭐ IT FLUSHES THE FINAL VALUE, AND THAT LAST LINE IS THE POINT. Stopping
  /// alone would leave the display showing the last TICK, up to a second behind
  /// the winning move — so the frozen time would be wrong by an amount the
  /// player can see. Writing `_stopwatch.elapsed` once more makes the freeze
  /// exact, on a pause as much as on a win.
  ///
  /// ⚠️ IDEMPOTENT BY CONSTRUCTION: `Stopwatch.stop` on a stopped watch is a
  /// no-op and `_ticker` is nulled, so a second call cannot double-cancel or
  /// advance the frozen value.
  void _stopClock() {
    _stopwatch.stop();
    _ticker?.cancel();
    _ticker = null;
    _elapsed.value = _stopwatch.elapsed + _elapsedAtRestore;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // ⛔ A REWARDED AD IS NOT THE PLAYER LEAVING, AND ON ANDROID THE OS CANNOT
    // TELL THE DIFFERENCE. `google_mobile_ads` presents a fullscreen ad in its
    // OWN Activity, so ours goes to `paused` and this handler would otherwise
    // fire the full `_onPause`: anti-cheat overlay up, "Tap to resume" waiting on
    // the other side of an ad the player opted into. (iOS presents in-app and may
    // never leave `resumed`, which is why the two platforms behave differently
    // here.) `_rewardedAdShowing` is the one thing that distinguishes them, and
    // the clock is already frozen by `_onWatchAdForHint`, so nothing is lost by
    // skipping the split entirely while an ad is up.
    //
    // ⛔ IT IS THE FIRST EXECUTABLE LINE, ABOVE `if (!_gameStarted) return;`, AND
    // THAT PLACEMENT IS KILLER'S STRUCTURAL DIVERGENCE FROM THE PORT SOURCE —
    // NOT A STYLE CHOICE. Splendid gates PER BRANCH (`state == paused &&
    // _gameStarted`, its main.dart:731-734), so it can sit this guard BELOW the
    // branches. Killer has a SINGLE early return, so the same placement would
    // strand a mid-ad `resumed` on a game that is not yet started: the handler
    // would return at the gate, `_resumeAfterRewardedAd` would never run, and the
    // clock would stay frozen for the rest of the game. Splendid's own note calls
    // a stranded clock worse than the bug this path fixes.
    //
    // ⚠️ `resumed` IS THE BACKSTOP HALF. On Android it arrives when the ad
    // Activity closes, so it doubles as an ad-is-gone signal in case `onDismissed`
    // never lands. Safe to fire alongside it: `_resumeAfterRewardedAd`
    // check-and-clears its flag, so whichever arrives second is a no-op. On iOS
    // this simply never fires and `onDismissed` carries the whole job.
    if (_rewardedAdShowing) {
      if (state == AppLifecycleState.resumed) _resumeAfterRewardedAd();
      return;
    }
    // Splendid's inactive/paused split (main.dart:711-735). On iOS, inactive
    // precedes paused on every background transition, so the save fires at the
    // earliest moment and the anti-cheat pause waits for true backgrounding.
    // Both gated on _gameStarted: an unstarted game — which by _gameStarted's
    // rule (first DIGIT, not first note) INCLUDES a notes-only game — neither
    // saves nor pauses. That is deliberate: _gameStarted is the one definition of
    // "in progress" shared with G4's stats event and abandon-confirm, and a
    // notes-only scaffold carries no committed progress the save exists to
    // protect.
    //
    // ⭐ THE SEEN-STATE FLUSH IS NOT HERE, AND MUST NOT BE ADDED. This read
    // "FLUSH, DEFERRED to commit 5"; it is no longer deferred and it never
    // belonged in this handler. `PrefsSeenStateStore` is owned by
    // `SelectionScreen`, whose own observer flushes it on `paused`,
    // null-tolerantly — the flush is wired where the store lives, and reaching
    // for it from here would put a screen's dependency in a screen that does not
    // have it.
    if (!_gameStarted) return;
    if (state == AppLifecycleState.inactive) {
      _persist();
    } else if (state == AppLifecycleState.paused) {
      _onPause();
    }
  }

  /// Pauses the game: the clock stops and the board is covered.
  ///
  /// ⛔ A FINISHED GAME DOES NOT PAUSE. The guard is not cosmetic — without it
  /// the pause button would cover a won board with "Tap to resume" and restart a
  /// clock that has already recorded its final time.
  void _onPause() {
    if (_completed || _failed) return;
    _stopClock();
    setState(() => _paused = true);
  }

  /// Resumes: the clock restarts from where it stopped and the board reappears.
  ///
  /// ⛔ THE TICK COMES FROM [_startTicker], NEVER FROM A HAND-WRITTEN
  /// `Timer.periodic` HERE — and this is the load-bearing line of the pause
  /// work. Splendid's resume recreates its ticker inline as `setState(() {})`
  /// (its app/lib/main.dart:888-890), which is precisely the whole-subtree
  /// per-second rebuild the clock was built to avoid. Recreating it here rather
  /// than calling the factored starter would reintroduce that on the resume path
  /// only — live, and invisible until someone profiled a resumed game.
  ///
  /// ⚠️ SAME TERMINAL GUARD AS [_onPause], for the symmetric reason: the button
  /// cannot offer resume on a finished game, and the handler enforces it anyway
  /// (§2.2 — a ceiling belongs where state is mutated, not only where it is
  /// offered).
  void _onResume() {
    if (_completed || _failed) return;
    _stopwatch.start();
    _startTicker();
    setState(() => _paused = false);
  }

  /// Banks a rewarded ad, but only while one could still be spent.
  ///
  /// ⚠️ CAPPED-OUT GAMES SKIP THE REQUEST ENTIRELY — efficiency, not
  /// correctness, since the button is greyed by the cap either way. It matters
  /// most on the RESUME path: [_restoreFromSnapshot] can seed [_hintsGranted]
  /// straight to the cap, so without this gate every resume of a maxed-out game
  /// would bank an ad the player can never watch.
  void _maybePreloadRewarded() {
    if (_hintsGranted >= _kMaxRewardedHintsPerGame) return;
    unawaited(ads.preloadRewarded());
  }

  /// The reward grant. Called ONLY from inside `onUserEarnedReward`.
  ///
  /// ⛔ NEVER ON SHOW, NEVER ON DISMISS, AND THAT IS ENFORCED BY THE SERVICE'S
  /// OWN SHAPE RATHER THAN BY A GUARD HERE. `showRewardedIfReady` fires
  /// `onEarned` only from `ad.show(onUserEarnedReward:)`, a separate native
  /// event from dismissal — so a player who opens the ad and backs out early
  /// earns nothing automatically. Moving this call to the dismiss path would
  /// hand out the reward for closing the ad.
  ///
  /// ⛔ THE CAP IS RE-CHECKED HERE, WHERE THE COUNTER IS MUTATED, not only at
  /// the button. Redundant with a disabled control and kept for the same reason
  /// [_onHint] keeps its own `_hintsRemaining <= 0` guard: a ceiling belongs
  /// where the state changes, not only where it is offered.
  ///
  /// ⛔ BOTH COUNTERS MOVE TOGETHER. [_hintsRemaining] is what the player can
  /// spend; [_hintsGranted] is what keeps `hintsUsed` honest once the count can
  /// exceed the budget. Incrementing one without the other silently breaks that
  /// derivation in [_checkWin].
  void _onRewardEarned() {
    if (!mounted) return;
    if (_hintsGranted >= _kMaxRewardedHintsPerGame) return;
    setState(() {
      _hintsRemaining++;
      _hintsGranted++;
    });
    // The grant is progress worth surviving a kill — and [_persist]'s terminal
    // guard already declines to write a finished game, so a grant on a live
    // board is exactly what this should save.
    _persist();
  }

  /// Freezes the clock, shows the banked rewarded ad, and re-banks after.
  ///
  /// ⛔ THE FREEZE HAPPENS BEFORE DISPATCH. The player is being shown an ad the
  /// game offered; charging them elapsed time for taking it would penalise using
  /// the feature, and best times are what that time feeds.
  ///
  /// ⛔ THE UNFREEZE CANNOT HANG OFF THIS await. `showRewardedIfReady` resolves
  /// on DISPATCH — while the ad is still on screen — so resuming after the await
  /// would resume mid-ad and defeat the whole point. It hangs off `onDismissed`
  /// instead, with the false-return path below as the other release.
  Future<void> _onWatchAdForHint() async {
    if (_completed || _failed || _paused) return;
    if (_hintsGranted >= _kMaxRewardedHintsPerGame) return;

    // ⚠️ THE SAME THREE LINES [_stopClock] OPENS WITH, deliberately NOT a call
    // to it: that method also flushes the final value into the notifier, which
    // is a TERMINAL gesture. Here the clock is coming back.
    _rewardedAdShowing = true;
    _stopwatch.stop();
    _ticker?.cancel();
    _ticker = null;

    final dispatched = await ads.showRewardedIfReady(
      onEarned: _onRewardEarned,
      // Fires on dismissal (reward earned OR bailed out early) and on
      // failure-to-show. This is the real "the ad is off screen" moment.
      onDismissed: _resumeAfterRewardedAd,
    );
    // ⛔ A FALSE RETURN MEANS NOTHING WAS DISPATCHED, so `onDismissed` will NEVER
    // fire and the cleanup is ours — the service's interface says so explicitly.
    // Without this the clock stays frozen forever on a no-ad-banked tap.
    if (!dispatched) _resumeAfterRewardedAd();

    // Re-bank regardless of whether a reward was earned: the ad is spent either
    // way (one-shot). Skipped once the cap is reached — the last grant is the
    // last, and banking one nobody can watch is a request for nothing.
    _maybePreloadRewarded();
  }

  /// Releases the ad-only clock freeze.
  ///
  /// ⛔ THE CHECK-AND-CLEAR MUST STAY FIRST. It makes a second call a guaranteed
  /// no-op, which matters because a rewarded ad has more than one way to end:
  /// `onDismissed` and the false-return path can both reach here, and 5b adds a
  /// third (the Android `resumed` backstop). Without it the second call would
  /// restart an already-running stopwatch and leak a ticker.
  ///
  /// ⛔ AND IT YIELDS TO ANY LEGITIMATE CLOCK OWNER. A real pause keeps its
  /// stopped stopwatch and a terminal state keeps its frozen final time;
  /// restarting here would run the clock behind the pause overlay, or past the
  /// end of a finished game.
  ///
  /// ⛔ THE RESTART GOES THROUGH [_startTicker] — NEVER A HAND-WRITTEN
  /// `Timer.periodic`. The port source inlines one here whose body is
  /// `setState(() {})`, which is exactly the whole-subtree per-second rebuild
  /// [_onResume] refuses and this app's clock was built to avoid. Copying it
  /// would reintroduce that on the rewarded path only — live, and invisible
  /// until someone profiled a game that watched an ad.
  void _resumeAfterRewardedAd() {
    if (!_rewardedAdShowing) return;
    _rewardedAdShowing = false;
    if (!mounted) return;
    if (_paused || _completed || _failed) return;
    _stopwatch.start();
    _startTicker();
    setState(() {});
  }

  /// Zeroes the clock and starts it again — the REPLAY path's clock operation.
  ///
  /// ⛔ A SIBLING OF [_startTicker] AND [_stopClock], NEVER A LINE INSIDE
  /// `_stopClock`. Pause shares that method, and zeroing is the one thing a
  /// pause must never do: a `_stopClock` that reset the stopwatch would wipe the
  /// player's elapsed time every time they paused. The two operations look alike
  /// and are opposites — one preserves elapsed so `start()` resumes from it, this
  /// one discards it.
  ///
  /// ⭐ THE TICKER COMES FROM [_startTicker], SO THE NO-`setState` TICK PROPERTY
  /// HOLDS ON THIS THIRD PATH BY CONSTRUCTION — the same reason [_onResume] calls
  /// it rather than writing its own `Timer.periodic`. Its leading cancel is what
  /// makes this safe whether the clock was running, paused, or terminally
  /// stopped, which are all reachable states for a game that just ended.
  ///
  /// ⚠️ THE `Duration.zero` FLUSH IS REQUIRED, NOT COSMETIC. [_onPlayAgain]'s
  /// `setState` rebuilds the screen and therefore the `ValueListenableBuilder`,
  /// which re-reads `_elapsed.value` — still the DEAD GAME'S final time until a
  /// tick overwrites it. Without this line the header shows the lost game's clock
  /// for up to a second into the new attempt. Same reasoning as [_stopClock]'s
  /// own flush.
  void _restartClock() {
    _stopwatch
      ..stop()
      ..reset()
      ..start();
    // ⛔ C2 — ZEROES `_elapsedAtRestore` SO A REPLAY OF A **RESUMED** GAME
    // RESTARTS AT ZERO, NOT AT THE RESTORED ELAPSED. Resetting the stopwatch is
    // not enough: restored time lives in the offset, not in the stopwatch, so
    // without this line a resumed-then-replayed game would show the time it was
    // resumed with. Splendid documents the identical line as a bug it had to fix
    // on its own reset path (its main.dart:1442).
    _elapsedAtRestore = Duration.zero;
    // Correct only BECAUSE the offset is zeroed on the line above — otherwise
    // this would be immediately contradicted by the first tick.
    _elapsed.value = Duration.zero;
    _startTicker();
  }

  /// `mm:ss`, zero-padded, from TOTAL minutes.
  ///
  /// ⚠️ NO HOUR ROLLOVER, DELIBERATELY — Splendid's `_elapsedDisplay` verbatim
  /// (its app/lib/main.dart:1287-1292). A 90-minute game reads `90:00`, not
  /// `1:30:00`. Killer's sessions are longer than classic Sudoku's, so this
  /// will be seen; changing it is a display decision, not a bug fix.
  static String _formatElapsed(Duration e) {
    final m = e.inMinutes;
    final s = e.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  // ── The mutation path ─────────────────────────────────────────────────────
  //
  // ⛔ THERE ARE TWO SHAPES HERE, NOT ONE, AND CONFLATING THEM BREAKS REDO.
  // §2.1's INVARIANT is uniform and is the whole of what is uniform: every
  // mutating path bumps `_boardVersion` inside its `setState` and tails into
  // `_persist()`. The STACK HANDLING is not:
  //
  //   _onDigit / _onErase : guard -> _pushUndo() -> setState{ mutate; bump }
  //                         -> _persist()
  //   _undo / _redo       : guard -> setState{ push snapshot to the OPPOSITE
  //                         stack; pop own; restore; bump } -> _persist()
  //
  // See [_pushUndo] for why undo cannot call it.

  _GameSnapshot _snapshot() => _GameSnapshot(
        _board.copy(),
        List.generate(
          _config.size,
          (r) => List.generate(_config.size, (c) => Set.of(_notes[r][c])),
        ),
      );

  /// Records the pre-move state for a FRESH move.
  ///
  /// ⛔ IT CLEARS THE REDO STACK, AND THAT IS WHY `_undo`/`_redo` MUST NOT CALL
  /// IT. Clearing is correct here — a new move invalidates any redone future —
  /// and fatal in undo, which has to preserve the opposite stack. Calling this
  /// at the head of `_undo` would wipe redo on every undo and redo would
  /// silently never work. A test asserts the clearing behaviour precisely
  /// because "tidying" the two shapes into one template is the tempting edit.
  void _pushUndo() {
    _undoStack.add(_snapshot());
    _redoStack.clear();
  }

  /// Selection. Tapping the selected cell deselects it.
  ///
  /// ⛔ NOT A MUTATION (§2.2): no undo push and no `boardVersion` bump —
  /// `shouldRepaint` already watches `selected`. The record comparison is what
  /// makes the toggle work; Dart records compare structurally.
  ///
  /// ⚠️ SELECTION IS NOT GATED ON `_isGiven`. A player may select a given to see
  /// its highlights; what a given refuses is INPUT, and that guard is in
  /// [_onDigit].
  void _onCellTap(int row, int col) {
    setState(() {
      _selected = (_selected == (row, col)) ? null : (row, col);
    });
  }

  void _onDigit(int digit) {
    // ⛔ A FINISHED GAME TAKES NO INPUT. §2.2 wants this guard in the HANDLER as
    // well as on the button, because a ceiling is enforced where state is
    // mutated and not only where it is offered — Splendid's erase had it only
    // on the button, which it records as a latent gap.
    if (_completed || _failed) return;
    // ⛔ A PAUSED BOARD TAKES NO INPUT EITHER, AND THE PAD IS WHY THIS GUARD IS
    // LOAD-BEARING RATHER THAN BELT-AND-BRACES. The overlay covers the BOARD, so
    // it stops cell taps; the number pad sits BELOW the board and is not covered
    // by anything. Splendid guards the same handler for the same reason (its
    // app/lib/main.dart:914) and leaves its pad enabled.
    if (_paused) return;
    if (_selected == null) return;
    final (r, c) = _selected!;
    if (_isGiven[r][c]) return;

    if (_notesMode) {
      // A note on a filled cell would be invisible under the digit.
      if (!_board.isEmpty(r, c)) return;
      _pushUndo();
      setState(() {
        if (!_notes[r][c].add(digit)) _notes[r][c].remove(digit);
        _boardVersion++;
      });
      _persist();
      return;
    }

    // Skip the no-op re-entry so it never pollutes the undo stack.
    if (_board.valueAt(r, c) == digit) return;

    // §2.4: a game starts on the first DIGIT, and this gate sits BELOW the notes
    // branch on purpose — notes do not start a game.
    //
    // ⭐ AND THIS IS THE STATS "started" SITE, WHICH THE GATE'S OWN FIELD COMMENT
    // HAS NAMED AS A FUTURE CONSUMER SINCE G4. ⛔ THE WRITE HANGS OFF THE FIRST
    // DIGIT, NEVER OFF A BUTTON: `_onPlayAgain` re-arms `_gameStarted`, so a
    // replay the player abandons WITHOUT entering a digit records nothing, which
    // is `CLAUDE.md`'s stats rule (a game counts as started on the first digit
    // entered, not on opening the puzzle) and Splendid's own call site.
    //
    // ⛔ `unawaited`, SO `_onDigit` STAYS SYNCHRONOUS. An await here would split
    // the mutation path in half and reorder the terminal tail below.
    if (!_gameStarted) {
      _gameStarted = true;
      unawaited(
        StatsStore(_scope).recordGameStarted(_config.size, widget.difficulty),
      );
      // ⛔ THE SAME BOUNDARY AS THE STAT, AND THAT IS THE POINT: a game counts
      // as STARTED on the first digit, never on opening the puzzle
      // (CLAUDE.md's stats rule). `SelectionScreen._onPlay` is the
      // puzzle-SERVED boundary — it stamps seen-state to record that the player
      // SAW the puzzle — and it is a different event, deliberately not logged.
      // ⚠️ A replay re-arms `_gameStarted`, so a replay abandoned without a
      // digit logs nothing, which is correct rather than a gap.
      unawaited(
        analytics.logGameStarted(
          difficulty: widget.difficulty,
          gridSize: _config.size,
        ),
      );
    }

    _pushUndo();
    setState(() {
      _board.setValue(r, c, digit);
      _notes[r][c].clear();
      // ⛔ THE MISTAKE CHANNEL, AND IT IS NOT THE CONFLICT CHANNEL. A MISTAKE is
      // "this digit disagrees with the solution"; a CONFLICT is "this digit
      // repeats within one of its units" (the shake, below). ⚠️ THEY DIVERGE IN
      // BOTH DIRECTIONS: a digit can be wrong while repeating nothing on the
      // current board, and a CORRECT digit can conflict with a wrong one placed
      // earlier. Wiring either to the other collapses two signals the player
      // needs separately (§4.3).
      //
      // ⛔ NOT GATED ON `showErrors`. §4.4: that setting gates the INK, not the
      // counter — the loss condition is a game rule, and silencing the display
      // must not silently make the game unlosable.
      //
      // ⭐ INSIDE THIS `setState`, alongside the placement — one logical
      // mutation, one frame. A second `setState` would schedule a redundant
      // rebuild and split the move in two.
      if (widget.solution.valueAt(r, c) != digit) _mistakeCount++;
      _boardVersion++;
    });

    // ⭐ THE SHAKE FIRES OFF CHANNEL A DIRECTLY (§4.4) — the same rule the
    // painter reddens the digit with, reached through the engine rather than
    // through `GridPainter.digitConflictAt`, which this screen cannot see.
    // ⛔ NOT `Board.isValidPlacement`: that is the classic, cage-blind check, and
    // porting Splendid's trigger verbatim would shake on row/column/box repeats
    // and stay silent on a cage repeat.
    //
    // ⚠️ `_shakingCell` IS ASSIGNED OUTSIDE A `setState`. The PLACEMENT is
    // ported from Splendid (its main.dart:957), which does not comment it. It
    // is safe because the `setState` above has already marked this element
    // dirty, so this synchronous assignment lands before the rebuild and the
    // pending build sees both — but that reasoning is RECONSTRUCTED here, not
    // inherited. Do not read it as the port source's rationale.
    if (_puzzle.digitRepeatsAt(_board, r, c)) {
      _shakingCell = (r, c);
      _shakeController.forward(from: 0);
    }
    // ⛔ THE TERMINAL CHECKS RUN BEFORE `_persist()`, NOT AFTER, AND THE ORDER IS
    // LOAD-BEARING — IT READ "the moment `_persist()` GAINS A BODY … empty
    // today, so this is unobservable", AND THAT MOMENT ARRIVED. Splendid's tail
    // is `_checkLoss() -> _checkWin() -> _saveGame()`, with a comment that
    // `_checkWin`'s synchronous prefix sets `_completed` before it yields "so
    // the following `_saveGame()`'s completed-guard still suppresses the
    // terminal-move save". Killer's is the same, and it is LIVE: `setState`
    // writes its closure synchronously, so a winning or losing move reaches
    // `_persist` with the flag already set and its terminal guard withholds the
    // save. ⭐ A named test asserts the absence of that save rather than the
    // flag — getting the order right while the neighbourhood was open cost
    // nothing, which is what this comment was betting on.
    _checkLoss();
    // ⛔ `unawaited`, AND `_onDigit` STAYS SYNCHRONOUS (C7). Awaiting here would
    // push `_persist()` past an async gap and reorder a tail the persistence
    // rung depends on — the terminal guard fires only because the flip above
    // happens in `_checkWin`'s synchronous prefix, before it yields.
    unawaited(_checkWin());
    _persist();
  }

  void _onErase() {
    // ⛔ Same guards as [_onDigit], in the handler as well as on the button.
    if (_completed || _failed) return;
    if (_paused) return;
    if (_selected == null) return;
    final (r, c) = _selected!;
    if (_isGiven[r][c]) return;
    // Mode-appropriate emptiness: nothing to erase is not a move.
    if (_notesMode && _notes[r][c].isEmpty) return;
    if (!_notesMode && _board.isEmpty(r, c)) return;

    _pushUndo();
    setState(() {
      if (_notesMode) {
        _notes[r][c].clear();
      } else {
        _board.setValue(r, c, 0);
      }
      _boardVersion++;
    });
    _persist();
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _redoStack.add(_snapshot());
      final s = _undoStack.removeLast();
      _board = s.board;
      // Deep-copied per cell on the way out as well as in — a shared Set would
      // let a later edit mutate the snapshot that is still on the other stack.
      _notes = List.generate(
        _config.size,
        (r) => List.generate(_config.size, (c) => Set.of(s.notes[r][c])),
      );
      _boardVersion++;
    });
    _persist();
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    setState(() {
      _undoStack.add(_snapshot());
      final s = _redoStack.removeLast();
      _board = s.board;
      _notes = List.generate(
        _config.size,
        (r) => List.generate(_config.size, (c) => Set.of(s.notes[r][c])),
      );
      _boardVersion++;
    });
    _persist();
  }

  // ── Terminal states ───────────────────────────────────────────────────────

  /// The win check — cage-aware, and the engine's, not this screen's.
  ///
  /// ⛔ `KillerPuzzle.isSolvedBy`, NEVER `Board.isSolved`. The latter is
  /// classic-only — completeness plus a row/column/box sweep — so a filled grid
  /// that satisfies the classic three while violating every cage sum returns
  /// TRUE from it. That is invariant #1's failure shape one layer up (§3.1), and
  /// neither §6.7's grep nor `CLAUDE.md`'s containment seam 4 can see it,
  /// because `isSolved` names no classic primitive.
  ///
  /// ⚠️ `isSolvedBy` ASSERTS `coversAllCells`. Every served pool puzzle covers
  /// every cell by construction, so the precondition holds on the real path; a
  /// TEST must supply a full-cover fixture or trip the debug guard.
  ///
  /// ⭐ THE ALREADY-TERMINAL GUARD MAKES THIS ONCE-ONLY. Without it any rebuild
  /// that re-entered the mutation path could raise a second dialog over the
  /// first.
  ///
  /// ⛔ ASYNC SINCE ST2, AND THE ONCE-ONLY GUARD STILL HOLDS — STRUCTURALLY, NOT
  /// BY CARE. This method's comment used to defend being `void` and SYNCHRONOUS
  /// on the ground that "an await here would yield between the [_completed] flip
  /// and the dialog". **That reasoning was right about the hazard and wrong
  /// about the remedy:** Dart runs an async body synchronously up to its FIRST
  /// await, so a flip that stays in the prefix is set before anything can yield.
  /// Splendid's own `_checkWin` is async for exactly this reason and says so at
  /// its call site.
  ///
  /// ⛔ THE SPLIT IS LOAD-BEARING AND IS SCORED BY
  /// `docs/stats_checkwin_async_prediction.md` C4: the terminal flip,
  /// [_stopClock] and the confetti sit ABOVE the await; the `isNewBest` read and
  /// the dialog sit BELOW it. C1, C2 and C3 all hold BECAUSE of that ordering
  /// and fail together if it moves.
  Future<void> _checkWin() async {
    if (_completed || _failed) return;
    // ⛔ LOUD, NOT A SILENT SKIP. `if (!coversAllCells) return;` would read as
    // defensive and would in fact make a malformed puzzle silently UNWINNABLE —
    // the player fills the last cell and nothing happens. This keeps the failure
    // loud while moving it to the screen's boundary, where the message can name
    // the real cause; the engine's own `coversAllCells` assert fires three
    // frames down and says nothing about how such a puzzle got here.
    //
    // ⚠️ IT CANNOT TRIP ON THE SERVED PATH. Every pool puzzle partitions every
    // cell by construction (PG4 validated the artifact), so this fires only on a
    // malformed fixture or a broken loader — precisely when a loud failure is
    // what you want.
    assert(
      _puzzle.coversAllCells,
      'GameScreen received a puzzle that does not cover every cell — '
      'isSolvedBy cannot adjudicate it. This is a serve/construction bug, '
      'not a non-win.',
    );
    if (!_puzzle.isSolvedBy(_board)) return;
    // ⭐ WITH THE TERMINAL FLIP AND BEFORE THE DIALOG. The clock must read the
    // winning move, not the moment the player dismisses the dialog.
    _stopClock();
    setState(() => _completed = true);
    // ⛔ THE SAVE IS CLEARED HERE, AND THE TERMINAL GUARD IN [_persist] IS NOT A
    // SUBSTITUTE FOR IT. That guard stops the WINNING move writing a NEW save;
    // it does nothing about the one the PREVIOUS move already wrote. Without
    // this line disk keeps the position one move from victory, and
    // `SelectionScreen._reloadSavedGame` finds it on the way back and offers
    // Resume on an all-but-finished board. **A completed game must leave nothing
    // to resume.**
    //
    // ⭐ AFTER THE FLIP, MATCHING SPLENDID'S PLACEMENT (its main.dart:1041) and
    // [_checkLoss]'s. The order is not load-bearing here — nothing between them
    // saves — but keeping all three terminal paths in one shape is what stops a
    // later edit slipping a `_persist()` in between.
    //
    // ⚠️ `unawaited`, the idiom [_onPlayAgain] already uses for the same call on
    // the same `_scope`: this method's synchronous prefix must not yield before
    // the [_completed] flip is observable.
    unawaited(SavedGameStore(_scope).clear());
    // ⭐ AFTER THE FLIP, WHICH IS WHAT MAKES IT ONCE-ONLY: the guard at the top
    // of this method plus [_completed] being absorbing means no rebuild, hint or
    // later digit can re-blast. ⚠️ UNGATED BY REDUCE-MOTION — the gate is on the
    // MOUNT, so under reduce-motion this plays into a controller with no widget.
    _confettiController.play();
    // ⛔ `unawaited`, NEVER `await`. This method is `void` and SYNCHRONOUS, and
    // the once-only property above depends on it staying that way: an await
    // here would yield between the [_completed] flip and the dialog. It is also
    // what keeps a dead speaker out of the win — a platform channel that never
    // answers leaves this future pending forever, and nothing waits on it.
    //
    // ⚠️ UNGATED BY REDUCE-MOTION, UNLIKE THE CONFETTI LINE ABOVE. Sound is not
    // motion. A reduce-motion player gets the applause and no confetti.
    unawaited(_playApplause());

    // ── C5: CAPTURED AS LOCALS, ABOVE THE AWAIT ──────────────────────────────
    // ⛔ NOT READ OFF THE FIELDS BELOW IT. A field read after the gap is a read
    // of state that may no longer describe the game that was won. Splendid
    // captures the same locals for the same reason.
    final elapsed = _stopwatch.elapsed + _elapsedAtRestore;
    final gridSize = _config.size;
    final difficulty = widget.difficulty;
    final isReplay = _isReplay;
    // ⚠️ CAPTURED WITH THE OTHERS AND FOR THE SAME REASON, even though only the
    // analytics call reads it: a field read after the gap describes whatever
    // the screen is doing THEN, not the game that was won.
    // ⛔ THE GRANT COUNT IS PART OF THE DERIVATION, AND OMITTING IT MAKES THIS
    // NEGATIVE. `_hintsRemaining` can now exceed `widget.hintBudget` — a
    // rewarded grant raises it — so the plain `budget - remaining` this line
    // carried until the rewarded rung would log a negative `hintsUsed` for any
    // player who watched an ad and did not spend the hint. Adding the grants
    // back keeps the count what it claims to be: how many hints were consumed.
    final hintsUsed = widget.hintBudget + _hintsGranted - _hintsRemaining;

    // ⛔ LOGGED IN THE SYNCHRONOUS PREFIX, BEFORE THE AWAIT, off the captured
    // locals. Putting it after would make the event depend on state the gap can
    // change, which is the hazard the capture above exists to remove.
    //
    // ⚠️ `isReplay` CROSSES AS A bool AND THAT IS CORRECT HERE. GA4 drops a bool
    // parameter silently, so it is converted to an int 1/0 — but that happens
    // inside `FirebaseAnalyticsService`, the one place that talks to GA4.
    // Converting at this call site would put the rule in a second home.
    unawaited(
      analytics.logGameCompleted(
        difficulty: difficulty,
        gridSize: gridSize,
        elapsedSeconds: elapsed.inSeconds,
        hintsUsed: hintsUsed,
        isReplay: isReplay,
      ),
    );

    // ── THE AWAIT. Everything above ran synchronously, so `_completed` is
    // already true and nothing can re-enter while this is in flight ───────────
    //
    // ⭐ `eligibleForBestTime: !isReplay` IS `_isReplay`'s FIRST AND ONLY READER
    // — the consumer ENV introduced the field without. A replay records the
    // completion and can never take the record, which is what makes a resumed
    // replay honest (P1 E11).
    //
    // ⚠️ NO HINT COUNT REACHES THIS CALL, DELIBERATELY. Every completion
    // competes for the best time, hinted or not (P1 E6).
    final isNewBest = await StatsStore(_scope).recordGameCompleted(
      gridSize,
      difficulty,
      elapsed,
      eligibleForBestTime: !isReplay,
    );

    // ⛔ C6 — THE SCREEN CAN BE DISPOSED DURING THE GAP, and everything below
    // touches `context`. Without this the dialog is raised against a dead
    // element.
    if (!mounted) return;
    _isNewBestTime = isNewBest;
    _showCompletionDialog();
  }

  /// Plays the applause, and swallows every way that can fail.
  ///
  /// ⛔ AUDIO MUST NEVER THROW INTO THE WIN PATH. A missing asset, a codec
  /// failure, a session another app is holding, a platform channel that never
  /// answers — none of it is allowed to interrupt a win. The player has just
  /// solved the puzzle; the game celebrates regardless of the speaker.
  /// `game_screen_test.dart` states that as a named test.
  ///
  /// ⛔ THE `ctx:` ARGUMENT IS THE LOAD-BEARING LINE, AND IT IS NOT STYLE.
  /// Android COPIES the global audio context into the player AT CONSTRUCTION
  /// (audioplayers_android's AudioplayersPlugin.kt, `defaultAudioContext.copy()`
  /// in its create branch), so configuring the context globally AFTER building
  /// the player silently loses `respectSilence` — on the platform this project
  /// has no device to catch it on. Passing `ctx` to `play` routes to that
  /// player's own `updateAudioContext` instead, overwriting the snapshot. On
  /// iOS per-player contexts do not exist, so the same call applies the global
  /// `AVAudioSession` category (the darwin plugin says so in its own log line).
  /// Correct on both platforms, with construction gated behind nothing.
  ///
  /// ⚠️ `respectSilence: true` IS THE MUTE-SWITCH MECHANISM, not a nicety. The
  /// default maps to the iOS `playback` category, which deliberately IGNORES
  /// the hardware silent switch — a muted phone would clap out loud. `true`
  /// maps to `ambient`: silenced by the switch, and mixable, so it also leaves
  /// whatever the player was already listening to alone.
  ///
  /// ⛔ NEVER `await`ED BY [_checkWin] — see the call site.
  Future<void> _playApplause() async {
    if (!_audioReady) return;
    try {
      var player = _applausePlayer;
      if (player == null) {
        player = AudioPlayer();
        // Leaving mid-clap disposes the player and cuts the sound, which is
        // what you want: applause should never outlive the screen that won.
        player.setReleaseMode(ReleaseMode.stop);
        _applausePlayer = player;
      }
      await player.play(
        AssetSource(_kApplauseAsset),
        ctx: AudioContextConfig(respectSilence: true).build(),
      );
    } catch (e, st) {
      _audioReady = false;
      debugPrint('Applause playback failed (non-fatal): $e\n$st');
    }
  }

  /// Opens settings over the live game, then re-applies what can change.
  ///
  /// ⛔ THREE FIELDS RE-READ, AND THE TWO BUDGETS DELIBERATELY NOT. `inGame:
  /// true` greys the budget dropdowns (P4a), so they cannot have changed; and
  /// re-seeding `_hintsRemaining` from a reloaded `hintBudget` would be worse
  /// than pointless — the restore path documents that field as coming from the
  /// SNAPSHOT, never `widget.hintBudget`, so a re-seed would hand a resumed game
  /// a budget it never had. *(Splendid re-applies exactly this set: its four,
  /// minus the `soundEnabled` Killer has no field for.)*
  ///
  /// ⭐ `onResetGame` IS WIRED AS OF P4c, SO THE CURRENT GAME SECTION RENDERS.
  /// ⚠️ This read *"`onResetGame` IS NULL UNTIL P4c, WHICH IS WHY NO CURRENT
  /// GAME SECTION APPEARS YET"* — P4a gated that section on the CALLBACK rather
  /// than on [SettingsScreen.inGame] precisely so the intermediate state was
  /// coherent rather than half-built, and this is the commit that fills it in.
  ///
  /// ⛔ THE EMAIL RESOLVES HERE, AT THE TAP, NOT AT MOUNT — A6's round-3 lesson
  /// applied rather than re-learned. A mount-time read would make every
  /// `GameScreen` pump in the suite depend on Firebase for a value only this
  /// path uses. `??` short-circuits, so a supplied email never touches
  /// [AuthService].
  Future<void> _openSettings() async {
    if (_completed || _failed) return;
    final email = widget.accountEmail ?? AuthService().currentUser?.email;
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        // ⚠️ THE SAME ROUTE NAME THE SELECTION SCREEN USES, deliberately: one
        // screen reached two ways is one screen in the data.
        settings: const RouteSettings(name: 'settings'),
        builder: (_) => SettingsScreen(
          inGame: true,
          onResetGame: _onResetGame,
          accountEmail: email,
        ),
      ),
    );
    if (!mounted) return;
    final s = await GameSettingsStore().load();
    if (!mounted) return;
    setState(() {
      _showErrors = s.showErrors;
      _timerVisible = s.timerVisible;
      _sameNumberHighlight = s.sameNumberHighlight;
    });
  }

  /// The loss check — rides the MISTAKE channel and only that channel.
  ///
  /// ⛔ A CAGE-LEVEL CONFLICT IS NOT A MISTAKE and must never reach this counter
  /// (`CAGE_BOARD_DESIGN.md` §5.3): a cage whose total is provably wrong reddens
  /// its border, blames no cell, and is a rule violation the player can see and
  /// fix. Neither is a cell-level conflict — that drives the red digit and the
  /// shake, not the count.
  void _checkLoss() {
    if (_completed || _failed) return;
    if (_mistakeCount < widget.mistakeLimit) return;
    // ⭐ Same placement as [_checkWin]'s — with the flip, before the dialog.
    _stopClock();
    setState(() => _failed = true);
    // ⛔ THE LOSS HALF OF THE SAME FIX — see [_checkWin]'s note for why the
    // terminal guard in [_persist] does not cover this. A lost game left the
    // previous move's save on disk, so Resume offered a board one mistake from
    // the limit. *(Splendid clears here too, its main.dart:1193.)*
    //
    // ⚠️ IT MUST NOT BE FOLDED INTO [_stopClock], which pause also calls — that
    // would delete a live game's save every time the player paused.
    unawaited(SavedGameStore(_scope).clear());
    // ⛔ A LOSS IS A REAL ANALYTICS EVENT EVEN THOUGH IT IS NOT A STAT. Nothing
    // in this method writes to `StatsStore` — a loss records no completion and
    // no best time (P1 E8) — so this is the one event site with no stat call
    // beside it, and its absence is not evidence the event does not belong.
    unawaited(
      analytics.logGameFailed(
        difficulty: widget.difficulty,
        gridSize: _config.size,
      ),
    );
    _showGameOverDialog();
  }

  /// Fills one cell from the solution.
  ///
  /// ⚠️ IT DOES NOT ARM `_gameStarted` (§2.4). A game counts as started on the
  /// first DIGIT THE PLAYER ENTERS, not on a hint and not on a note. Splendid's
  /// hint does not touch it either; this is inherited, not an oversight.
  ///
  /// ⚠️ AND IT DOES NOT SHAKE. A hint writes the correct digit, so it can never
  /// be a mistake — but it CAN conflict, with a wrong digit placed earlier. The
  /// shake stays on the player's own moves; jolting the board in response to a
  /// button the player pressed for help would read as a rebuke.
  void _onHint() {
    if (_completed || _failed) return;
    if (_paused) return;
    if (_hintsRemaining <= 0) return;

    // Prefer the selected cell when it can take a hint; else the first empty
    // non-given cell in row-major order. Splendid's rule, ported.
    int? targetRow;
    int? targetCol;
    final sel = _selected;
    if (sel != null &&
        !_isGiven[sel.$1][sel.$2] &&
        _board.isEmpty(sel.$1, sel.$2)) {
      targetRow = sel.$1;
      targetCol = sel.$2;
    }
    if (targetRow == null) {
      outer:
      for (var r = 0; r < _config.size; r++) {
        for (var c = 0; c < _config.size; c++) {
          if (!_isGiven[r][c] && _board.isEmpty(r, c)) {
            targetRow = r;
            targetCol = c;
            break outer;
          }
        }
      }
    }
    // Nothing left to fill — a full board with hints in hand.
    if (targetRow == null) return;
    final r = targetRow;
    final c = targetCol!;

    _pushUndo();
    setState(() {
      _board.setValue(r, c, widget.solution.valueAt(r, c));
      _notes[r][c].clear();
      _hintsRemaining--;
      _selected = (r, c);
      _boardVersion++;
    });
    // ⛔ AFTER THE `setState`, SO `hintsRemaining` IS THE POST-SPEND VALUE — the
    // question the dimension answers is "how many were left once this one was
    // used", and reading it before the decrement would be off by one on every
    // event.
    unawaited(
      analytics.logHintUsed(
        difficulty: widget.difficulty,
        gridSize: _config.size,
        hintsRemaining: _hintsRemaining,
      ),
    );
    // ⛔ NO `_checkLoss()` HERE — a hint places the CORRECT digit, so it cannot
    // move the mistake counter, and calling the check would be dead code that
    // reads as if it might fire.
    // ⛔ `unawaited`, AND `_onHint` STAYS SYNCHRONOUS — the same C7 constraint
    // `_onDigit`'s tail carries, for the same reason.
    unawaited(_checkWin());
    _persist();
  }

  /// ⏸ IT SHIPPED DISMISS-ONLY, AND THAT WAS SCOPE RATHER THAN OMISSION
  /// (G4_DESIGN R6) — a RECORD now, not current state, since this dialog gained
  /// "New Game". Splendid's completion dialog offers the same action, which pops
  /// to its selection screen. **G4 ended the game; it did not restart it.**
  ///
  /// ⚠️ R6'S PREMISE HAS SINCE GONE FALSE, AND THE DECISION IS KEPT AS A RECORD
  /// RATHER THAN REWRITTEN — it was TRUE WHEN MADE. It read *"Killer has no
  /// selection screen, and `GameScreen` is the first route everywhere it is
  /// currently mounted, so `popUntil(isFirst)` would be a no-op wearing the
  /// costume of a working button"*. `SelectionScreen` now exists and pushes this
  /// screen with a live route beneath it — its `_onPlay` uses `push` and never
  /// `pushReplacement`, precisely so that route survives — so
  /// `popUntil(isFirst)` reaches it and is no longer a no-op.
  ///
  /// ⭐ THE DEFERRAL IS DISCHARGED HERE, AND HERE ONLY. This dialog now carries
  /// two actions: "New Game" pops the dialog AND this screen in a single
  /// `popUntil` walk, and "Close" still dismisses onto the finished board — so a
  /// player who wants to sit and look at the solved grid keeps that.
  void _showCompletionDialog() {
    final cs = Theme.of(context).colorScheme;
    // ⛔ THE OPAQUE CARD IS DECIDED HERE, PER DIALOG, AND THE THEME CANNOT DO IT
    // FOR US. `AppTheme.wallpaper` sets `surfaceContainerHigh` to 0x26242A42 —
    // 15% alpha, which is what lets a photo read through a card — and that role
    // is exactly where M3 `AlertDialog` takes its default background from. So in
    // wallpaper mode this dialog's own text sat over the barrier-dimmed board
    // with no card behind it. Light and dark already carry an opaque surface, so
    // they stay on the theme default (`null`) rather than being pinned to a
    // literal that would then need maintaining in two places.
    //
    // ⭐ COPIED FROM SPLENDID WITH ITS COLOUR (its app/lib/main.dart:1113 and
    // 1118-1119), and it is the same `wallpaperActive ? 0xFF2A2A2A : null` idiom
    // `settings_screen.dart`'s `_BudgetDropdown` already uses for its dropdown
    // sheet — this repo's second site for it, not a new invention.
    //
    // ⛔ THE BARRIER IS DELIBERATELY UNTOUCHED. Splendid sets no `barrierColor`
    // anywhere, so its dialogs sit on the framework default `black54` and the
    // board behind them IS dimmed; what Splendid prevents is the board reading
    // THROUGH the card. A transparent barrier would be a departure from the app
    // this is matching, and was considered and declined.
    //
    // ⚠️ A PLAIN `.value` READ, AND STILL CORRECT AFTER P4b PUT A GEAR ON THIS
    // SCREEN. ⛔ The old reason — *"settings is reachable only from
    // `SelectionScreen`, so the wallpaper cannot change while this screen is
    // mounted"* — IS NOW FALSE and is struck. The read survives on a different
    // and narrower ground: it happens inside the DIALOG BUILDER, at show time,
    // so it already reflects any wallpaper chosen earlier in the session — and
    // settings cannot be opened while a dialog is up, so there is no window in
    // which this value can go stale behind an open dialog.
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    showDialog<void>(
      context: context,
      // A terminal state the player can dismiss into a dead board by tapping
      // the scrim is worse than a modal.
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        // ⚠️ 16, NOT THE M3 DEFAULT OF 28. Splendid sets this explicitly on
        // every dialog it raises, so a port that dropped it would round
        // differently from the app it is matching.
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Puzzle solved', textAlign: TextAlign.center),
        // ⛔ A `Column`, NOT THE BARE `Text` THIS WAS. `MainAxisSize.min` is
        // required rather than tidy: an `AlertDialog` gives its content
        // unbounded height, and a `Column` that does not shrink-wrap expands
        // into it instead of sizing to its children.
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$_difficultyLabel · ${_config.size}×${_config.size}',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            // ⭐ THE FINAL TIME, READ ONCE RATHER THAN LISTENED TO. [_stopClock]
            // already ran — [_checkWin] calls it BEFORE raising this dialog —
            // and its last statement flushes `_stopwatch.elapsed` into the
            // notifier, so `_elapsed.value` is exact to the winning move rather
            // than to the last tick. The game is terminal, `_ticker` is null and
            // nothing can write the notifier again, so a `ValueListenableBuilder`
            // here would subscribe to a value that cannot change.
            //
            // ⛔ UNCONDITIONAL, AND DELIBERATELY NOT GATED ON
            // [GameScreen.timerVisible] — Splendid's behaviour, taken here as a
            // decision rather than inherited by accident. That setting hides the
            // RUNNING clock, which is the pressure a player switches it off to
            // escape; the final time is the RESULT of the game and not a
            // pressure on it. ⚠️ THE CONSEQUENCE, STATED SO IT IS NOT A
            // SURPRISE: with `timerVisible` false the header shows nothing all
            // game and this line still shows a time at the end. The header's own
            // gate comment records the same split from the other side.
            Text(
              _formatElapsed(_elapsed.value),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 40,
                fontWeight: FontWeight.w700,
                letterSpacing: 3,
                color: cs.primary,
              ),
            ),
            // ⭐ ABSORBED FROM WHAT THE DESIGN SCHEDULED AS ST3, AND THE MERGE
            // WAS FORCED RATHER THAN CHOSEN: `_isNewBestTime` assigned by ST2
            // and read only by a later commit is a private field that is never
            // read, which `unused_field` reports as a warning — measured with a
            // throwaway probe, not assumed, and `// ignore:` was declined. So
            // the reader lands with the writer.
            //
            // ⛔ IT RENDERS THE STORED VERDICT, NEVER A RE-COMPARISON. The value
            // came back from the same expression that wrote the record, so this
            // label cannot claim a best time the store did not keep.
            if (_isNewBestTime) ...[
              const SizedBox(height: 8),
              Text(
                'New best time!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: cs.primary,
                ),
              ),
            ],
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        // ⛔ ONE ACTION SLOT HOLDING A `Column`, NOT TWO ACTION ENTRIES — the
        // shape [_showGameOverDialog] already uses, adopted here for its stated
        // reason: `AlertDialog` lays actions out in an `OverflowBar`, a ROW that
        // wraps only once it overflows, so two entries stack or don't depending
        // on the device width.
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ⭐ PRIMARY, because it is the action that leads anywhere.
              TextButton(
                // ⛔ `popUntil(isFirst)` POPS THE DIALOG *AND* THIS SCREEN IN ONE
                // WALK. The stack is [`SelectionScreen`, this screen, dialog] and
                // only the first survives, which is why one call replaces a pop
                // plus a navigation.
                //
                // ⚠️ THE `dialogContext`-VS-`context` RULE THE `Close` BUTTON
                // BELOW FOLLOWS DOES NOT APPLY HERE AND MUST NOT BE COPIED AS IF
                // IT DID. That rule is about `pop()`, which removes exactly ONE
                // route, so which route the context names decides what goes.
                // `showDialog` defaults to the ROOT navigator and this screen
                // sits under that same navigator, so both contexts resolve to one
                // `NavigatorState` and `popUntil` walks one stack either way.
                //
                // ⛔ AN ADDRESSABLE `onPressed`, NEVER A `.then()` ON
                // `showDialog`'s FUTURE. The interstitial hook lands on THIS
                // BUTTON when ads arrive, and Splendid hooks its New-Game and
                // abandon buttons individually with the reason written out: the
                // game-over dialog's replay action ALSO dismisses the dialog, so
                // a dismissal-level hook would fire a fullscreen ad onto a fresh
                // puzzle — mid-puzzle, which the ad rules forbid outright. A
                // future-based navigation would work today and foreclose that.
                onPressed: () =>
                    Navigator.of(dialogContext).popUntil((r) => r.isFirst),
                child: const Text(
                  'New Game',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                // The DIALOG's context, not the screen's — popping the screen's
                // would take the route the dialog sits on.
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Two actions: [_onPlayAgain], which restarts this puzzle in place, and a
  /// plain dismiss.
  ///
  /// ⛔ THE TWO DIALOGS NOW OFFER DIFFERENT EXITS, DELIBERATELY.
  /// [_showCompletionDialog] leads back to the selection screen; this one leads
  /// back into the SAME puzzle. ⚠️ THIS READ *"[_showCompletionDialog] is the
  /// dismiss-only one … terminal navigation is absent from both dialogs"* — true
  /// until that dialog gained "New Game", and kept here as the record of when
  /// the two diverged. [_showCompletionDialog] carries the full record of the R6
  /// premise this retires.
  ///
  /// ⏸ WHAT IS STILL ABSENT HERE IS A NEW-GAME EXIT. A player who loses can
  /// replay or dismiss, and reaches the selection screen only through the
  /// header's close button. Whether this dialog should lead out the way the win
  /// dialog does is a product call, not an oversight.
  void _showGameOverDialog() {
    final cs = Theme.of(context).colorScheme;
    // ⚠️ DERIVED AGAIN RATHER THAN HOISTED TO A FIELD — Splendid derives it per
    // dialog too, and the two dialogs are raised from different terminal paths
    // with nothing shared between them. [_showCompletionDialog] carries the full
    // record of WHY the card must be forced opaque in wallpaper mode.
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: wallpaperActive ? const Color(0xFF2A2A2A) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Game over', textAlign: TextAlign.center),
        content: Text(
          'You have made ${widget.mistakeLimit} mistakes.',
          textAlign: TextAlign.center,
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
        actionsAlignment: MainAxisAlignment.center,
        // ⛔ ONE ACTION SLOT HOLDING A `Column`, NOT TWO ACTION ENTRIES — copied
        // from Splendid WITH its reason (its app/lib/main.dart:1226-1229).
        // `AlertDialog` lays actions out in an `OverflowBar`, i.e. a ROW that
        // only wraps once it overflows, so two actions — one of them four words
        // long — stack or don't depending on the device width. One `Column` in
        // one slot stacks them the same way everywhere.
        actions: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ⭐ PRIMARY, AND THAT IS A JUDGEMENT ABOUT THIS SCREEN RATHER
              // THAN A COPY: "Close" leaves the player on a DEAD BOARD, because
              // THIS dialog wires no way off it. ⚠️ THIS READ "neither dialog
              // wires terminal navigation", which stopped being true when
              // [_showCompletionDialog] gained "New Game" — the win dialog leads
              // out, this one does not. Replay is still the only action here
              // that leads anywhere, so it leads.
              TextButton(
                // ⛔ POP FIRST, RESET SECOND — Splendid's order (its
                // app/lib/main.dart:1270-1272). The dialog is the topmost route,
                // so this pops IT and leaves `GameScreen` mounted: the same
                // `State`, the same `KillerPuzzle` and `Board` already in
                // memory. Nothing is generated, nothing is served, nothing
                // navigates.
                //
                // ⚠️ THE DIALOG'S CONTEXT, NOT THE SCREEN'S — the same rule the
                // Close button below already follows. The screen's context would
                // pop the route the dialog is sitting on.
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  _onPlayAgain();
                },
                child: const Text(
                  'Play this again',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Restarts THIS puzzle from its served position — the game-over dialog's
  /// "Play this again".
  ///
  /// ⭐ THE BOARD IS RE-COPIED FROM `widget.puzzle.board`, AND THAT IS THE WHOLE
  /// MECHANISM — it is the identical call `initState` makes. ⛔ THERE IS
  /// DELIBERATELY NO GRID SWEEP AND NO `_isGiven` READ. Splendid rebuilds its
  /// board by walking every cell and zeroing the ones its mask says are not
  /// givens (its app/lib/main.dart:1414-1418), because it plays on its ONLY
  /// `Board` and mutates it in place, so the served position is gone and the mask
  /// is the only way back. Killer never lost it: `_board` is a copy and
  /// `widget.puzzle.board` is still the pristine givens grid (§1.2). Porting the
  /// sweep would be reconstructing, cell by cell, a thing we still hold.
  ///
  /// ⭐ AND IT CANNOT TOUCH THE CAGES, STRUCTURALLY RATHER THAN BY CARE.
  /// `Board.copy()` copies cell values; the cages live on `KillerPuzzle`, which
  /// is `widget` data this method never writes — and `KillerPuzzle.copyWith`
  /// accepts only `board` and `solution`, so it has no way to replace a partition
  /// even if something tried. Invariant #5 is upheld by the types here, not by
  /// this comment.
  ///
  /// ⛔ IT RE-SERVES THE IDENTICAL PUZZLE. No `PoolLoader`, no generation, no
  /// randomness of any kind — the seeded/deterministic behaviour of the pool is
  /// untouched because nothing here draws.
  ///
  /// ⚠️ PARAMETERLESS, UNLIKE SPLENDID'S `_onResetGame({bool asReplay = false})`.
  /// That flag serves a SECOND caller (Settings > "Reset current game"); Killer
  /// has no such caller, so a parameter would take one value at its one call
  /// site. When a settings-reset entry point lands, it either adds the parameter
  /// or both callers share a private reset.
  ///
  /// ⛔ THIS READ *"`_isReplay` IS NOT PORTED for the same reason — it exists
  /// solely to bar a replay from taking a best time, and Killer has no stats to
  /// bar it from"*, AND THE STATS RUNG FALSIFIED BOTH HALVES. `_isReplay` IS
  /// ported, with two write sites (here and [_restoreFromSnapshot]); it rides
  /// the save envelope; and [_checkWin] reads it as
  /// `eligibleForBestTime: !isReplay`. Killer now has stats to bar a replay
  /// from. **The parameter half above still holds — only the field half went
  /// false.**
  void _onPlayAgain() => _restartAttempt(rearmStarted: true);

  /// Resets the live board to its starting position, for BOTH the game-over
  /// dialog's replay and the settings screen's reset.
  ///
  /// ⛔ ONE LINE DIFFERS BETWEEN THE TWO CALLERS, AND IT IS [rearmStarted].
  /// Everything else — the board re-copy, the notes, both stacks, the counters,
  /// the flags, the clock and the save clear — is identical, which is why this
  /// is an extraction of [_onPlayAgain] rather than a second reset path written
  /// beside it.
  ///
  /// ⛔ THE PARAMETER NAMES THE *STARTED GATE*, NOT "IS THIS A REPLAY", AND THAT
  /// IS DELIBERATE. Splendid's `_onResetGame({bool asReplay})` fuses two effects
  /// into one flag; Killer's decision SPLITS them, because a reset is ineligible
  /// for a best time (like a replay) AND already counted as started (unlike
  /// one). A parameter called `asReplay` would make the reset call read
  /// `asReplay: false` while the body sets `_isReplay = true` — a lie at the
  /// call site.
  ///
  ///   `rearmStarted: true`  — REPLAY. `_gameStarted` goes false, so the next
  ///                           digit re-fires `recordGameStarted`: a replay is a
  ///                           NEW attempt and counts as its own game.
  ///   `rearmStarted: false` — RESET. `_gameStarted` is UNTOUCHED. The game was
  ///                           already counted when its first digit landed;
  ///                           re-arming would record a SECOND start for one
  ///                           game and silently deflate success %.
  ///
  /// ⭐ `_isReplay` IS SET UNCONDITIONALLY, BY BOTH. It is the ineligibility
  /// flag, and both paths hand the player a board they have already worked on.
  /// *(This is the divergence from Splendid, whose settings reset stays eligible
  /// for a record.)*
  void _restartAttempt({required bool rearmStarted}) {
    // ⛔ OUTSIDE THE `setState`, AND BEFORE IT — [_onPause]'s shape. It drives the
    // stopwatch, the ticker and a notifier; none of those is widget state.
    _restartClock();
    setState(() {
      _board = widget.puzzle.board.copy();
      // ⛔ `List.generate` PER CELL, NEVER `List.filled` — a filled list stores
      // ONE Set reference in every slot, so the first note written after a replay
      // would appear in all 81 cells. Same trap `initState` names.
      _notes = List.generate(
        _config.size,
        (_) => List.generate(_config.size, (_) => <int>{}),
      );
      // ⛔ A CORRECTNESS FIX, NOT TIDINESS — THIS IS THE SUBTLEST LINE HERE. A
      // `_GameSnapshot` holds a FULL board-and-notes copy, so a stack that
      // survived the reset would let the very next Undo restore the FINISHED
      // game's board — walking the player back into the position they just lost
      // from, on a board that now says it is a fresh attempt.
      _undoStack.clear();
      _redoStack.clear();
      _mistakeCount = 0;
      // ⛔ FROM THE WIDGET, NOT FROM A REMEMBERED FIELD. A replay is a fresh
      // attempt at the SAME budget the game was served with — not a settings
      // re-read, and not whatever is left over.
      _hintsRemaining = widget.hintBudget;
      _completed = false;
      _failed = false;
      _paused = false;
      _selected = null;
      _shakingCell = null;
      // ⛔ THE ONE PARAMETERISED LINE, AND THE ONLY DIFFERENCE BETWEEN A REPLAY
      // AND A RESET. A replay is a NEW attempt, so its first digit must re-fire
      // the once-per-game `started` event — which is `CLAUDE.md`'s stats rule
      // (a game counts as started on the first DIGIT, not on a button) and
      // Splendid's semantics. ⚠️ A RESET MUST NOT COME THROUGH HERE: the game
      // it resets was already counted, and re-arming would record a SECOND
      // start for one game, deflating success % by a number nothing would ever
      // reconcile.
      if (rearmStarted) _gameStarted = false;
      // ⛔ UNCONDITIONAL — SET BY BOTH CALLERS, BECAUSE BOTH PRODUCE A BOARD
      // THAT MAY NOT SET A RECORD. ⚠️ THIS READ *"THE FIRST OF THE FIELD'S TWO
      // WRITE SITES, AND IT IS UNCONDITIONALLY `true` BECAUSE THIS METHOD HAS
      // ONE CALLER — the game-over dialog's 'Play this again'. Splendid
      // parameterises the same assignment only because its reset ALSO serves
      // Settings; a parameter here would take one value at one site."* **Both
      // halves went false at P4c**: there are two callers and there IS a
      // parameter — it just does not govern this line.
      //
      // ⛔ SO THE FIELD NOW MEANS "THIS RUN MAY NOT SET A BEST TIME", WHICH IS
      // WIDER THAN ITS NAME. Its single reader ([_checkWin]'s
      // `eligibleForBestTime: !isReplay`) is unchanged and correct under either
      // reading; what changed is that a reset also trips it, which is the
      // product decision this rung carries and Splendid does not.
      _isReplay = true;
      // ⚠️ CLEARED WITH THE ATTEMPT, MATCHING SPLENDID'S OWN RESET. A replay can
      // never take a best time, so the next completion assigns `false` here
      // anyway — but leaving a stale `true` across the restart would mean the
      // field briefly describes a game that is over.
      _isNewBestTime = false;
      _boardVersion++;
    });
    // ⛔ THIS PATH CLEARS INSTEAD OF SAVING, AND IT IS THE ONLY ONE THAT DOES.
    // ⚠️ THIS READ *"six mutating paths call [_persist]"* — A STALE COUNT,
    // CORRECTED BY MEASUREMENT RATHER THAN BY GUESS: there are **SEVEN**
    // `_persist()` call sites — `_stopClock`'s lifecycle `inactive` leg,
    // `_onDigit` TWICE (the note branch and the digit branch), `_onErase`,
    // `_undo`, `_redo` and `_onHint`. *(`_persist`'s own doc comment still says
    // "five"; that one is owed to the docs sweep, not fixed here.)*
    //
    // The open question recorded here ("should a replay SAVE the fresh position
    // or CLEAR the save?") is RESOLVED TO CLEAR, matching Splendid (its
    // app/lib/main.dart:1405).
    //
    // ⭐ THE REASON IS RE-DERIVABILITY, NOT CONVENTION. Every field the `setState`
    // above writes is a constant, a zero, or read straight off `widget.puzzle` /
    // `widget.hintBudget` — immutable widget data. So a saved replay carries no
    // information the fresh screen could not rebuild, and its only distinct
    // effect would be to offer Resume on a board the player has not begun.
    //
    // ⭐ AND THE CLEAR IS LOAD-BEARING AGAIN ON THE RESET PATH, WHICH IT WAS NOT
    // ON THE REPLAY ONE. P1.5 recorded that `_onPlayAgain`'s clear had become
    // unreachable-as-a-real-clear once the terminal paths cleared first — a
    // MID-GAME reset happens with a live save on disk, so this line removes
    // something real again.
    unawaited(SavedGameStore(_scope).clear());
  }

  /// The settings screen's "Reset current game", threaded in by [_openSettings].
  ///
  /// ⛔ IT DOES NOT POP, AND THAT IS THE SHARPEST TRAP IN THIS PATH.
  /// `SettingsScreen._confirmReset` ALREADY popped the settings route before
  /// invoking this — Splendid's order, ported at P4a — so the game screen is
  /// already the visible route by the time this runs. **A `Navigator.pop()`
  /// here would pop the GAME screen**, dumping the player onto the selection
  /// screen holding a board they had just chosen to keep playing.
  ///
  /// ⚠️ `mounted`-GUARDED BECAUSE THIS IS THE ONE ENTRY POINT INVOKED BY A
  /// FOREIGN WIDGET'S CALLBACK after an async dialog. Every reachable case has
  /// this screen alive underneath the popped route; the guard costs one line and
  /// [_restartAttempt] calls `setState`, which throws on a disposed `State`.
  void _onResetGame() {
    if (!mounted) return;
    _restartAttempt(rearmStarted: false);
  }

  /// ⛔ THIS SCREEN DOES NOT PERSIST ANYTHING, AND RESUME DOES NOT WORK. The body
  /// is empty ON PURPOSE and this comment is the only thing that keeps that from
  /// being a lie — a method that looks like it saves and does not is worse than
  /// no method at all (§7.2).
  ///
  /// ⭐ THE CALL SITES EXIST FROM DAY ONE BECAUSE RETROFITTING THEM IS THE RISK.
  /// A save wired into all but one mutating path is a corruption that shows up
  /// only as a lost move, so the calls are written while the mutation path is
  /// being designed rather than afterwards.
  ///
  /// ⛔ ITS CALL SITES ARE **SEVEN**, COUNTED RATHER THAN REMEMBERED:
  /// `_stopClock`'s lifecycle `inactive` leg, `_onDigit` TWICE (the note branch
  /// and the digit branch), `_onErase`, `_undo`, `_redo` and `_onHint`.
  ///
  /// ⚠️ THIS READ *"ITS CURRENT CALLERS ARE `_onDigit`, `_onErase`, `_undo`,
  /// `_redo` and `_onHint` — five, since G4 discharged the hint half of the debt
  /// this comment used to carry. **RESTORE STILL HAS TO JOIN THEM when
  /// persistence lands**"*. **Two of its three errors were always errors** — it
  /// missed the lifecycle leg and it counted `_onDigit` once where the method
  /// calls this on two separate branches — and the third (the restore debt) was
  /// discharged by the persistence rung. ⛔ **A count that has to be re-counted
  /// on every new mutating path is a stale claim waiting to happen; if this
  /// number goes wrong again, DROP it rather than re-count it.**
  ///
  /// ⚠️ `_onPlayAgain` AND `_onResetGame` ARE NOT AMONG THEM AND MUST NOT BE:
  /// both CLEAR the save instead of writing one.
  ///
  /// ⭐ THE STORE IT WAS WAITING FOR NOW EXISTS. This comment read "THERE IS
  /// NOTHING TO CALL YET … No `GameStateRepository` analogue exists anywhere in
  /// Killer", which persistence commit 1 falsified: `SavedGameStore` is that
  /// analogue, and `SavedGame` is the envelope composing `KillerPuzzle`'s JSON
  /// with the play board, notes, stacks and counters. `SeenStateStore` remains
  /// what it always was — the LRS seen-map, which knows nothing about a board.
  ///
  /// ⛔ THE TERMINAL GUARD LIVES HERE, AT THE SINK, NOT AT THE CALL SITES, AND
  /// THAT PLACEMENT IS LOAD-BEARING. `_onDigit`, `_onErase` and `_onHint` each
  /// guard their own head, so they cannot reach this on a finished board — but
  /// [_undo] and [_redo] have NO terminal guard of their own; they return early
  /// only on an empty stack. A guard replicated at call sites would therefore
  /// miss exactly the two paths that need it. One guard, at the sink, covers
  /// every caller including any added later.
  ///
  /// ⭐ AND IT IS REACHED WITH THE FLAGS ALREADY SET. `_onDigit`'s tail runs
  /// `_checkLoss()` then `_checkWin()` BEFORE this call, and both flip their flag
  /// inside a `setState` whose closure runs SYNCHRONOUSLY — only the rebuild is
  /// deferred. So a winning or losing move arrives here with `_completed` or
  /// `_failed` already true and is never written as a resumable position. That
  /// is the ordering §7.3 and Splendid's own `_saveGame` comment both describe,
  /// and it stopped being unobservable the moment this body was written.
  ///
  /// ⚠️ `unawaited`, NEVER `await`. This method is `void` and every caller is a
  /// synchronous handler; making it `async` would force each of them to yield,
  /// and `_onDigit`'s once-only `_completed` flip depends on that tail staying
  /// synchronous. Same posture as `_playApplause`, for the same reason.
  ///
  /// ⭐ `elapsedMs` IS THE FULL TOTAL AS OF COMMIT 4, AND THIS READ "PLAIN
  /// STOPWATCH TIME … the offset field does not exist yet". It does now:
  /// [_elapsedAtRestore] carries time from a resumed session, and this line adds
  /// it. The envelope field it feeds is unchanged — only what feeds it moved.
  void _persist() {
    if (_completed || _failed) return;
    unawaited(
      SavedGameStore(_scope).save(
        SavedGame(
          // ⛔ NOT COPIED, AND THAT IS CORRECT. `_puzzle` is `widget.puzzle`,
          // immutable for the life of the screen, and [_board] is already a copy
          // of its board — so nothing here can write through to it.
          puzzle: _puzzle,
          difficulty: widget.difficulty,
          board: _board.copy(),
          notes: _copyNotes(_notes),
          // ⛔ THE CONVERSION IS INLINE AND PRIVATE ON PURPOSE. `SavedSnapshot`
          // must not import this screen's `_GameSnapshot`, and `_GameSnapshot`
          // must not know persistence exists — so neither type gains a
          // dependency on the other and the mapping lives at the one seam that
          // legitimately sees both.
          //
          // ⛔ AND THE SNAPSHOT BOARD IS COPIED FOR A SPECIFIC, SUBTLE REASON:
          // [_undo] rebinds `_board = s.board` after popping, so a snapshot's
          // board can BECOME the live board and be written through afterwards.
          // Its notes are already safe — undo rebuilds those with `Set.of` — but
          // they are copied here too, because a half-applied copy looks safe and
          // is not.
          undo: [
            for (final s in _undoStack)
              SavedSnapshot(board: s.board.copy(), notes: _copyNotes(s.notes)),
          ],
          redo: [
            for (final s in _redoStack)
              SavedSnapshot(board: s.board.copy(), notes: _copyNotes(s.notes)),
          ],
          paused: _paused,
          mistakeCount: _mistakeCount,
          hintsRemaining: _hintsRemaining,
          // ⛔ THE ANTI-FARM COUNTER RIDES THE SAVE, WHICH IS THE WHOLE REASON
          // it is in the envelope at all. Left in memory a player could
          // background and reopen to refill the allowance; persisted, the cap
          // survives the resume that `_restoreFromSnapshot` seeds it back on.
          hintsGranted: _hintsGranted,
          // ⭐ BOTH RIDE THE SAVE SO A RESUME IS HONEST ABOUT WHAT IT RESUMES:
          // whether this board was already a replay, and whether the player had
          // actually begun it. Neither is re-derivable from anything else in the
          // envelope.
          isReplay: _isReplay,
          gameStarted: _gameStarted,
          // ⛔ THE OFFSET IS PART OF THE SAVED TOTAL. Writing bare
          // `_stopwatch.elapsed` would silently truncate a resumed game's history
          // to whatever accrued since the resume, losing it on every save.
          elapsedMs:
              (_stopwatch.elapsed + _elapsedAtRestore).inMilliseconds,
        ),
      ),
    );
  }

  /// A deep copy of a notes grid — new rows, new columns, new `Set`s.
  ///
  /// ⛔ EVERY LAYER, AND THE INNERMOST ONE IS THE POINT. `List.of(notes)` copies
  /// the row list and leaves every `Set` shared, which is exactly the aliasing
  /// this exists to prevent: `_onDigit` mutates `_notes[r][c]` IN PLACE, so a
  /// shared `Set` is written through no matter how many outer lists were copied.
  List<List<Set<int>>> _copyNotes(List<List<Set<int>>> notes) => [
        for (final row in notes) [for (final cell in row) Set<int>.of(cell)],
      ];

  /// Digits the player has placed `size`-many times — greyed in the pad.
  ///
  /// ⛔ COUNTS PLACED CELLS, NEVER CELLS THAT MATCH THE SOLUTION, and this must
  /// not be "improved" into a correctness check: counting correctness would leak
  /// the solution. A player could place nine 7s, see the button stay black, and
  /// learn for free that one is wrong — a free error-checker that defeats the
  /// mistake limit before G4 even builds it. The button reflects what the player
  /// DID, not what is true.
  ///
  /// ⭐ RECOMPUTED IN `build`, NEVER CACHED. Every mutation already goes through
  /// `setState`, so a derived value costs 81 int reads and can never go stale — a
  /// cached set would be new state to invalidate on every mutating path, which is
  /// exactly the staleness `_boardVersion` exists to make impossible.
  ///
  /// Givens fall in for free (non-zero cells like any other). Notes do NOT count:
  /// they live in `_notes`, which this never reads.
  Set<int> _exhaustedDigits() {
    final counts = List<int>.filled(_config.size + 1, 0);
    for (var r = 0; r < _config.size; r++) {
      for (var c = 0; c < _config.size; c++) {
        final v = _board.valueAt(r, c);
        if (v != 0) counts[v]++;
      }
    }
    final exhausted = <int>{};
    for (var d = 1; d <= _config.size; d++) {
      if (counts[d] >= _config.size) exhausted.add(d);
    }
    return exhausted;
  }

  /// The pause cover — an opaque lid over the board with a resume affordance.
  ///
  /// ⛔ IT MUST HIDE THE BOARD COMPLETELY, WHICH IS THE FEATURE AND NOT A STYLE
  /// CHOICE. A translucent or blurred cover would leave a Killer board partly
  /// readable — and a cage board leaks MORE through a scrim than a classic one,
  /// because cage outlines and sum labels are large high-contrast shapes that
  /// survive what would smudge a digit. `scaffoldBackgroundColor` is fully
  /// opaque and matches the page around the board, so the board reads as gone
  /// rather than as obscured.
  ///
  /// ⛔ NO WALLPAPER VARIANT. Splendid branches here on its wallpaper mode (its
  /// app/lib/main.dart:1710-1746, a blurred photo under a tint). Killer ships no
  /// wallpaper JPGs and this screen is deliberately not wrapped in
  /// `AppBackground`, so that branch would be dead code guarding an asset that
  /// does not exist.
  ///
  /// ⛔ NO `ClipRRect` HERE. The `Stack` this returns into is already inside the
  /// board's, so the cover inherits the rounded corners; adding a second would
  /// be two statements of one radius, free to drift.
  ///
  /// ⭐ `Positioned.fill` RATHER THAN A BARE `Container`. Splendid relies on
  /// `Container(alignment:)` expanding to fill its loose constraints — true, but
  /// a side effect of `alignment` being non-null, so deleting the centring would
  /// silently shrink the cover to its content and uncover the board. This states
  /// the intent instead of inheriting it.
  Widget _pauseOverlay(ColorScheme cs) {
    return Positioned.fill(
      // ⛔ THE TAP TARGET IS THE WHOLE COVER, not just the icon — the overlay is
      // what the player's finger lands on when they tap the board to carry on.
      child: GestureDetector(
        onTap: _onResume,
        child: Container(
          color: Theme.of(context).scaffoldBackgroundColor,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.play_circle_outline_rounded,
                size: 56,
                color: cs.primary,
              ),
              const SizedBox(height: 12),
              Text(
                'Tap to resume',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Derived here, never stored (§1.3) — a parameter of the widget, not state
    // of the screen. It reads `_board`, the in-progress grid, not `_puzzle`.
    //
    // ⭐ GATED ON [GameScreen.sameNumberHighlight]. Killer shipped WITHOUT this
    // gate on purpose — dropped rather than defaulted or stubbed — so that it
    // could be added back together with the field that drives it. This is that
    // addition; the setting and its consumer arrive in one change.
    //
    // ⚠️ OFF RESOLVES TO 0, WHICH IS NOT A NULL-SHAPED ABSENCE: 0 is the
    // sentinel `GridPainter` already honours, the same value this passes when
    // nothing is selected. The gate reuses an existing meaning rather than
    // pushing a nullable through the painter.
    //
    // ⛔ IT GATES THE HIGHLIGHT, NEVER THE SELECTION. `_selected` is untouched
    // and `_onCellTap` never reads this — a player with the setting off still
    // selects cells and still sees the selection.
    final highlightedDigit =
        (!_sameNumberHighlight || _selected == null)
            ? 0
            : _board.valueAt(_selected!.$1, _selected!.$2);

    // ⭐ THE BOARD'S PALETTE SWITCH. `SudokuGrid` defaults this false, so
    // omitting it painted `GridColors.dark()` over the photo — the wallpaper
    // set existed and nothing reached it. Derived the way every other consumer
    // derives it (`settings_screen.dart`'s own `wallpaperActive`), against the
    // notifier's value.
    //
    // ⛔ A PLAIN `.value` READ, NOT A `ValueListenableBuilder`, AND P4b IS THE
    // RE-CHECK THIS COMMENT ASKED FOR. It read: *"settings is reachable only
    // from `SelectionScreen`, so the wallpaper cannot change while this screen
    // is mounted; and if it ever could, `main.dart` swaps the MaterialApp theme
    // on the same notifier and this build reads `Theme.of(context)`, so the
    // rebuild arrives through the theme dependency. If a settings route is ever
    // added to THIS screen, neither reason is load-bearing — re-check then."*
    //
    // ⛔ THE FIRST REASON IS NOW FALSE AND IS STRUCK; THE SECOND SURVIVES AND IS
    // WHAT THIS READ RESTS ON. A settings route exists on this screen, so the
    // wallpaper CAN change while it is mounted — but `main.dart` still swaps the
    // theme on that same notifier, this `build` still reads `Theme.of(context)`,
    // and the rebuild still arrives through the theme dependency.
    // ⚠️ Belt and braces: [_openSettings] `setState`s on return anyway.
    // **So no `ValueListenableBuilder` is needed — that was checked, not
    // assumed.**
    final wallpaperActive = appWallpaperNotifier.value != AppWallpaper.none;

    // ⭐ WRAPPED IN `AppBackground`. It was deferred while no wallpaper JPG
    // shipped — a non-`none` `appWallpaperNotifier` would have called
    // `Image.asset` on a missing file, gated only by the notifier's default —
    // and the appearance rung shipped the images and the `assets/wallpapers/`
    // pubspec entry, which is what closed that gap.
    //
    // ⛔ IT ALSO SUPPLIES THIS SCREEN'S SYSTEM-BAR OVERLAY STYLE, which the
    // refusal cost and which is the more easily lost half: `AppBackground`'s
    // `AnnotatedRegion` covers screens WITHOUT an `AppBar`, and it wraps the
    // no-wallpaper branch as well, so this is not conditional on a photo being
    // active. Removing the wrap would unstyle the bars, not just stop painting.
    //
    // ⚠️ INSIDE THE `Scaffold`, OUTSIDE THE `SafeArea`: the wallpaper reaches
    // the physical edges while the board and its controls stay within the
    // insets. The reverse order would inset the photo and band the screen.
    //
    // ⚠️ THE WALLPAPER READS *THROUGH* THE BOARD, NOT AROUND IT — AND THIS
    // COMMENT SAID THE OPPOSITE UNTIL THE TINT LANDED. It claimed "the board is
    // not transparent and must not become so, `GridPainter` paints its own cell
    // fills". `GridPainter`'s phase 1 sits entirely inside `if (selected !=
    // null)` and fills ONLY the selected cell, the same-number cells and the
    // selection's row/col/box; every other cell has no fill at all. So an
    // unselected board is transparent, and always was.
    //
    // ⭐ THAT IS WHAT `wallpaperBoardTint` IS FOR: it paints BELOW the grid, so
    // it darkens the photo showing through those transparent cells and leaves
    // the ink alone. See the board `Stack` below.
    //
    // ⛔ WHAT WAS TRUE IN THE OLD COMMENT AND STAYS TRUE: `GridColors.wallpaper()`
    // is a different PALETTE, not a different opacity. Do not "fix" contrast by
    // making ink translucent, and do not give the board an opaque backing to
    // dodge the question — the photo showing through is the design.
    return Scaffold(
      // ⛔ A PAGE-LEVEL `Stack`, AND THE CELEBRATION IS ITS LAST CHILD — above
      // the page content, below the completion dialog (a Navigator overlay
      // route), and OUTSIDE the board's `ClipRRect` so it is never clipped to
      // the rounded 8pt board rect. Splendid's shape (its main.dart:1569).
      //
      // ⚠️ THE `AppBackground` SUBTREE IS DELIBERATELY NOT RE-INDENTED — the
      // same call this file already made when `AppBackground` wrapped
      // `SafeArea`, which is why `child: SafeArea(` and `child: Column(` sit at
      // the same indent below and why two closes stack at the tail. Re-indenting
      // would churn ~30 lines of comment for no behavioural change.
      //
      // ⭐ STRUCTURALLY INERT FOR THE BOARD, AND `kBoardSideAtSE` IS WHAT SAYS
      // SO. The default loose fit loosens the MINIMUM and leaves maxWidth /
      // maxHeight untouched; the `Column` is `MainAxisSize.max` so it still
      // takes maxHeight, and `_ControlRow`'s `Row` has `Expanded` children so it
      // still takes maxWidth. The gate passing is the evidence, not this.
      body: Stack(
        children: [
          AppBackground(
        child: SafeArea(
        child: Column(
          children: [
            // Header — 56 high and CONTENT-INDEPENDENT: the Padding and the
            // SizedBox fix it, and the Stack inside cannot move the board no
            // matter what it holds.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SizedBox(
                height: 40,
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        icon: const Icon(Icons.close_rounded),
                        color: cs.onSurfaceVariant,
                        iconSize: 22,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        // ⚠️ `maybePop`, NOT `pop`. In a widget test this screen
                        // is pumped directly with nothing beneath it, where
                        // `maybePop` is a no-op; pushed for real, it pops. The
                        // abandon-confirm dialog and its `_gameStarted` gate are
                        // G4 — this button is a plain back.
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ),
                    // ⭐ THE CENTRE SLOT, NOW FILLED. The header is a fixed 40pt
                    // `SizedBox`, so this text cannot move the board however it
                    // renders — `kBoardSideAtSE` is the gate on that.
                    //
                    // ⛔ THE `ValueListenableBuilder` WRAPS THE `Text` AND
                    // NOTHING ELSE, WHICH IS THE WHOLE POINT (see [_elapsed]).
                    // Widening it — to the `Align`, to the `Stack`, to the
                    // header `Padding` — would put a once-a-second rebuild back
                    // on a subtree that has no business repainting, and the
                    // cost grows with whatever lands in the header next.
                    //
                    // ⛔ GATED ON [GameScreen.timerVisible], AND THE GATE IS
                    // DISPLAY-ONLY. The `Stopwatch` and its tick are untouched
                    // by it: `_restartClock`, `_startTicker` and `_stopClock`
                    // all run exactly as before with the clock hidden, because
                    // TRACKING is what "best completion time per level+size"
                    // needs and it must not depend on whether the player is
                    // shown the number. Splendid draws the same line.
                    //
                    // ⚠️ AND THE GATE IS SCREEN-LOCAL, NOT SCREEN-WIDE — this
                    // comment read as though it governed every clock on the
                    // screen, which was true only while this was the only one.
                    // [_showCompletionDialog] now shows the FINAL time
                    // UNCONDITIONALLY: the setting hides the RUNNING clock,
                    // which is the pressure a player switches it off to escape,
                    // and a result is not a pressure. ⛔ So `timerVisible: false`
                    // means no clock here for the whole game AND a time in the
                    // dialog at the end. That is the intended shape, not a leak.
                    //
                    // ⚠️ A COLLECTION-`if`, NOT A `SizedBox.shrink()` TERNARY.
                    // Splendid needs the shrink because its slot sits inside a
                    // `Center`; this slot is a direct `Stack` child, so an
                    // absent child is expressible — and it is the same idiom the
                    // pause overlay below already uses. The header is a fixed
                    // 40pt `SizedBox`, so removing this child cannot move the
                    // board either way; `kBoardSideAtSE` is the gate on that.
                    if (_timerVisible)
                      Align(
                      alignment: Alignment.center,
                      child: ValueListenableBuilder<Duration>(
                        valueListenable: _elapsed,
                        builder: (context, elapsed, _) => Text(
                          _formatElapsed(elapsed),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 2,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                    // ⭐ THE RIGHT SLOT, NOW HOLDING PAUSE. One button that
                    // swaps BOTH its icon and its handler on [_paused] —
                    // Splendid's shape (its app/lib/main.dart:1622-1636), where
                    // the two states are one control rather than two stacked
                    // ones that could both be visible.
                    //
                    // ⚠️ IT KEEPS ITS 40x40 TAP TARGET WITH ZERO PADDING, which
                    // is what lets it sit in the fixed 40pt header without
                    // touching the board — `kBoardSideAtSE` is the gate.
                    //
                    // ⛔ THE SETTINGS BUTTON THAT SHARES THIS SLOT IN SPLENDID
                    // IS DELIBERATELY ABSENT HERE, AND ITS ABSENCE IS A
                    // DECISION RATHER THAN A GAP. This screen reads all five
                    // settings at CONSTRUCTION — `SelectionScreen._onPlay`
                    // resolves the store and threads them in — so a mid-game
                    // write could not reach the live board, and a gear here
                    // would offer a control that silently does nothing until
                    // the next game. The entry point is the SELECTION screen's
                    // gear (`ff8bf27`), which is the surface where a write
                    // takes effect.
                    // ⭐ A `Row` AS OF P4b — THIS SLOT HELD A BARE `IconButton`
                    // UNTIL THE GEAR ARRIVED, and the comment that stood here
                    // said the settings button was "DELIBERATELY ABSENT ...
                    // because this screen reads all five settings at
                    // CONSTRUCTION, so a mid-game write could not reach the
                    // live board". ⛔ **That objection was not waived, it was
                    // ANSWERED**: the three DISPLAY settings are now `State`
                    // fields re-read by [_openSettings], and the two budgets
                    // stay construction-time and are frozen in the settings UI
                    // itself. The gear only offers what can take effect.
                    //
                    // ⛔ ORDER IS [pause, settings], SO THE GEAR IS OUTERMOST
                    // RIGHT and pause sits immediately left of it. This matches
                    // Splendid, whose own comment records the same order as a
                    // deliberate swap ("Pause/Resume now sits BEFORE Settings").
                    //
                    // ⚠️ `MainAxisSize.min` IS REQUIRED — a `Row` in a `Stack`
                    // child would otherwise take the full width and the
                    // `Align`'s right edge would stop meaning anything.
                    //
                    // ⭐ BOTH BUTTONS STAY 40x40 WITH ZERO PADDING, which is
                    // what keeps the header at its fixed 40pt: the slot grows
                    // 40pt WIDER, never taller, so the board is untouched.
                    // `kBoardSideAtSE` is the gate and it was re-measured at
                    // 320pt for this change.
                    Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: Icon(
                              _paused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded,
                            ),
                            color: cs.onSurfaceVariant,
                            iconSize: 24,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            tooltip: _paused ? 'Resume' : 'Pause',
                            // ⛔ NULL ON A FINISHED GAME, so the control is
                            // visibly dead rather than a no-op — the same
                            // "enabled is derived from the callback" rule
                            // `ControlButton` states. Both handlers re-check it
                            // anyway.
                            onPressed: (_completed || _failed)
                                ? null
                                : (_paused ? _onResume : _onPause),
                          ),
                          // ⛔ `settings_rounded` AT 24, MATCHING THE SELECTION
                          // SCREEN'S GEAR RATHER THAN SPLENDID'S GAME-SCREEN
                          // ONE (`settings_outlined` at 22). One app, one gear:
                          // the player reaches the same screen from both, and
                          // two glyph families for one destination is a
                          // difference that means nothing. It also matches this
                          // header's own pause button at 24.
                          IconButton(
                            icon: const Icon(Icons.settings_rounded),
                            color: cs.onSurfaceVariant,
                            iconSize: 24,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            tooltip: 'Settings',
                            // ⛔ DISABLED ON A FINISHED GAME, NOT REMOVED —
                            // Killer's idiom, and pause's, where Splendid
                            // swaps its whole right-hand group for a
                            // `SizedBox.shrink()`. A control that vanishes at
                            // the moment the player is reading the board is a
                            // layout shift; a greyed one is an answer.
                            onPressed:
                                (_completed || _failed) ? null : _openSettings,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: _StatusTable(
                      difficultyLabel: _difficultyLabel,
                      mistakeCount: _mistakeCount,
                      mistakeLimit: widget.mistakeLimit,
                      hintsRemaining: _hintsRemaining,
                      hintBudget: widget.hintBudget,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Flexible(
                    fit: FlexFit.loose,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                      // ⛔ `AspectRatio(1)` IS NON-NEGOTIABLE AND BELONGS TO THE
                      // CALLER. `SudokuGrid` fills whatever box it is given and
                      // has no AspectRatio of its own; its hit-test derives
                      // `cellSize` from maxWidth while the painter strokes the
                      // outer border across both dimensions, so in a non-square
                      // box the grid renders stretched with mis-aligned taps.
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          // ⏸ ONE CHILD TODAY, AND THE `Stack` IS THE POINT: it
                          // is the attach point a pause overlay needs, added
                          // ahead of the overlay so that landing it is a second
                          // child rather than a re-composition of the board's
                          // layout chain. ⛔ DO NOT "SIMPLIFY" IT AWAY as a
                          // one-child wrapper — that is exactly what it looks
                          // like until step 3.
                          //
                          // ⭐ STRUCTURALLY INERT, AND `kBoardSideAtSE` IS WHAT
                          // SAYS SO. `AspectRatio` hands down TIGHT square
                          // constraints, so the `Stack` is forced to that size
                          // whatever its fit; the default loose fit then leaves
                          // the grid's `maxWidth`/`maxHeight` untouched (loosening
                          // moves the MINIMUM, not the maximum), and `CustomPaint`
                          // sizes to those. The gate passing is the evidence, not
                          // this reasoning.
                          //
                          // ⚠️ THE CLIP STAYS OUTSIDE THE `Stack`, DELIBERATELY —
                          // Splendid's shape (its app/lib/main.dart:1682-1749),
                          // where the paused board and its overlay share one
                          // `ClipRRect`. Inside, the overlay would paint square
                          // corners over a rounded board.
                          child: Stack(
                            children: [
                              // ⭐ THE BOARD TINT — the second half of the 0.51
                              // stack `app_background.dart` documents. The scrim
                              // is a full-screen layer; this one is clipped to
                              // the board, so the photo reads at 0.60 elsewhere
                              // and 0.51 here. ⛔ NOT folded into
                              // `wallpaperScrimColor` — that would tint the
                              // whole screen twice.
                              //
                              // ⛔ FIRST CHILD, SO IT PAINTS UNDER THE GRID.
                              // `GridPainter` fills only the selection's cells
                              // (its phase 1 is entirely inside
                              // `if (selected != null)`), so the photo reads
                              // THROUGH the unselected board and this darkens
                              // it. Above the grid it would dim the cage ink
                              // instead, which is the opposite of the point.
                              //
                              // ⚠️ `Positioned.fill`, NOT a bare `ColoredBox`:
                              // the Stack passes LOOSE constraints, under which
                              // a childless box sizes to zero and the tint
                              // silently never paints.
                              if (wallpaperActive)
                                Positioned.fill(
                                  child: ColoredBox(color: wallpaperBoardTint),
                                ),
                              SudokuGrid(
                                puzzle: _puzzle,
                                board: _board,
                                cageRuns: _cageRuns,
                                isGiven: _isGiven,
                                notes: _notes,
                                selected: _selected,
                                highlightedDigit: highlightedDigit,
                                showErrors: _showErrors,
                                boardVersion: _boardVersion,
                                shakingCell: _shakingCell,
                                shakeAnimation: _shakeAnimation,
                                onCellTap: _onCellTap,
                                wallpaperActive: wallpaperActive,
                              ),
                              // ⛔ THE LATER CHILD, WHICH IS WHAT PUTS IT ON TOP
                              // AND IS THE WHOLE INPUT-BLOCK FOR THE BOARD.
                              // `Stack` paints and hit-tests children in order,
                              // so the overlay is above `SudokuGrid` and takes
                              // the tap its `GestureDetector` would otherwise
                              // get. Reordering these two would leave a hidden
                              // board that still accepts cell taps.
                              if (_paused) _pauseOverlay(cs),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // ⭐ LIVE NOW — and these are the SAME widgets G3b mounted
                  // hidden, with the `Visibility(maintainSize:)` wrapper removed
                  // and real callbacks threaded in. They were NOT re-composed:
                  // their height is what sets the board's side on a height-bound
                  // device, and `kBoardSideAtSE` in the suite is the gate on
                  // that. ⛔ If it goes red, find what changed the size.
                  _ControlRow(
                    // Null when the stack is empty — `ControlButton` derives
                    // enabled purely from `onTap != null`, so this greys the
                    // button and blocks the tap in one expression.
                    //
                    // ⚠️ `_paused` GATES ALL FOUR, AND IT HAS TO BE HERE: the
                    // control row sits BELOW the board, so the pause overlay
                    // does not cover it. Without these the buttons stay live and
                    // fully tappable over a hidden board.
                    onUndo: (_paused || _undoStack.isEmpty) ? null : _undo,
                    onRedo: (_paused || _redoStack.isEmpty) ? null : _redo,
                    onErase: (_completed || _failed || _paused)
                        ? null
                        : _onErase,
                    // ⚠️ THE BUTTON GATE IS NOT THE HANDLER GATE, and §2.2 wants
                    // both. `_onHint` re-checks all of these itself.
                    onHint:
                        (_completed ||
                            _failed ||
                            _paused ||
                            _hintsRemaining <= 0)
                        ? null
                        : _onHint,
                    // ⚠️ FOUR CONDITIONS, AND `ads.rewardedReady` IS THE ONE
                    // THE OTHER BUTTONS HAVE NO ANALOGUE FOR: it is read live
                    // off the service on every build, so the offer un-greys as
                    // soon as an ad lands. `_onWatchAdForHint` re-checks the
                    // rest itself — the button gate is not the handler gate.
                    onWatchAd:
                        (_completed ||
                            _failed ||
                            _paused ||
                            _hintsGranted >= _kMaxRewardedHintsPerGame ||
                            !ads.rewardedReady)
                        ? null
                        : _onWatchAdForHint,
                    notesMode: _notesMode,
                    onToggleNotes: () =>
                        setState(() => _notesMode = !_notesMode),
                  ),
                  _PadRow(
                    config: _config,
                    onDigit: _onDigit,
                    exhausted: _exhaustedDigits(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
          // ⭐ LAST CHILD, WHICH IS WHAT PUTS IT ABOVE THE PAGE — `Stack` paints
          // children in order. It is hit-test-transparent in practice (the
          // particles are painted, not interactive), so it does not steal taps
          // from the board the way the pause overlay deliberately does.
          //
          // ⛔ THE REDUCE-MOTION GATE IS THIS COLLECTION-`if`, AND ABSENCE IS
          // THE POINT: under `disableAnimations` the widget is not in the tree
          // at all, rather than mounted and inert. `disableAnimationsOf` rather
          // than `MediaQuery.of(context).disableAnimations` — same value, but it
          // depends on that one flag instead of on the whole `MediaQueryData`,
          // so a size or text-scale change cannot rebuild through it.
          //
          // ⚠️ IT REQUIRES A `MediaQuery` ANCESTOR. Every test host wraps in
          // `MaterialApp`, which supplies one; a future test that pumped
          // `GameScreen` bare would now throw here.
          if (!MediaQuery.disableAnimationsOf(context))
            WinConfetti(controller: _confettiController),
        ],
      ),
    );
  }
}

/// The control row — two rows of 40 plus a 6 gap and 10 of padding.
///
/// ⚠️ THE COMPOSITION IS THE SCREEN'S, NOT A G3a WIDGET'S. G3a shipped
/// [ControlButton] and [NotesToggle]; the rows, the gap and the padding that turn
/// them into 96 points of board-affecting height live here. ⛔ Changing that
/// composition changes the board's size on a height-bound device — see
/// `kBoardSideAtSE`.
class _ControlRow extends StatelessWidget {
  const _ControlRow({
    required this.onUndo,
    required this.onRedo,
    required this.onErase,
    required this.onHint,
    required this.onWatchAd,
    required this.notesMode,
    required this.onToggleNotes,
  });

  /// Null disables — [ControlButton] derives enabled purely from `onTap != null`
  /// and there is deliberately no `enabled` flag anywhere in that chain.
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onErase;
  final VoidCallback? onHint;

  /// Null disables the rewarded-hint offer, and there are FOUR ways to be null:
  /// no ad is banked, the per-game cap is spent, the game is over, or it is
  /// paused. ⚠️ The no-ad-banked case is why the offer greys rather than
  /// no-ops — a player who taps an opt-in offer and gets silence is worse off
  /// than one who never saw it, which is exactly why the ad service exposes
  /// `rewardedReady` at all.
  final VoidCallback? onWatchAd;

  final bool notesMode;
  final VoidCallback onToggleNotes;

  @override
  Widget build(BuildContext context) {
    final row1 = Row(
      children: [
        Expanded(
          child: Center(
            child: ControlButton(
              icon: Icons.undo,
              label: 'Undo',
              onTap: onUndo,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Center(
            child: ControlButton(
              icon: Icons.redo,
              label: 'Redo',
              onTap: onRedo,
            ),
          ),
        ),
        const SizedBox(width: 6),
        // ⭐ LIVE AS OF G4. It greys out when the budget is spent or the game is
        // over — [ControlButton] derives disabled from `onTap == null`, so the
        // caller's gate does both jobs in one expression.
        Expanded(
          child: Center(
            child: ControlButton(
              icon: Icons.lightbulb_outline,
              label: 'Hint',
              onTap: onHint,
            ),
          ),
        ),
      ],
    );
    final row2 = Row(
      children: [
        Expanded(
          child: Center(
            child: ControlButton(
              icon: Icons.backspace_outlined,
              label: 'Erase',
              onTap: onErase,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Center(
            child: NotesToggle(active: notesMode, onToggle: onToggleNotes),
          ),
        ),
        // ⭐ THE RESERVED SLOT, NOW FILLED. It read `const Expanded(child:
        // SizedBox.shrink())` and was kept empty precisely so this control could
        // land without moving anything: the row keeps its three-across geometry
        // and this block keeps the height the board is sized against, so
        // `kBoardSideAtSE` must not move. ⛔ If that gate goes red, the slot was
        // widened rather than filled.
        //
        // ⚠️ A `ControlButton` LIKE ITS NEIGHBOURS, so the pair reads as a pair:
        // enabled is derived purely from `onTap != null`, which is the same
        // mechanism greying `Hint` beside it.
        Expanded(
          child: Center(
            child: ControlButton(
              icon: Icons.ondemand_video_outlined,
              label: '+1 Hint',
              onTap: onWatchAd,
            ),
          ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Column(
        children: [row1, const SizedBox(height: 6), row2],
      ),
    );
  }
}

/// The number pad — 56 of pad plus 24 of padding.
///
/// ⚠️ [config] IS PASSED IN, NOT LOOKED UP. It is in scope at the one call site
/// (the screen's `build`), so threading it through the constructor keeps this a
/// plain widget — no ancestor lookup, no null assertion, no dependency on being
/// mounted under a particular State.
class _PadRow extends StatelessWidget {
  const _PadRow({
    required this.config,
    required this.onDigit,
    required this.exhausted,
  });

  final GridConfig config;
  final void Function(int digit) onDigit;

  /// ⛔ GREYED BUT STILL TAPPABLE — see [NumberPad.exhausted]. Grey means "you
  /// have placed all of these", not "you may not press this".
  final Set<int> exhausted;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
        child: NumberPad(
          config: config,
          onDigit: onDigit,
          exhausted: exhausted,
        ),
      );
}

/// The status header — Difficulty / Mistakes / Hints, all three live.
///
/// ⭐ THE HEIGHT IS STRUCTURAL, NOT MEASURED. This region has no explicit height:
/// it is `lineHeight(15) + 2 + lineHeight(22)`, produced by the two `Text`
/// widgets inside each `_StatusColumn` existing at those sizes. Nothing here is
/// pinned to a number, so nothing here can drift from one.
///
/// ⚠️ HEIGHT DEPENDS ON STRUCTURE, NOT ON VALUES — every column renders exactly
/// one label line and one value line whatever the strings say, so a counter
/// running from "0/3" to "10/99" cannot move the board. ⛔ That property is
/// enforced in `_StatusColumn` by `maxLines: 1`, and it is a LAYOUT constraint
/// rather than typography: the board's side is
/// `min(availableWidth, availableHeight)` with this region subtracted from the
/// height, so a wrapped line SHRINKS THE BOARD. `kBoardSideAtSE` in the suite is
/// the gate on it.
///
/// ⚠️ THE TWO COUNTERS RUN IN OPPOSITE DIRECTIONS and that is deliberate:
/// mistakes ACCUMULATE toward their limit ("0/3" at the start), hints are
/// SPENT from a budget ("3/3" at the start). Reading either as the other
/// inverts what the player is being told.
class _StatusTable extends StatelessWidget {
  const _StatusTable({
    required this.difficultyLabel,
    required this.mistakeCount,
    required this.mistakeLimit,
    required this.hintsRemaining,
    required this.hintBudget,
  });

  final String difficultyLabel;
  final int mistakeCount;
  final int mistakeLimit;
  final int hintsRemaining;
  final int hintBudget;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatusColumn(label: 'Difficulty', value: difficultyLabel),
        ),
        Expanded(
          child: _StatusColumn(
            label: 'Mistakes',
            value: '$mistakeCount/$mistakeLimit',
          ),
        ),
        Expanded(
          child: _StatusColumn(
            label: 'Hints',
            value: '$hintsRemaining/$hintBudget',
          ),
        ),
      ],
    );
  }
}

class _StatusColumn extends StatelessWidget {
  const _StatusColumn({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          // ⛔ ONE LINE, ALWAYS — THIS IS A LAYOUT CONSTRAINT, NOT TYPOGRAPHY.
          // The status region has no explicit height: it is
          // lineHeight(15) + 2 + lineHeight(22), and the board's side is
          // min(availableWidth, availableHeight) with this region subtracted
          // from the height. A wrapped label therefore SHRINKS THE BOARD.
          // Splendid constrains neither Text and inherits the same hazard.
          // ⛔ THE LIVE _StatusTable CARRIES THIS, AND MUST KEEP IT — one line
          // per Text is what makes the region's height structural, so a counter
          // running from "0/3" to "10/99" cannot move the board.
          // `kBoardSideAtSE` is the gate on it.
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textAlign: TextAlign.center,
          // Same constraint, same reason — "Beginner" at 22pt is the widest
          // tier label and the first that would wrap.
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
      ],
    );
  }
}
