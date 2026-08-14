# G4_DESIGN.md — the game ends

Paper design for G4, written against `app/lib/screens/game_screen.dart` at HEAD `f0a5ea8`
(787 lines, `dc1f2f6c…`). Every claim below about existing code was checked against the file;
where the brief asserted something the code contradicts, it is **not** transcribed here — it is
raised in **Pushback / open questions** at the end.

✅ **G4 HAS SHIPPED.** Built in two reviewed `feat(app):` commits — `fcef2bc` (stage 2: the win
check, the completion dialog, the mistake counter, the loss condition, the game-over dialog, the
hint button) and `00e9411` (stage 3: the live status table) — with `0f27c4a` as the paired
`docs(claude):` reconcile. The screen renders, plays and ends.

⏸ **WHAT G4 DID NOT BUY WAS OWED, AND R6 IS THE ONE THIS DOC HANDED ON:** the dialogs shipped
**dismiss-only**, so terminal navigation — new game, restart — landed with the **selection screen**
as its own chunk. See R6. ⛔ Read a dialog whose only action closes it as scope, not omission.

✅ **SUPERSEDED — R6 IS DISCHARGED FOR THE COMPLETION DIALOG (`c850ae5`).** It now carries a
"New Game" action that calls `popUntil(isFirst)` and lands on `SelectionScreen`, plus the final
elapsed time. ⛔ **The game-over dialog is UNCHANGED** — replay and dismiss only — so "the
dialogs ship dismiss-only" is false of one and never was true of the other. **This paragraph and
R6 are kept as the record of a decision that was correct when made**, not as current state.

**Scope.** G4 makes the game *end*: win detection, the mistake channel and loss, the hint
button, the two dialogs, the real `_StatusTable`. G3d left the screen playable but unendable
and named every seam G4 fills.

---

## 1 — Terminal state fields, declared WITH writers

```
bool _completed = false;   // written by _checkWin
bool _failed    = false;   // written by _checkLoss
int  _mistakeCount = 0;    // written by _onDigit's value branch
late int _hintsRemaining;  // seeded in initState; decremented by _onHint
```

⛔ **NEVER WRITERLESS.** G3b dropped `_completed`/`_failed` precisely because a field with no
writer reads as a working guard while guarding nothing — the same trap a silent `_persist()`
would be — and `prefer_final_fields` would have forced the absurd `final bool _completed =
false`. G4 declares them in the same commit that gives them writers, which is what makes the
declaration honest.

⚠️ **`_hintsRemaining` CANNOT be `int _hintsRemaining = widget.hintBudget;`.** A field
initializer cannot reference `widget` — that is an instance member and initializers have no
`this`. It is `late int _hintsRemaining;` assigned in `initState`, or `late final`-style
lazy init. See Pushback #3.

## 2 — The two seam short-circuits

Both seam comments (`game_screen.dart:272` in `_onDigit`, `:327` in `_onErase`) are replaced by
a real guard plus a real comment:

```
if (_completed || _failed) return;
```

placed **above** `if (_selected == null) return;`, where the ⏸ comment currently sits.

⚠️ **The handler-side guard is not the button-side guard, and §2.2 wants both.** Splendid's
erase had it only on the button, which §2.2 records as a latent gap — *"a ceiling is enforced
where state is mutated and not only where it is offered."* G4 also gates the control row's
`onErase`/`onUndo`/`onRedo`/`onHint` callbacks so the buttons grey out, and `ControlButton`
derives disabled purely from `onTap == null`, so passing `null` does both jobs in one
expression.

## 3 — Win

`_checkWin()` calls `_puzzle.isSolvedBy(_board)`. On true: `setState(() => _completed = true)`
then the completion dialog.

⛔ **`isSolvedBy` ASSERTS `coversAllCells`** (`engine/lib/src/killer_puzzle.dart`) — *"True when
every cell belongs to some cage."* On a served pool puzzle that holds by construction; **in a
widget test it does not**, which is the whole of the fixture problem below. Its clause 3 also
checks **each cage's sum individually** — the doc comment is explicit that an aggregate
comparison *"is not a weaker check, it is no check at all."*

⛔ **CALL ORDER: `_checkLoss()` and `_checkWin()` run BEFORE `_persist()`, not after.** The
brief said "after the shake/`_persist`"; that is wrong and the reason is forward-looking.
Splendid's tail is `shake → _checkLoss() → _checkWin() → _saveGame()`, with a comment stating
that `_checkWin`'s synchronous prefix sets `_completed` before yielding **so the following
save's completed-guard suppresses the terminal-move save.** `_persist()` is empty today, so
the order is unobservable now and load-bearing the moment it gains a body. Getting it right
while the neighbourhood is open costs nothing.

**Resulting `_onDigit` tail:**
```
setState { place; clear notes; mistake++ if wrong; bump }
shake if _puzzle.digitRepeatsAt(...)
_checkLoss()
_checkWin()
_persist()
```

## 4 — Loss, and the two signals that must not be conflated

**`_mistakeCount` increments inside `_onDigit`'s value-branch `setState`**, alongside the
placement — Splendid's shape (`main.dart:952`): `if (_solution.valueAt(r, c) != digit)
_mistakeCount++;`. Reading `widget.solution`, the `Board` whose doc comment already says it is
*"the mistake channel's input and arrives with G4."*

`_checkLoss()` fires when `_mistakeCount >= widget.mistakeLimit`: `setState(() => _failed =
true)` then the game-over dialog.

⛔ **MISTAKE AND CONFLICT ARE DIFFERENT SIGNALS AND DRIVE DIFFERENT THINGS.**

| signal | test | drives |
|---|---|---|
| **MISTAKE** | `widget.solution.valueAt(r,c) != digit` | `_mistakeCount`, and the loss condition |
| **CONFLICT (channel A)** | `_puzzle.digitRepeatsAt(_board, r, c)` | the red digit and **the shake** |

They diverge in both directions: a digit can be **wrong without conflicting** (it repeats
nothing on the current board), and a **correct digit can conflict** with a wrong one placed
earlier. `GAME_SCREEN_DESIGN.md` §4.3 records this and warns that a conflict-only design gives
the player nothing back until a cage completes.

⛔ **A CAGE-LEVEL CONFLICT (channel B — a cage total provably wrong) MOVES NEITHER.** It
reddens the cage border, fires no shake, and must never touch the mistake counter
(`CAGE_BOARD_DESIGN.md` §5.3).

**`showErrors` gates neither.** §4.4 is explicit: *"`showErrors` GATES THE INK, NOT THE
COUNTER"* — the loss condition is a game rule, not a display preference, and silencing the ink
must not make the game unlosable. ⚠️ **The shake's relationship to `showErrors` is genuinely
unspecified** — see Pushback #4.

## 5 — Hint

`_onHint()`, ported from Splendid: prefer the selected cell if non-given and empty, else the
first empty non-given cell in row-major order; fill from `widget.solution`; clear that cell's
notes; decrement `_hintsRemaining`; select the filled cell; bump `_boardVersion` inside the
`setState`; then `_checkWin()` and `_persist()`.

**Wiring:** `_ControlRow` gains an `onHint` parameter; row 1's Hint button (currently
`ControlButton(icon: Icons.lightbulb_outline, label: 'Hint')` with **no** `onTap`) receives it,
gated to `null` when `_hintsRemaining <= 0`, `_completed`, or `_failed`.

⛔ **DO NOT FILL OR REMOVE ROW 2's EMPTY THIRD `Expanded`.** Its comment states why it exists:
*"the slot is kept EMPTY rather than removed so the row keeps its three-across geometry — and
so this block keeps the height the board is sized against."* It held Splendid's rewarded-ad
"+1 Hint", which §8.1 excludes from this whole chunk.

⚠️ **`_onHint` does NOT arm `_gameStarted`.** §2.4 says a game starts on the first *digit*
entered by the player. Splendid's `_onHint` does not touch it either. Recorded so it is not
"fixed" later.

## 6 — The real `_StatusTable`

`_StatusTable` gains `mistakeCount`, `mistakeLimit`, `hintsRemaining`, `hintBudget` and renders
live values (`"0/3"`), replacing the two `placeholder = '—'` columns. Difficulty is already
live.

⛔ **`_StatusColumn` IS UNCHANGED — `maxLines: 1` + `overflow: TextOverflow.ellipsis` STAY ON
BOTH `Text`s.** This is §10 item 6's binding requirement: *"G4's REAL `_StatusTable` MUST CARRY
THE SAME CONSTRAINT. Without it the board moves at G4 while every G3d assertion still passes."*

⚠️ **The brief's stated reason for the constraint is not the operative one.** It asked to
verify that `"3/3"`-style values are *narrower* than the labels "so the label still governs
height". **With `maxLines: 1` nothing governs height by width** — the `Text` renders exactly
one line whatever the string, so the region is `lineHeight(15) + 2 + lineHeight(22)`
regardless. See Pushback #5 for the measured widths, several of which already ellipsize today.

⭐ **THE GATE STAYS A GATE, NOT A RECORD.** `kBoardSideAtSE == 319.0` at 375×667 must still
pass after this change. ⛔ **If it goes red, find what changed the board size — never re-pin
the number.** Three reasoned values (359, 327, 267) were wrong before 319.0 was measured.

## 7 — Dialogs

**Completion dialog** — tier and geometry, a "solved" headline, one action. **Game-over
dialog** — the mistake limit reached, one action.

⚠️ **Both `barrierDismissible: false`**, matching Splendid: a terminal state the player can
dismiss into a dead board is worse than a modal.

⛔ **THE ACTION HAS NOWHERE TO GO, AND THAT IS A REAL GAP.** Splendid's "New Game" does
`Navigator.popUntil((route) => route.isFirst)` back to its selection screen. **Killer has no
selection screen**, and `GameScreen` is the first route in both the widget tests and
`main_g3_debug.dart` — so `popUntil(isFirst)` is a no-op and the dialog's only action does
nothing visible. See Pushback #6.

✅ **SUPERSEDED — THE GAP IS CLOSED (`c850ae5`), AND BOTH OF ITS PREMISES ARE NOW FALSE.**
`SelectionScreen` exists and is pushed beneath `GameScreen` on the product path, so
`popUntil(isFirst)` reaches it; and `main_g3_debug.dart` has since been DELETED, so the second
half of the no-op condition names a file that is gone. ⚠️ **The widget-test half REMAINS TRUE** —
`game_screen_test.dart` still mounts the screen as `home:`, which is exactly why the navigation
test lives beside T9 in `selection_screen_test.dart` instead.

**Test binding:** `showDialog` needs a `Navigator` ancestor, which `MaterialApp` supplies;
`host()` already wraps in one. No extra binding is required beyond `pumpAndSettle` after the
triggering tap.

## 8 — `_persist()` gains `_onHint`

Body stays the loud empty no-op — no `GameStateRepository` analogue exists anywhere in Killer,
and `SeenStateStore` is the LRS seen-map, which knows nothing about a board. **Its doc comment
already names hint as an owed caller**; G4 discharges that and updates the comment's caller
list from four to five.

---

## The fixture — and the subtle-wrong-fixture trap

**The current helper is unusable for a win test.** `puzzleFor` in
`app/test/screens/game_screen_test.dart:50` covers **4 cells of 81** — `(0,0)`, `(0,1)`,
`(1,0)`, `(1,1)`. `coversAllCells` is false, so `isSolvedBy` **trips its assert in debug**
before it can return anything.

**DECISION: author `solvedPuzzleFor(config)` inline in the win test's file.** It must:

1. **Build a known valid solved grid** — a Latin square that also satisfies boxes.
2. **Partition ALL cells into cages**, mirroring `engine/test/killer_puzzle_test.dart`'s
   `_rowChunkCages` row-chunk approach. ⛔ **MIRROR, DO NOT IMPORT** — it is library-private
   (`_`-prefixed) and in a different package; `app/test` cannot reach it.
3. ⭐ **COMPUTE EACH CAGE'S SUM FROM THE SOLVED GRID, NEVER HAND-AUTHOR IT.** This is the
   whole defence against the trap: a derived sum cannot be silently wrong, so the fixture
   cannot pass `isSolvedBy` for the wrong reason. A hand-typed sum that happens to be wrong
   makes the win test fail confusingly, and one that is wrong *in a compensating way* makes it
   pass while proving nothing.
4. **Return a puzzle whose board can be filled to that solution** for the win assertion.

⚠️ **Row-chunks are cage-repeat-free by construction** — cells in a horizontal chunk share a
row, so their digits are distinct, which is what makes the partition legal without a search.

⛔ **NOT a fourth `puzzleFor`.** That name is already defined independently in **three** test
files — `screens/game_screen_test.dart`, `board/cage_paint_test.dart`,
`board/sudoku_grid_test.dart`. Adding a fourth same-named helper with different coverage is
how a reader ends up assuming the wrong one. `solvedPuzzleFor` is distinct on sight.

⚠️ **The repo's one shared fixture file is `engine/test/pack_fixture.dart`, and `CLAUDE.md`
records it as the cautionary case** — *"a duplicated fixture drifted once."* That is the
argument against promoting a shared `app/test/fixtures.dart` here.

---

## Stale docs G4 must fix — byte-audited in the same commit

Same defect class caught three times in this run. All are false the moment G4 lands:

1. **`game_screen.dart` header, lines 1–6** — `"The game screen — G3d:"` and `"⛔ IT STILL
   CANNOT END. No mistake channel, no win check, no loss condition, no hint, no dialogs — all
   G4."`
2. **`_StatusTable`'s doc comment** — *"A `SizedBox` guess would move the board the moment G4
   replaced it with the real table; the real skeleton cannot."* Describes a step G4 completes.
3. **`_ControlRow`'s Hint comment** — *"there is no hint budget and no `_solution` read on this
   screen yet."* G4 supplies both.
4. **`_persist()`'s doc comment** — its caller list says four and names hint as still-to-come.
5. **`GAME_SCREEN_DESIGN.md` tense** — §3, §4.3, §4.4 and §10 items 3/5 describe win, the
   mistake channel and the dialogs in the future tense. ⚠️ **Check §10 item 1's precedent**:
   it was corrected once already when G2a closed a seam earlier than predicted.
6. ⏸ **§2.2's `"fires haptics"` (line 173)** — still owed, still false. **G4 rewrites this
   exact `_onDigit` neighbourhood**, which makes it the natural place. See Pushback #7.

---

## Test plan

| # | test | guards |
|---|---|---|
| 1 | **Win detection** — fill the full-cover fixture to its solution; dialog appears, `_completed` set | `isSolvedBy` wired, full-cover fixture correct |
| 2 | **Win is once-only** — no second dialog on a rebuild | the guard prefix |
| 3 | **A cage-violating filled grid does NOT win** | clause 3; the trap `Board.isSolved` would fall into |
| 4 | **Mistake increments on a solution-disagreeing digit** | mistake channel |
| 5 | **Mistake does NOT increment on a conflicting-but-correct digit** | ⭐ the two signals stay separate |
| 6 | **Loss at `mistakeLimit`** — game-over dialog, `_failed` set | `_checkLoss` |
| 7 | **`showErrors: false` silences ink but the counter still counts** | §4.4's rule |
| 8 | **Seam short-circuits** — after `_completed`, a digit/erase is refused | item 2 |
| 9 | **Hint fills, decrements, selects** | `_onHint` |
| 10 | **A hint can complete the puzzle** → win fires | `_checkWin` at hint's tail |
| 11 | **Hint disabled at 0 remaining / after terminal** | button gating |
| 12 | **`_StatusTable` shows live values** | item 6 |
| 13 | ⭐ **The board-size gate still passes — `kBoardSideAtSE` unchanged at 319.0** | **the regression guard for item 6** |

⚠️ **Test 13 is the one that catches a `_StatusTable` mistake**, and it already exists — G4
must not weaken or move it. It lives at `game_screen_test.dart:42` (the constant) and `:545`
(the assertion), **inside the file G4 edits most heavily**, with no independent harness.

---

## Pushback / open questions

**1. `_checkWin`/`_checkLoss` must run BEFORE `_persist()`, not after.** The brief said
"after the shake/`_persist`". Splendid orders them `shake → _checkLoss → _checkWin →
_saveGame` and comments that this is so the save's completed-guard suppresses the terminal-move
save. Unobservable while `_persist()` is empty; wrong the moment it isn't. **Corrected in §3
above — flagging because it contradicts the brief.**

**2. The mistake increment belongs INSIDE the existing `setState`, not in a separate one.**
Splendid does it alongside the placement (`main.dart:952`). A second `setState` would schedule
a redundant frame and split one logical mutation across two.

**3. `late int _hintsRemaining;` — the brief's `int _hintsRemaining = widget.hintBudget;` does
not compile.** A field initializer cannot access `widget`. Assign in `initState`, which is also
where Splendid seeds it (`_hintsRemaining = _hintBudget;` in `_initFresh`).

**4. Does `showErrors` gate the SHAKE? Genuinely unspecified, and I will not decide it.**
§4.4 settles the ink and the counter but not the animation. Today the shake fires ungated on
`digitRepeatsAt`. So with `showErrors: false` the player gets a *shake* but no *red* — haptic-
adjacent feedback for a conflict the display is meant to be hiding. **Either answer is
defensible; the current behaviour is an accident of G3d, not a decision.**

**5. Item 6's stated rationale is wrong, though its requirement is right.** With `maxLines: 1`,
width cannot affect height. And the labels are *already* ellipsized at 375 in the test font —
measured: `"Difficulty"` 150pt, `"Mistakes"` 120pt, `"Medium"` 132pt against a ~115.7pt column;
`"0/3"` is 66pt and fits. **So `"values narrower than labels"` is neither true nor load-bearing.
Keep the constraint, drop the reason.**

**6. The dialogs' action has no destination.** No selection screen exists; `GameScreen` is the
first route everywhere it is currently mounted, so Splendid's `popUntil(isFirst)` is a no-op.
**Options:** (a) ship the dialog with a dismiss-only action and note the gap; (b) have "New
Game" pop and let the harness/caller decide; (c) defer the dialogs' actions to the selection
screen and ship only their content. **This is a product call, not an engineering one.**

**7. `"fires haptics"` — G4 is the natural fix site but it is a scope decision.** G4 rewrites
that `_onDigit` paragraph in §2.2 anyway, so correcting one more clause is nearly free; against
that, it is unrelated to ending the game and every other stale-doc item in this commit is one
G4 itself falsifies. **This one G4 merely happens to be standing next to.**

**8. `_gameStarted` still has no consumer after G4 unless the abandon dialog lands.** G4 gives
it a reader only if the close button gains Splendid's confirm-on-abandon flow. If that is out
of scope, `_gameStarted` stays self-referential for another chunk — worth stating rather than
discovering.

**9. The board-size gate has no independent home.** It is one test inside the file G4 rewrites
most. **Consider whether G4 should move it to its own file** so a careless edit cannot disable
the check that catches item 6's regression.

---

## Resolutions (locked before build)

⭐ **THIS SECTION SUPERSEDES THE BODY AND THE PUSHBACK SECTION WHEREVER THEY CONFLICT.** Stated
once, here, rather than by editing the text above: the body records what the design was when it
was drafted and the pushback records what was open, and both are worth keeping as the record of
how these nine were reached. **Where a resolution below contradicts something earlier in this
file, the resolution wins.**

**R1 — Call order. ACCEPTED.** `_checkLoss()`/`_checkWin()` run BEFORE `_persist()`. The
`_onDigit` value-branch tail is:

```
setState { place; clear notes; mistake++ if wrong; bump }
shake if _puzzle.digitRepeatsAt(...)
_checkLoss()
_checkWin()
_persist()
```

**R2 — Mistake increment INSIDE the existing value-branch `setState`. ACCEPTED.** Not a second
`setState`: that would schedule a redundant frame and split one logical mutation in two.
Verified against Splendid, which increments alongside the placement (`main.dart:952`).

**R3 — `late int _hintsRemaining;`, seeded in `initState` as `widget.hintBudget`. ACCEPTED**,
and the rule generalises: ⛔ **any field whose initial value needs `widget` is `late` and
assigned in `initState`** — a field initializer has no `this` and cannot reach `widget`.

**R4 — `showErrors` does NOT gate the shake. DECIDED, and recorded as a DECISION rather than
as G3d's accident.** The shake is conflict feedback driven by channel A
(`_puzzle.digitRepeatsAt`), and it belongs in the **counter's** category, not the **ink's**.
⛔ **G4 MUST NOT NEWLY GATE THE SHAKE ON `showErrors`.**

⚠️ **ONE CITATION IN THE RESOLUTION AS GIVEN IS BACKWARDS, AND IT IS CORRECTED HERE RATHER THAN
TRANSCRIBED.** The decision said *"§4.4 gates ink+counter, not the animation."* §4.4 (line 415)
actually reads: *"**`showErrors` GATES THE INK, NOT THE COUNTER.** … **The mistake COUNTER is
not gated by it**: the loss condition is a game rule, not a display preference."* So §4.4 gates
the **ink only** — the counter is explicitly ungated. **The decision's own reasoning is
unaffected and in fact depends on the correct reading**: the shake sits with the *ungated*
counter, not with the gated ink. Only the summary clause was inverted.

**R5 — Keep `maxLines: 1`, drop the width rationale. ACCEPTED.** The correct reason: **with
`maxLines: 1` the `Text` is always exactly one line, so the region's height is structural and
independent of string width.** ⛔ **Do NOT justify the constraint by relative widths** — that
reasoning is not just weaker, it is wrong, and several strings already ellipsize at 375 in the
test font.

**R6 — Dialogs ship DISMISS-ONLY. DECIDED (option a).** Completion and game-over dialogs ship
with correct CONTENT, `barrierDismissible: false`, and a **single dismiss action**. ⛔ **No
"New Game" navigation.** Killer has no selection screen and `GameScreen` is the first route
everywhere it is mounted, so `popUntil(isFirst)` is a no-op that would read as a broken button.

⏸ **TERMINAL NAVIGATION IS OWED and lands with the selection screen, as its own chunk.**
⭐ **G4 ends the game; it does not restart it.** A future reader finding a dialog whose only
action closes it should read that as scope, not omission.

✅ **SUPERSEDED BY `c850ae5` — R6 STANDS AS A RECORD AND IS KEPT VERBATIM ABOVE.** The
completion dialog now offers **"New Game"** (`popUntil(isFirst)` → `SelectionScreen`) alongside
Close, and shows the final elapsed time; the game-over dialog is untouched. ⭐ **R6 WAS CORRECT
WHEN MADE** — its premise was that Killer had no selection screen, which held until
`SelectionScreen` landed. **The deferral it names is discharged, not abandoned.**

**R7 — `"fires haptics"` is fixed in G4's PAIRED `docs(claude):` commit. DECIDED.** Not the
`feat(app)` commit — it is a documentation correction, and it rides with G4's other
`GAME_SCREEN_DESIGN.md` tense fixes. **Removed from the owed-debt list.** Verified still
present at **§2.2 line 173** (the line number the decision cites is current — the §2.1
rewording shifted it from 156, and 173 is where it now sits).

**R8 — `_gameStarted` stays consumerless after G4. ACCEPTED as a noted fact, no action.** The
abandon-confirm dialog is out of scope because it needs the same terminal navigation R6 defers.
⚠️ **Recorded so the next reader does not treat a written-but-unread field as an oversight** —
it is armed by §2.4's first-digit rule, which is a mutation-path obligation independent of who
reads it.

**R9 — The board-size gate does NOT move in G4. DECIDED.** It stays exactly where it is —
`app/test/screens/game_screen_test.dart:42` (the constant) and `:545` (the assertion), verified
current at HEAD in a 550-line file — **unchanged, as an unmoved witness across G4's edits.**

⭐ **NOT MOVING IT IS THE POINT.** A gate that is relocated in the same commit whose regressions
it exists to catch proves nothing about that commit. ⏸ **Extraction to its own file is deferred
to its own later commit, when the file is quiet.**
