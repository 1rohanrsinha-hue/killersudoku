// The game screen — G3b: it renders a served puzzle and selects cells.
//
// ⛔ IT TAKES NO INPUT, AND THAT IS THE WHOLE SCOPE LINE. No digit entry, no
// erase, no undo/redo, no notes mode, no hint, no win or loss. The mutation path
// is G3d and the terminal states are G4. A screen that renders a real board and
// responds to taps looks finished in a simulator; it is not.
//
// COPY-ADAPTED from Splendid's `GameScreen` / `_GameScreenState` (its
// app/lib/main.dart), per docs/TRANSFER_MANIFEST.md — but under the
// copy-as-scaffold discipline rather than copy-clean, because Splendid
// interleaves ads, analytics, stats, settings, the timer and confetti INTO its
// input path. The structure transfers; those do not. See GAME_SCREEN_DESIGN.md
// §8.1 for the exclusion set.
//
// ⛔ THE INPUT SURFACE IS PRESENT BUT HIDDEN, WHICH IS A LAYOUT DECISION AND NOT
// A PLACEHOLDER FOR ITS OWN SAKE. The board is sized by `AspectRatio(1)` inside
// a `Flexible`, so its side is min(availableWidth, availableHeight) — and on a
// height-bound device (the 375x667 SE) the number pad's and control row's height
// is part of what sets it. Dropping them until G3d would render a LARGER board
// here that shrinks when they land, which reads as a layout bug. They are
// therefore mounted for real and made invisible.

import 'package:flutter/material.dart';
import 'package:killer_engine/engine.dart';

import '../board/cage_perimeter.dart';
import '../board/sudoku_grid.dart';
import 'game_controls.dart';
import 'number_pad.dart';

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
    this.mistakeLimit = 3,
    this.hintBudget = 3,
  });

  /// The served puzzle: geometry, cages, and the pristine givens board.
  final KillerPuzzle puzzle;

  /// ⚠️ NON-NULL BY CONSTRUCTION, WHICH IS THE POINT (§4.1(iii)).
  /// `KillerPuzzle.solution` is nullable on the type — the generator legitimately
  /// produces puzzles without one — but `PoolLoader._decode` requires the
  /// record's `s` and throws rather than serving a solution-less puzzle. The
  /// guarantee is enforced ONCE, at that seam, so this screen carries no
  /// nullable-solution path anywhere.
  ///
  /// ⏸ NOT READ IN G3b. It is the mistake channel's input and arrives with G4.
  final Board solution;

  /// The tier, for the status header's label and (later) the stats key.
  final Difficulty difficulty;

  /// ⏸ Constructor parameters with defaults UNTIL THE SETTINGS PORT, per §10
  /// items 3 and 4. Killer has no settings repository, and Splendid resolves
  /// these in its selection screen specifically to avoid racing an async load
  /// against `initState`. [showErrors] is read here; the other two are declared
  /// for G3d/G4 and are not consumed yet.
  final bool showErrors;
  final int mistakeLimit;
  final int hintBudget;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

/// ⚠️ `SingleTickerProviderStateMixin` ONLY.
///
/// It is here for [_shakeController], whose animation nothing fires until G3d
/// wires the conflict shake — the painter requires an `Animation<double>`, so
/// the controller must exist even while it is inert.
///
/// ⛔ `WidgetsBindingObserver` IS DELIBERATELY NOT MIXED IN. Splendid uses it for
/// `didChangeAppLifecycleState`, which drives the anti-cheat pause and the
/// autosave-on-background — both excluded from this chunk (§8.1). Mixing it in
/// "for later" would mean an observer registered against no handler.
class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  // ── Immutable inputs: GETTERS, never copied fields ────────────────────────
  //
  // ⭐ ONE SOURCE FOR EACH, WHICH IS ALSO WHAT KEEPS THE PORT CHEAP. Splendid
  // copies `_config = widget.config` in `initState` because its geometry arrives
  // as its own parameter; Killer's arrives inside the puzzle, so a stored copy
  // would be a second source that could disagree. `GridPainter` already derives
  // its `config` from `puzzle.config` for exactly this reason.
  //
  // The getter form is deliberate: the ported body reads `_puzzle` and `_config`
  // in many places and every one of those lines transfers unchanged.
  KillerPuzzle get _puzzle => widget.puzzle;
  GridConfig get _config => _puzzle.config;
  bool get _showErrors => widget.showErrors;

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
  /// rationale false. Two things fall out: `_puzzle.board` stays the pristine
  /// givens grid, so a reset is a re-copy rather than a re-serve.
  late final Board _board;

  /// Which cells came with the puzzle, captured at serve.
  ///
  /// ⚠️ NOT DERIVABLE LATER even though [_board] is a copy — the widget's own
  /// contract says so, and depending on this screen's copy discipline to make it
  /// derivable would couple that contract to a caller's implementation detail.
  late final List<List<bool>> _isGiven;

  late final List<List<Set<int>>> _notes;

  /// The base cage outline, derived ONCE from immutable data (§6).
  late final List<PerimeterEdge> _cageRuns;

  late final AnimationController _shakeController;
  late final Animation<double> _shakeAnimation;

  /// The only mutable field on this screen — [_onCellTap] reassigns it.
  (int, int)? _selected;

  @override
  void initState() {
    super.initState();
    _board = _puzzle.board.copy();
    _isGiven = List.generate(
      _config.size,
      (r) => List.generate(_config.size, (c) => !_puzzle.board.isEmpty(r, c)),
    );
    // ⛔ `List.generate` PER CELL, NEVER `List.filled`. A filled list stores ONE
    // Set reference in every slot, so the first note written in G3d would appear
    // in all 81 cells at once. Nothing in G3b writes a note, which is exactly
    // why this is worth stating: the bug would be invisible here and total
    // there. Do not "simplify" this.
    _notes = List.generate(
      _config.size,
      (_) => List.generate(_config.size, (_) => <int>{}),
    );
    // ⛔ ONCE, HERE — NEVER IN `build` (§6). `SudokuGrid` is a StatelessWidget
    // rebuilt on every selection change, and `cageOutlineRuns` runs
    // `validatePerimeter` (which asserts) plus real per-cage emission, dedupe
    // and merge work. Computing it per build would fake per-build as per-puzzle.
    _cageRuns = cageOutlineRuns(_config, _puzzle.cages);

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
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  /// Selection. Tapping the selected cell deselects it.
  ///
  /// ⛔ NOT A MUTATION (§2.2): no undo push and no `boardVersion` bump —
  /// `shouldRepaint` already watches `selected`. The record comparison is what
  /// makes the toggle work; Dart records compare structurally.
  ///
  /// ⚠️ SELECTION IS NOT GATED ON `_isGiven`. A player may select a given to see
  /// its highlights; what a given refuses is INPUT, and that guard lives in
  /// `_onDigit` (G3d).
  void _onCellTap(int row, int col) {
    setState(() {
      _selected = (_selected == (row, col)) ? null : (row, col);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Derived here, never stored (§1.3) — a parameter of the widget, not state
    // of the screen. It reads `_board`, the in-progress grid, not `_puzzle`.
    //
    // ⚠️ Splendid gates this on `_sameNumberHighlight`, a settings-fed flag with
    // no producer in Killer. The gate is dropped rather than defaulted, so the
    // settings port adds it back deliberately instead of finding it stubbed.
    final highlightedDigit = _selected == null
        ? 0
        : _board.valueAt(_selected!.$1, _selected!.$2);

    // ⛔ PLAIN `Scaffold`, DELIBERATELY NOT WRAPPED IN `AppBackground`. No
    // wallpaper JPG ships in this repo and `pubspec.yaml` declares no
    // `assets/wallpapers/`, so a non-`none` `appWallpaperNotifier` would call
    // `Image.asset` on a missing file. The crash is gated only by the notifier's
    // default. ⚠️ The cost, recorded so it is not a surprise: `AppBackground`
    // also supplies the system-bar overlay style for an AppBar-less screen, so
    // this screen has none. Both close together, with the wallpaper assets.
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Header — 56 high and CONTENT-INDEPENDENT: the Padding and the
            // SizedBox fix it, and the Stack inside cannot move the board no
            // matter what it holds. G3b fills only the slot it can serve.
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
                        // ⚠️ `maybePop`, NOT `pop`. In G3b this screen is pumped
                        // directly with nothing beneath it, where `maybePop` is
                        // a no-op; once G3c pushes it, it pops correctly. The
                        // abandon-confirm dialog and its `_gameStarted` gate are
                        // G4 — this button is a plain back.
                        onPressed: () => Navigator.maybePop(context),
                      ),
                    ),
                    // ⏸ The timer (centre) and the pause / settings buttons
                    // (right) are deliberately absent: the stopwatch, the pause
                    // overlay and the settings screen are all excluded (§8.1),
                    // and the header's height does not depend on them.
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
                    child: _StatusTable(difficultyLabel: _difficultyLabel),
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
                      // Its own doc comment records that the two derivations
                      // "agree only because the caller keeps the box square".
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SudokuGrid(
                            puzzle: _puzzle,
                            board: _board,
                            cageRuns: _cageRuns,
                            isGiven: _isGiven,
                            notes: _notes,
                            selected: _selected,
                            highlightedDigit: highlightedDigit,
                            showErrors: _showErrors,
                            // ⏸ LITERALS, NOT FIELDS, IN G3b. Nothing here
                            // mutates the board, so a `_boardVersion` field
                            // would never be reassigned and a `_shakingCell`
                            // field would never be non-null — both would trip
                            // `prefer_final_fields`, and a `final` version of
                            // either would be a lie about intent. G3d promotes
                            // them to fields when it has writers: the version
                            // bumps inside every mutating setState (§2.5), and
                            // the cell is set when the conflict shake fires.
                            boardVersion: 0,
                            shakingCell: null,
                            shakeAnimation: _shakeAnimation,
                            onCellTap: _onCellTap,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const _HiddenReserve(child: _ControlRow()),
                  _HiddenReserve(child: _PadRow(config: _config)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Holds a subtree's LAYOUT while removing its ink and its touches.
///
/// ⛔ `Visibility` WITH ALL THREE `maintain*` FLAGS, NOT `Opacity(0)`. Opacity
/// lays the child out and paints it transparent, but leaves it HIT-TESTABLE — an
/// invisible number pad would swallow every tap in the region below the board.
/// `Visibility` leaves `maintainInteractivity` at its `false` default, so its
/// build wraps the subtree in an `IgnorePointer`: laid out at full size, painted
/// invisible, and inert.
///
/// ⚠️ THE THREE FLAGS ARE REQUIRED TOGETHER, NOT BELT-AND-BRACES. The constructor
/// asserts a chain — `maintainSize` needs `maintainAnimation`, which needs
/// `maintainState` — so passing `maintainSize` alone throws at construction.
class _HiddenReserve extends StatelessWidget {
  const _HiddenReserve({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
        visible: false,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: child,
      );
}

/// The control row's LAYOUT — two rows of 40 plus a 6 gap and 10 of padding.
///
/// ⚠️ THE COMPOSITION IS THE SCREEN'S, NOT A G3a WIDGET'S. G3a shipped
/// [ControlButton] and [NotesToggle]; the rows, the gap and the padding that
/// turn them into 96 points of board-affecting height live here. That is why
/// reserving this space means mounting the real arrangement rather than pinning
/// a number — a hard-coded 96 could drift from what G3d actually builds.
///
/// ⏸ EVERY CALLBACK IS A STUB. `ControlButton.onTap: null` renders the disabled
/// palette, which is invisible under [_HiddenReserve] and correct in substance:
/// there is nothing to undo. G3d supplies the real handlers.
///
/// ⚠️ DATA-FREE ON PURPOSE, UNLIKE [_PadRow] — nothing here depends on the
/// geometry, so it stays `const`. The two deliberately differ.
class _ControlRow extends StatelessWidget {
  const _ControlRow();

  @override
  Widget build(BuildContext context) {
    const row1 = Row(
      children: [
        Expanded(
          child: Center(child: ControlButton(icon: Icons.undo, label: 'Undo')),
        ),
        SizedBox(width: 6),
        Expanded(
          child: Center(child: ControlButton(icon: Icons.redo, label: 'Redo')),
        ),
        SizedBox(width: 6),
        Expanded(
          child: Center(
            child: ControlButton(icon: Icons.lightbulb_outline, label: 'Hint'),
          ),
        ),
      ],
    );
    final row2 = Row(
      children: [
        const Expanded(
          child: Center(
            child: ControlButton(
              icon: Icons.backspace_outlined,
              label: 'Erase',
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Center(child: NotesToggle(active: false, onToggle: () {})),
        ),
        // ⏸ Splendid's third slot on this row is its rewarded-ad "+1 Hint"
        // control, which §8.1 excludes from the whole G3 chunk. The slot is kept
        // EMPTY rather than removed so the row keeps its three-across geometry;
        // what fills it, if anything, is G3d's call.
        const Expanded(child: SizedBox.shrink()),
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

/// The number pad's LAYOUT — 56 of pad plus 24 of padding.
///
/// ⚠️ [config] IS PASSED IN, NOT LOOKED UP. It is in scope at the one call site
/// (the screen's `build`), so threading it through the constructor keeps this a
/// plain widget — no ancestor lookup, no null assertion, no dependency on being
/// mounted under a particular State.
///
/// ⏸ `onDigit` IS A NO-OP AND `exhausted` IS EMPTY. Neither changes a dimension:
/// the pad's height is fixed by its own `SizedBox(56)` and `exhausted` only
/// selects a colour. G3d wires `_onDigit` and the real `_exhaustedDigits()`.
class _PadRow extends StatelessWidget {
  const _PadRow({required this.config});

  final GridConfig config;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
        child: NumberPad(
          config: config,
          onDigit: (_) {},
          exhausted: const <int>{},
        ),
      );
}

/// The status header — Difficulty / Mistakes / Hints.
///
/// ⭐ THE STRUCTURE IS PORTED SO ITS HEIGHT IS CORRECT BY CONSTRUCTION, not
/// pinned to a measured number. This region has no explicit height: it is
/// `lineHeight(15) + 2 + lineHeight(22)`, produced by the two `Text` widgets
/// existing at those sizes. A `SizedBox` guess would move the board the moment
/// G4 replaced it with the real table; the real skeleton cannot.
///
/// ⚠️ HEIGHT DEPENDS ON STRUCTURE, NOT ON VALUES — any non-empty string at those
/// font sizes yields the same height, which is what makes the placeholder safe.
///
/// ⏸ Difficulty is LIVE. Mistakes and Hints carry a neutral em dash until G4
/// wires `_mistakeCount` / `_mistakeLimit` and `_hintsRemaining` / `_hintBudget`.
/// ⛔ Deliberately NOT "0/3": a counter-shaped placeholder implies a live counter
/// sitting at zero, which is a claim this screen cannot make — it has no mistake
/// channel at all.
class _StatusTable extends StatelessWidget {
  const _StatusTable({required this.difficultyLabel});

  final String difficultyLabel;

  /// The value shown for a column whose counter does not exist yet.
  static const String placeholder = '—';

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatusColumn(label: 'Difficulty', value: difficultyLabel),
        ),
        const Expanded(
          child: _StatusColumn(label: 'Mistakes', value: placeholder),
        ),
        const Expanded(
          child: _StatusColumn(label: 'Hints', value: placeholder),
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
          // ⛔ G4's REAL _StatusTable MUST CARRY THIS SAME CONSTRAINT — without
          // it the board moves at G4 while every G3d assertion still passes.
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
