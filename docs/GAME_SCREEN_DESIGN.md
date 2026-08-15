# GAME_SCREEN_DESIGN.md — the Killer game screen

**The paper design for the surface that mounts the cage board: what state it owns, how a tap
becomes a digit, what ends a game, and where its puzzle comes from.** Written before any
screen code, and what that code is grounded against. If the implementation diverges from this
doc, one of them is wrong — reconcile before committing.

Read alongside `CLAUDE.md` (the invariants, the classic-solver containment seam, the git and
device rules — **it wins on any conflict**), `docs/CAGE_BOARD_DESIGN.md` (§5 especially — the
interaction and conflict model this screen drives), `docs/STEP8_POOL_LOADER.md` (what a
served puzzle is), and `docs/TRANSFER_MANIFEST.md` (the copy-adapt mechanisms).

⚠️ **THIS IS A DESIGN DOC, NOT A SCORED PREDICTION.** Like `CAGE_BOARD_DESIGN.md` and unlike
`docs/pg4_prediction.md`, it carries no falsifiable bars — it specifies build work rather than
a measurement. What it inherits from those gates is the predict-then-build order.

⭐ **THE PORT SOURCE IS SPLENDID'S `GameScreen` / `_GameScreenState`** (its `app/lib/main.dart`),
read in full during recon: about 1,560 lines holding the play surface, the ad flows, confetti,
audio, analytics, two repositories, the settings load and the pause overlay, all interleaved.
**This is a copy-adapt under `TRANSFER_MANIFEST.md`'s copy-clean mechanism — with two
copy-as-scaffold exceptions called out in §3 and §4**, where the skeleton transfers and the
logic inside it is replaced.

---

## 0 — Scope

**In:** the screen's state inventory and field naming; the input state machine (selection,
digit vs note mode, entry, erase, undo/redo, hint); the mutation path and its `boardVersion`
obligation; the **cage-aware win condition**; the mistake channel and the loss condition; the
completion and game-over dialogs; where the served puzzle comes from; `cageRuns` provenance;
the persistence seam; the scope line against the ad chunk; the test plan.

⛔ **Out, deliberately:** the selection screen itself (its own recon-then-design step); the
rewarded-ad hint flow and the exit interstitial (**the ad chunk** — see §8); confetti, applause
and the audio session; Firebase Analytics and Crashlytics wiring; the stats repository's
internals; the settings screen and repository; the pause / anti-cheat overlay; in-progress
save serialization (**its own step — see §7**); the rules screen and its §5.3 copy edits; the
combination helper. **Nothing here licenses building any of those.**

⚠️ **FOUR OF THOSE HAVE SINCE SHIPPED UNDER THEIR OWN DESIGNS, AND NOT ONE LINE ABOVE IS
DELETED — BECAUSE NOTHING ABOVE IS FALSIFIED.** This list says what THIS design *licenses*,
which stays true after an item ships elsewhere; §0 was never their authorization. **Shipped:**
confetti (`d48f3fb`), the settings screen and its store (`ff8bf27` / `54d5479`), a **MANUAL**
pause (the timer rung), and the selection screen (`d9c05be`). ⛔ **The pause entry is narrowed
in spirit only:** what shipped is a button, and the lifecycle / anti-cheat trigger this list
names is still absent — `WidgetsBindingObserver` is still not mixed in. **Applause and the
audio session are untouched and remain the ad/audio chunk's.** ⚠️ **§8.1 IS TREATED
DIFFERENTLY ON PURPOSE:** its *"does NOT buy"* is a factual claim about what the chunk
contains, so the shipped items are DELETED there rather than annotated. §1.3 likewise, being a
factual state inventory.

---

## 1 — What the screen owns, and what it is called

### 1.1 The boundary is already fixed

`SudokuGrid` is a `StatelessWidget` that renders a snapshot and reports a tap. It **owns**
the render of both conflict channels — `digitConflictAt` (cell-level) and `cageLayers` /
the per-cage tally (cage-level) — shipped and tested at commit 2b.

⛔ **THE SCREEN CONSUMES THOSE CHANNELS AND MUST NOT RE-IMPLEMENT THEM.** §5.2 and §5.3 put
the conflict rules in the painter precisely so the test and the paint path cannot drift. A
second copy on the screen is two rules that agree until they don't.

### 1.2 The name collision — decided

Splendid names its in-progress grid `_puzzle`, and it is a `Board`. Killer's `puzzle` is a
`KillerPuzzle` and its board is separate. **Porting the field names verbatim collides, and the
collision reads as a bug in review rather than as a rename.**

**Decided:**

| holds | name | mutability |
|---|---|---|
| the served `KillerPuzzle` — geometry, cages, solution | `_puzzle` | **immutable for the life of the game** |
| the player's in-progress grid | `_board` | mutated in place |
| the solution, extracted once at the seam (§4) | `_solution` | immutable |
| the base cage outline (§6) | `_cageRuns` | `late final` |

⭐ **AND THE SCREEN PLAYS ON A COPY: `_board = served.puzzle.board.copy()`.** This is a
decision, not an incidental. Splendid mutates its puzzle board in place because it has nothing
else; Killer must not, because **`GridPainter.shouldRepaint` omits `puzzle` on the stated
grounds that it is "immutable for the life of a game."** Mutating `_puzzle.board` in place
would make that rationale false — the code would still work via `boardVersion`, but the
comment justifying the omission would be a lie, which is the shape of thing that survives
review and misleads the next reader.

Two things fall out for free: `_puzzle.board` stays the pristine givens grid (so a reset is a
re-copy, not a re-serve), and `isGiven` becomes re-derivable rather than merely captured.

⚠️ **`_isGiven` IS STILL CAPTURED AT SERVE ANYWAY, AND THE WIDGET'S CONTRACT IS WHY.**
`SudokuGrid.isGiven`'s doc comment states it is captured at serve and NOT derivable later.
That contract holds regardless of whether this screen happens to keep a pristine board around;
depending on the copy discipline to make it derivable couples the widget's contract to a
caller's implementation detail. Capture it, as `!_puzzle.board.isEmpty(r, c)` per cell, once,
in fresh-init.

### 1.3 The state inventory

**Board and input:** `_puzzle`, `_board`, `_solution`, `_isGiven`, `_cageRuns`, `_notes`
(`List<List<Set<int>>>`), `_selected` (`(int, int)?`), `_notesMode`, `_boardVersion`.

**History:** `_undoStack` / `_redoStack`, both `List<_GameSnapshot>`, where `_GameSnapshot`
is a deep-copied `(Board, notes)` pair. Ported unchanged — cages are immutable, so a snapshot
carries no cage state and Splendid's shape is already correct here (§2.3).

**Terminal and session:** `_completed`, `_failed`, `_mistakeCount`, `_mistakeLimit`,
`_hintsRemaining`, `_hintBudget`, `_difficulty`, `_gameStarted`.

**Animation:** `_shakeController`, `_shakeAnimation`, `_shakingCell` — Splendid's
`TweenSequence` ported verbatim; the shake is a cell-anchored x-offset the painter already
reads.

⛔ **DELIBERATELY ABSENT, and each is absent for a reason stated in §7 or §8, not by
oversight:** `_isReplay`,
`_isNewBestTime`, `_hintsGranted`, `_rewardedAdShowing`, `_elapsedAtRestore`,
`_applausePlayer`, `_sameNumberHighlight` / `_timerVisible` /
`_soundEnabled` (settings-fed).

⚠️ **`highlightedDigit` IS DERIVED IN `build`, NOT STORED** — from `_selected` and `_board`,
exactly as Splendid derives it. It is a parameter of the widget, not state of the screen.

---

## 2 — The mutation path

### 2.1 The shape — one invariant, two forms

Every path that mutates the board DURING PLAY shares ONE invariant, and it is the only thing
that is uniform: **each bumps `_boardVersion` inside its own `setState`, and each tails into
`_persist()`.** That is the whole of what §5.4 relies on — a stored cage flag has to be
invalidated on exactly the set of paths that change the board, and the `_boardVersion` bump
marks that set by construction, so a derived value can never be silently missed.

The two shapes that share the invariant but NOT the sequence around it:

```
fresh move:      guard → _pushUndo() → setState { mutate; _boardVersion++ } → _persist()
undo / redo:     guard → setState { push snapshot to OPPOSITE stack; pop own;
                         restore; _boardVersion++ } → _persist()
```

⛔ **THE INVARIANT IS THE BUMP-AND-PERSIST, NOT A SHARED CALL SEQUENCE.** A fresh move calls
`_pushUndo()`; `_undo`/`_redo` MUST NOT — `_pushUndo()` clears the redo stack, which is
correct for a new move and fatal at the head of an undo (it would wipe redo on every undo).
⛔ **DO NOT "TIDY" THE PATHS TOWARD ONE TEMPLATE.** The uniformity §5.4 needs is the bump, not
the sequence; collapsing the two shapes into one to make them "match" reintroduces exactly the
redo bug the separate shapes exist to avoid.

⚠️ **"DURING PLAY" IS LOAD-BEARING, AND RESTORE IS THE KNOWN EXCEPTION.** Splendid's
`_restoreFromSnapshot` runs inside `initState` — before the first build — assigns
`_boardVersion = 1` outright rather than incrementing, and does not call persist. It is a
mount-time path, not a play mutation, and it is deliberately outside the invariant above.
⛔ **It is not a counterexample and must not be "fixed" into one** — do not wrap it in a
`setState` it does not need or add a persist call at mount. Every path that mutates the board
AFTER the first build obeys the invariant.

⛔ **THE SET OF MUTATING PATHS IS OPEN — DO NOT WRITE IT DOWN AS A COUNT.** It grows with the
surfaces that own each path: hint HAS arrived (G4), restore still comes with persistence, and **reset
(`_onResetGame`) arrives with Settings and the game-over dialog** — a real board mutation that
zeroes every non-given cell. An earlier draft of this section enumerated "six mutation paths
(digit, erase, undo, redo, hint, restore)" at three sites here, one in `CAGE_BOARD_DESIGN.md`
§5.4 and one in `grid_painter.dart`'s own comment, and **it omitted reset — so the count was
wrong for Splendid, which has seven.** ⚠️ **NO SINGLE INTEGER WAS EVER CORRECT FOR BOTH
CODEBASES AT ONCE** — Killer at G3 has four — **which is the tell that the enumeration was the
defect and not the number.** ⛔ **And the counted-phrase sweep could never have caught it:**
`paths` is not among its nouns, and `CLAUDE.md` forbids widening the grep. It was found by
reading the port source.

*Illustrative only, **explicitly NOT exhaustive** and not to be relied on as a checklist:
today the built paths are digit, erase, undo and redo.*

### 2.2 Per entry point

**`_onCellTap(row, col)`** — the widget's callback. Toggles: tapping the selected cell
deselects. **Not a mutation** — no undo push, no `boardVersion` bump; `shouldRepaint` already
watches `selected`.

**`_onDigit(digit)`** — guards on `_completed` / `_failed` / no selection / `_isGiven`. In
notes mode: refuses if the cell holds a value, then toggles the digit into `_notes[r][c]`.
Otherwise: skips the no-op re-entry (so it never pollutes the undo stack), arms `_gameStarted`
on the **first digit** (§2.4), places the value, clears that cell's notes, evaluates the
mistake channel (§4.3), bumps `boardVersion`, fires the shake (§4.4), then
`_checkLoss()` and `_checkWin()`.

**`_onErase()`** — guards on `_isGiven`, and on the mode-appropriate emptiness (nothing to
erase). Clears notes in notes mode, else clears the value. ⚠️ **Splendid's erase gained its
disabled treatment only when the control moved out of the number pad, and `_onErase` itself
still has no `_completed` / `_failed` guard — the guard lives in the button's `onTap`.
Killer puts the guard in BOTH places**, matching `_onDigit`, because a counter's ceiling is
enforced where the counter is mutated and not only where it is offered.

**`_undo()` / `_redo()`** — pop one stack, push the current snapshot to the other, restore
board and notes, bump `boardVersion`, persist. The two-stack shape is ported unchanged, and
⛔ **NOT through `_pushUndo()`**, which clears the redo stack (§2.1).

**`_onHint()`** — prefers the selected cell if it is a non-given empty cell, else the first
empty non-given cell in row-major order; fills it from `_solution`, clears that cell's notes,
decrements `_hintsRemaining`, selects the filled cell, then `_checkWin()`. Ported unchanged
(§8 governs which hint machinery does *not* come with it).

### 2.3 What cages change here — nothing

⭐ **THE MUTATION PATH IS CAGE-BLIND AND THAT IS CORRECT.** Cages are immutable for the life
of the puzzle: the player writes digits and notes into cells, never into a cage. So the undo
snapshot carries `(Board, notes)` and no cage state, and `_pushUndo` does not deep-copy a
partition that cannot change.

**Where cages DO bite is exactly two places, both outside this path:** the win condition (§3),
and serialization (§7) — because a save without its cages is not a Killer save (invariant #5).

### 2.4 The first-digit rule, preserved

A game counts as **started** on the first digit entered, not on opening the puzzle
(`CLAUDE.md`'s stats model). `_gameStarted` arms inside `_onDigit`'s value branch, before the
placement, and is what the stats "started" event hangs off. ⚠️ **Notes do not start a game** —
Splendid's gate sits in the value branch below the notes early-return, and that placement is
deliberate.

### 2.5 The `boardVersion` obligation — named so it is inherited

⛔ **EVERY MUTATING `setState` BUMPS `_boardVersion`, WITHOUT EXCEPTION.** `Board` is mutable
and mutated in place, so `old.puzzle != puzzle` can never fire in `shouldRepaint` — the
reference is identical across a move. `_boardVersion` is the monotonic proxy, and it is the
only thing that dirties the painter.

⭐ **THIS DESIGN ADDS NO NEW STORED BOARD STATE, WHICH IS WHY NO NEW `shouldRepaint` FIELD IS
NEEDED.** Cage conflicts and the per-cage tally are derived inside `paint()` from
`(board, cages)`; the mistake count is screen state that the painter never reads. **The rule
if that ever changes, restated here because the failure is silent: any cage-derived state the
screen stores and mutates in place inherits this idiom exactly.** A mutable structure that
does not bump `_boardVersion` produces a silently stale board, not a crash.

---

## 3 — The win condition — cage-aware, and it belongs in the engine

### 3.1 The trap

⛔ **`Board.isSolved` IS CLASSIC-ONLY, AND A VERBATIM `_checkWin` PORT SHIPS A FALSE WIN.**
It checks completeness plus a `peersOf` sweep — row, column and box — and knows nothing about
cages. A filled grid satisfying the classic three while violating every cage sum returns
`true`. That is invariant #1's failure shape one layer up, and it is the exact pattern
`CLAUDE.md`'s copy-as-scaffold mechanism warns about: *"a copied uniqueness checker that still
calls classic propagation looks done and ships false results."*

⚠️ **AND NEITHER EXISTING GUARD CATCHES IT.** §6.7's grep is `isValidPlacement\|peersOf`, and
`isSolved` contains neither string — the classic logic sits one call deeper, inside
`board.dart`, where it is a **legal** caller. `CLAUDE.md`'s containment seam 4 enumerates
`Board.peersOf` and `Board.isValidPlacement` and does not name `isSolved`. **The structural
blind spot is "classic logic behind a name that does not match the pattern."**

### 3.2 The decision — a new engine method, deliberately not a third `isSolved`

**`KillerPuzzle.isSolvedBy(Board board)` — new, in `engine/lib/src/killer_puzzle.dart`, its
own reviewed commit with headless tests.**

**True when all three hold:**

1. `board.isComplete` — every cell filled. Cheapest, tested first.
2. **No repeat in any unit**, iterated over `allUnits` — rows, columns, boxes **and cages**.
   This is the Killer-aware form of what `Board.isSolved` does classically, and routing it
   through `allUnits` is what makes the cage a fourth unit kind here as everywhere else.
3. **Every cage's placed total equals its target sum.**

**Why the engine and not the screen — four reasons, each independently sufficient:**

- It is cage semantics, which is engine logic. The screen has no business defining what
  "solved" means for a Killer puzzle.
- It needs `allUnits` and `cages`, both of which are `KillerPuzzle`'s.
- Keeping the containment-critical check out of `app/lib` means it is not guarded only by a
  grep with a known structural blind spot.
- ⭐ **It puts a correctly-named cage-aware answer NEXT TO the wrong ones.** The next porter
  reaching for a solved check finds `isSolvedBy` adjacent to `isSolved` in the same type's
  neighbourhood. Naming is the cheapest guard available and the only one that scales past
  enumeration.

⛔ **NOT NAMED `isSolved`.** Two exported members already carry that name with two different
meanings (§3.4). A third would make the name useless. `_puzzle.isSolvedBy(_board)` also reads
correctly at the call site: the puzzle judges the board.

⚠️ **STATED PRECONDITION: `isSolvedBy` is exhaustive only on a COMPLETE PARTITION.**
`KillerPuzzle` is deliberately permissive about coverage (its constructor doc says cages need
not cover every cell, because the generator must represent a partial partition). On a partial
partition, clause 3 simply does not constrain uncaged cells. **Every served puzzle is a
complete partition by construction** — KPZ1 encodes a partition and PG4 validated it — so this
is a precondition satisfied upstream, not a hole. `isCompletePartition` exists and is the
right thing to assert against in debug.

### 3.3 The rejected alternative, recorded so it is not re-proposed

**`_board` equals `_solution`, element-wise.** Cheaper, and on a uniquely-solvable puzzle it
is *equivalent* — the unique solution is the only solved grid, and uniqueness is PG4-verified.

**Rejected as the primary check**, for two reasons: it makes winning a property of the
**stored answer** rather than of the **grid**, so a corrupt `s` field would produce a wrong
verdict in both directions with nothing to catch it; and it couples the win to the solution
being present, re-entangling a condition §4 deliberately keeps independent. ⭐ **The
equivalence is worth knowing precisely because it makes the two a mutual cross-check** — but
building that cross-check is not licensed here.

### 3.4 The full classic trap surface — recorded, and its fix is OWED elsewhere

Enumerated during Gate 2 against `board.dart` read in full and against `engine.dart`'s export
list. **The members reachable from `app/lib` whose behaviour is classic-only:**

| member | classic because | §6.7 grep |
|---|---|---|
| `Board.peersOf` | the primitive — row ∪ col ∪ box | ✅ catches |
| `Board.isValidPlacement` | loops `peersOf` | ✅ catches |
| `Board.isSolved` | `isComplete` + a `peersOf` sweep | ❌ **misses** |
| `CandidateGrid.isSolved` | delegates to `board.isComplete` — promises "solved", checks only "filled" | ❌ **misses** |

⚠️ **`Board.isComplete` IS A NEAR-MISS OF A DIFFERENT KIND AND IS DELIBERATELY NOT IN THAT
TABLE.** It contains no unit logic at all, so it is not a containment leak — but "every cell
is filled" is not a win condition on either board type. **Name it in a design, keep it out of
the seam**; padding the seam with a member that is not classic-only would make the seam's own
list less trustworthy.

✅ **The surface is BOUNDED:** `solved_grid_builder.dart` is not exported from `engine.dart`,
so its classic calls are unreachable from `app/lib` without a visible `src/` import — seam 3
holds.

⛔ **THE GREP AND SEAM-4 WIDENING IS ITS OWN LATER COMMIT AND THIS DESIGN DOES NOT PERFORM
IT.** What that commit must contain: all four members named in `CLAUDE.md` seam 4 and in
§6.7's pattern, **plus a note that the pattern's blind spot is structural** — classic logic
behind a non-matching name — **so the next porter knows a fifth would not be caught either.**

⛔ **AND THE SCREEN MUST NOT DEPEND ON THAT COMMIT HAVING LANDED.** The screen is correct
because it calls `isSolvedBy`, not because a grep would have caught the alternative. The
widening is a net for the next porter, not this one.

---

## 4 — The solution, the mistake channel, and the loss condition

### 4.1 The three sub-calls, decided

**(i) `s` is REQUIRED on serve — fail loud.** `PoolLoader._decode` reads `record['s']`,
base64-decodes it and expands it with `Kpz1.unpackCells(..., allowEmpty: false)`, throwing a
`FormatException` on a missing or malformed field — **the same idiom as the id-mismatch check
already sitting beside it in that method.** It is present on 100% of shipped records (146 of
146 on the pack inspected, at the spec's exact `ceil(N/2)` byte length at both geometries) and
was PG4-validated element-wise. **A record without a readable `s` is a corrupt pack, not a
servable puzzle**, and an optional field would make every consumer carry a null path forever
for a case the shipped artifact cannot produce.

**(ii) The solution rides INSIDE `KillerPuzzle`, via `copyWith(solution:)` — not on
`ServedPuzzle`.** The field already exists, and its serialization already carries
`'solution'`, so §7 gets it free. **`ServedPuzzle` exists to carry the `id`** — its own doc
comment says the id "cannot be recovered from the `KillerPuzzle`." The solution can. Splitting
one puzzle across two objects to avoid a `copyWith` would be the wrong seam.

⚠️ **WHAT GUARDS A WRONG-SIZE SOLUTION IS `unpackCells`, NOT THE CONSTRUCTOR — and an earlier
draft of this clause got that backwards.** `copyWith` *does* re-run the validating constructor
(it is an expression body calling the primary generative constructor; there is no field-copy
fast path), and that constructor *does* throw `FormatException` on `s.config != config`. **But
it cannot fire on this path:** `unpackCells` is handed the puzzle's own `config`, so the
returned `Board` carries exactly that geometry and the comparison is structurally incapable of
being unequal. A real size mismatch is caught one step earlier, by `unpackCells`' byte-length
check. ⛔ **G3 and G4 must not cite the constructor as what protects the loader** — it is a
genuine backstop for other callers and a dead one here. ⚠️ **AND NO TEST EXERCISES IT**, by
construction: the wrong-length and empty-cell cases throw inside `unpackCells` before
`copyWith` runs, and the valid case makes `copyWith` succeed. This paragraph is the record of
a read, not of a test.

**(iii) The screen takes a NON-NULL `Board solution`, extracted once at the call-site seam.**
`KillerPuzzle.solution` stays nullable — the generator legitimately produces puzzles without
one — but the loader guarantees it is populated on the serve path, so the screen's constructor
requires it non-null and the extraction happens once, where the guarantee is. **The screen has
no nullable-solution path anywhere.**

⭐ **THIS FOLDS THE RECON'S OPTION (c) INTO (a) RATHER THAN CHOOSING BETWEEN THEM:** the data
is wired (a), and the boundary is typed so the screen never null-checks (c).

### 4.2 Why this was worth doing at all

⚠️ **THE DECIDING REASON IS THE AD MODEL, NOT GAMEPLAY** — recorded because a future reader
will otherwise re-open it as a gameplay question. `CLAUDE.md`'s rewarded format is *"extra
hints, unlock the combination helper for a session, or 'check my grid'"* — **two of those
three need the solution** — and the same section says to *"lean on rewarded"* precisely
because Killer's longer sessions make interstitials costlier. Shipping without the solution
would cut rewarded inventory to one unbuilt item at the point the plan leans hardest on it.

**Supporting:** PG1's settled decision 3 stored the solution and named *"check-my-grid plus
completion-detection"* as its own justification, so the bytes were already paid for; and the
wiring is reversible at the UI level (the mistake limit is a settings value) where its absence
would not have been (re-adding it means re-opening the loader, the serve contract, the
persistence schema and the screen).

### 4.3 The mistake / conflict split — preserved exactly

| | test | drives |
|---|---|---|
| **MISTAKE** | `_solution.valueAt(r, c) != digit` | `_mistakeCount`, and the loss condition |
| **CONFLICT — cell-level** | §5.2 (a) — repeat in row / column / box / **cage** | the **red digit** and the shake |
| **CONFLICT — cage-level** | §5.2 (b) or (c) — the cage's total is provably wrong | the **red cage BORDER** — no digit reddens, no shake |

⭐ **THEY GENUINELY DIVERGE, AND KILLER WIDENS THE GAP.** A digit can be wrong without being
red, and a correct digit can turn red against a wrong one placed earlier. Under a
conflict-only design a player could fill cells with legal-but-wrong digits and get nothing
back until a cage completed — **which is precisely the feedback the mistake channel exists to
provide.**

⛔ **THE LOSS CONDITION RIDES THE MISTAKE CHANNEL AND ONLY THAT CHANNEL.** `_checkLoss` fires
when `_mistakeCount >= _mistakeLimit`. **A cage-border conflict is not a mistake and must
never increment the counter** — it is a rule violation the player can see and fix, and §5.3
already says it reddens no digit and fires no shake.

### 4.4 The shake — off the widget's rule, never a re-derived classic check

⛔ **DO NOT PORT `_onDigit`'s `Board.isValidPlacement` SHAKE TRIGGER.** It is the banned
classic primitive; ported verbatim it shakes on row/column/box repeats and **silently never
shakes on a cage repeat.** ✅ This one *is* caught by §6.7's existing committed test, which
greps all of `app/lib` — but being caught by a test is not the reason to avoid it.

**The shake fires off channel A — the same rule the painter uses to redden the digit** — so
the ink and the animation cannot disagree about what a conflict is.

✅ **THE SEAM EXISTS — SETTLED BY G2a, as §10 item 1 records.** `digitConflictAt` is a method on
`GridPainter`, which the screen constructs indirectly through `SudokuGrid` and does not hold a
reference to — so the rule was lifted to `KillerPuzzle.digitRepeatsAt`: the painter delegates to
it, and the screen calls it directly. ⛔ **Neither re-derives it.** One definition, which was the
whole point.

⚠️ **`showErrors` GATES THE INK, NOT THE COUNTER.** `digitConflictAt` and `_cageConflicts`
both gate on `showErrors` — it is the player's "show me my mistakes" setting. **The mistake
COUNTER is not gated by it**: the loss condition is a game rule, not a display preference, and
silencing the ink must not silently make the game unlosable.

### 4.5 One inherited trap the solution's arrival makes live

⚠️ **`_exhaustedDigits()` COUNTS PLACED CELLS, NEVER CELLS THAT MATCH THE SOLUTION.**
Splendid's comment says why and it now applies to Killer for the first time: counting
correctness would leak the solution — a player could place nine 7s, see the pad button stay
un-greyed, and learn for free that one is wrong, **a free error-checker that defeats the
mistake limit entirely.** The button reflects what the player did, not what is true. Ported
verbatim, comment included.

---

## 5 — Where the puzzle comes from

### 5.1 The screen receives; it does not serve

**`GameScreen` takes a REQUIRED, already-served puzzle.** Splendid's `SelectionScreen._onPlay`
resolves everything before pushing — pool read, else a background generation raced against a
loading threshold — and threads a ready result plus the settings-resolved budgets into
`GameScreen`. **Killer keeps that shape.**

⛔ **DO NOT PORT `_initFresh`'s SYNCHRONOUS-GENERATION FALLBACK.** On-device generation is not
a v1 feature, a single 9×9 givens-free uniqueness call runs 4–22 s, and the fallback would
reintroduce exactly what the pre-generation decision retired — a spinner on New Game,
violating invariant #8. **No fallback branch, and no `targetDifficulty`-driven generation
path.** The tier is still passed in, for the header label and the stats key.

⭐ **THIS ALSO REMOVES `GameScreen` AS A CANDIDATE OWNER OF `PoolLoader`**, which is what
`CLAUDE.md` flags as an open architecture call. A per-tap loader inside the screen would
rebuild `_packEntries` and the tier index — **up to 81 asset reads for 6×6-hard** — on every
single game.

### 5.2 What is upstream, and not this screen's problem

⛔ **`PoolLoader.serve` THROWS `StateError` for a `(geometry, tier)` the manifest lists no
pack for**, and `Difficulty` still carries `beginner` and `expert` that the pool cannot serve.
**The guard is the selection screen's** — whether as a static list, or derived from the
manifest or `TierTable`, is that screen's design question. The `GameScreen` is downstream of
a successful serve and does not own it.

### 5.3 What is OWED

- **No selection screen exists.** It is the next recon-then-design step after this one.
- **Nothing in the SHIPPED app constructs a `PoolLoader` or calls `serve`.** `main.dart`'s
  `home:` is still `ShellPlaceholderScreen`. ⚠️ **The throwaway debug entrypoint
  `main_g3_debug.dart` DOES both** — it builds a loader over `AssetPackSource` +
  `PrefsSeenStateStore`, serves one real puzzle and mounts `GameScreen` on it. **The true claim
  is "no product path calls it", not "constructed nowhere".** The loader wiring commit (§9)
  changed what `serve` returns and not who calls it; the caller arrived later, and it is a
  development surface whose removal trigger is the selection screen.
- ✅ **The loader-lifetime call is SETTLED** — ONE loader, held across taps as a `State` field on
  the selection screen. `docs/STEP8_POOL_LOADER.md` said "measure before optimising"; the
  measurement is `docs/SELECTION_SCREEN_DESIGN.md` §1 and the decision is its §3.
  **This design narrowed it (the owner is in the selection flow); that design closed it.**

---

## 6 — `cageRuns` provenance

**`late final List<PerimeterEdge> _cageRuns`, assigned ONCE in fresh-init alongside
`_isGiven`, from `cageOutlineRuns(_puzzle.config, _puzzle.cages)`.**

⛔ **NEVER IN `build`.** `SudokuGrid` is a `StatelessWidget` rebuilt whenever its parent
rebuilds — which, on this screen, is every digit, every selection change and every timer tick
if one is ever added. §1.5 derives the base outline **once per puzzle** from immutable data;
computing it per build would fake per-build as per-puzzle. `cageOutlineRuns` also runs
`validatePerimeter`, which **throws `StateError`** — ⛔ it does NOT assert, so it fires in
release builds too — and does real per-cage emission, dedupe and merge work. ⭐ **CORROBORATED
ON DEVICE:** S3's verification was a `--release` run, where asserts are stripped, and the board
rendered — so what passed was a live throw, not a compiled-out assertion.

⭐ **THIS SCREEN IS THE HOME `SudokuGrid.cageRuns`' DOC COMMENT NAMES** — *"its correct home is
the future GameScreen's state, which computes it on serve and holds it."* That obligation is
discharged here.

On a restore (§7), it is re-derived from the restored puzzle's cages by the same call — the
runs are a pure function of `(config, cages)` and are not themselves persisted.

---

## 7 — Persistence and resume — the call

### 7.1 Resume is v1 scope, and it is NOT this chunk

**`CLAUDE.md`'s platform baseline requires local persistence of game state including cages,
so resume ships in v1.** But in-progress cage serialization is its own step —
`CAGE_BOARD_DESIGN.md` §0 explicitly puts it out of the board chunk, and it needs a
`PersistedGameState` analogue designed against `KillerPuzzle`'s JSON rather than against
Splendid's flat cell lists.

**Decided: the first `GameScreen` commits ship WITHOUT resume, behind a named seam.**

### 7.2 The seam, and why it goes in from day one

**`_persist()` is called at the tail of every mutating path from the first commit, and its
initial body is empty with a doc comment saying so.**

⭐ **THE REASON IS §2.1's UNIFORM SHAPE.** Retrofitting the save call later means revisiting
every mutation site — and a save wired into all but one of them is a corruption that only
shows up as a lost move. Writing the call sites once, when the mutation path is being designed
anyway, costs nothing.

⚠️ **AND THE PARTIAL-WIRING HAZARD ARRIVES BY SCHEDULE HERE, NOT BY OVERSIGHT.** G3 wired the
seam into the paths it built — digit, erase, undo, redo — and **hint HAS joined it (G4); restore
joins when persistence lands.** That is the same shape this section warns about, so
`_persist()`'s doc comment names its current callers and the ones still to come; the gap is
made visible rather than left latent.

⛔ **AN EMPTY `_persist()` IS ITSELF A TRAP IF IT IS NOT LOUD.** A method that looks like it
saves and does not is worse than no method. Its doc comment must state plainly that this
screen does not yet persist, that resume does not work, and what step fills it in. **A silent
no-op is not acceptable; a documented one is.**

✅ **DISCHARGED — THE PERSISTENCE RUNG FILLED IT IN, AND THIS SECTION IS KEPT AS THE RECORD OF
WHY THE EMPTY METHOD WAS ACCEPTABLE WHILE IT LASTED, NOT AS CURRENT STATE.** `_persist()` has a
body: it builds a `SavedGame` — `KillerPuzzle`'s JSON plus the play board, notes, both stacks,
the counters and `elapsedMs` — and writes it through `SavedGameStore` behind a terminal guard,
so a won or lost board is never saved as resumable. Restore is `_restoreFromSnapshot`, reached
from `initState` via a `resumeFrom` parameter, and `SelectionScreen` offers the Resume button.
⚠️ **The partial-wiring hazard above is CLOSED: restore has joined the seam**, which is the one
item this section listed as still to come.

### 7.3 What the later step inherits for free

⭐ **§4.1's sub-call (ii) already solved the hard half.** Because the solution rides inside
`KillerPuzzle`, and `KillerPuzzle` serialization already carries **cages, board and solution
in one versioned envelope**, the persistence step does not have to invent cage serialization —
it composes: the `KillerPuzzle` JSON, plus the play `Board`, notes, undo/redo stacks and the
counters. **Invariant #5 is satisfied by the type, not by remembering** — a cageless Killer
save is not expressible.

---

## 8 — Port shape: the scope line, and what lands when

### 8.1 The line against the ad chunk

**This chunk buys:** input state and the mutation path, undo/redo, the mistake counter, the
mistake-limit loss condition and its game-over dialog, the completion dialog, and **a plain
hint button against a settings-resolved budget.**

⛔ **It does NOT buy, and the first commits must not accrete:** the rewarded-ad hint flow
(`_onWatchAdForHint`, `_preloadRewarded`, `_onRewardEarned`, `_resumeAfterRewardedAd`),
`_hintsGranted`, `_kMaxRewardedHintsPerGame`, the `+1 Hint` control, the exit interstitial and
its preload, applause and the audio session, the analytics events, the LIFECYCLE
anti-cheat pause, and `_isReplay` and the best-time machinery.

⚠️ **THE AD FLOWS ARE INTERLEAVED INTO THE PORT SOURCE'S OWN INPUT PATH, NOT BOLTED BESIDE
IT** — `initState` banks an interstitial and preloads a rewarded ad, `_onDigit`'s tail reaches
the stats repository, `_checkWin` awaits it. **The port is a filter, not a copy**, and that is
the one place this chunk uses `TRANSFER_MANIFEST.md`'s copy-as-scaffold discipline rather than
copy-clean: the structure transfers, the interleaved services do not.

### 8.2 The commit sequence — my call

| # | commit | contains | depends on |
|---|---|---|---|
| **G1** ✅ **LANDED** | loader wiring | `_decode` reads and expands `s`, throws on missing/malformed; `copyWith(solution:)` attaches it. Engine tests. | — |
| **G2** ✅ **LANDED** | the win condition | `KillerPuzzle.isSolvedBy`, headless tests including the cage-violating filled grid. | — |
| **G3** ✅ **LANDED** | the screen plays | mount `SudokuGrid`, state inventory, mutation path, undo/redo, number pad, control row, `_cageRuns`, the `_persist()` seam. **No terminal states.** | G1 (constructor takes the solution) |
| **G4** ✅ **LANDED** | the game ends | win check wired, completion dialog, mistake counter, loss condition, game-over dialog, hint button — **plus the live status table**. ⛔ Dialogs shipped dismiss-only; terminal navigation was owed to the selection screen. ✅ **SUPERSEDED (`c850ae5`)** — the completion dialog now offers New Game plus the final time; the game-over dialog is unchanged. | G1, G2, G3 |
| **G5** | *(independent, owed)* | the grep and seam-4 widening — §3.4. **Not blocking; not part of the screen.** | — |

**G1 and G2 are engine commits and go first** because both are small, both are independently
testable headless, and both are things G4 would otherwise have to stub. **G3/G4 splits at "you
can play" versus "the game can end"** — G3 is reviewable as a complete input machine without
any terminal-state reasoning in the diff, which is the largest single reduction in review
surface available here.

⚠️ **G3 IS PLAYABLE BUT NOT WINNABLE, AND ITS COMMIT MESSAGE MUST SAY SO.** A screen that
takes input and never ends looks finished in a simulator.

---

## 9 — Test plan

Written as a plan, not as code. **The engine half is headless** (`dart run --enable-asserts`,
never `dart test` — `CLAUDE.md`'s testing rule); the screen half is `flutter test`.

**9.1 `isSolvedBy` (engine, G2).** ⛔ **The load-bearing case: a filled grid that satisfies
every row, column and box while violating cage sums returns FALSE** — this is the exact grid
`Board.isSolved` returns true for, and a test that only checks the happy path would pass the
classic implementation. Plus: a genuine solution returns true; an incomplete grid returns
false; a grid with a **cage repeat** but no classic repeat returns false (the fourth unit
kind); both geometries.

**9.2 The loader (engine, G1).** A record with a valid `s` yields a puzzle whose `solution` is
non-null and complete; a record with **no** `s` throws `FormatException`; a record with a
**malformed** `s` (wrong length, a zero nibble under `allowEmpty: false`) throws. ⭐ **And a
real-bundle case, in the idiom `AssetPackSource`'s test already established:** serve one
puzzle through the real asset bundle and assert the solution came back populated.

**9.3 The mutation path (screen, G3).** Selection toggles off on re-tap; a digit into a given
is refused; notes mode toggles rather than replaces; erase respects mode; **`_pushUndo` clears
the redo stack**; undo/redo round-trips board *and* notes; the no-op re-entry does not push
undo; `boardVersion` increases on every mutating path and **not** on selection.

**9.4 Terminal states (screen, G4).** ✅ **BUILT, AND COVERED EXCEPT WHERE NOTED.** A completed
correct grid triggers the completion dialog exactly once (the once-only guard); `_mistakeCount`
increments on a wrong digit and **not** on a conflicting-but-correct one; reaching
`_mistakeLimit` fires the loss; **`showErrors: false` silences the ink but the counter still
counts**; and after either terminal state the input seam refuses further digits. ⛔ **NOT COVERED
BY A SCREEN TEST: `_mistakeCount` must not increment on a cage-border (channel-B) conflict.**
That clause is spec-only — the screen suite has no channel-B case — and it is stated here rather
than left to read as passing. A completed grid with a cage violation failing to win is covered at
the ENGINE level by `isSolvedBy`'s tests, not by this suite.

**9.5 Containment (screen).** §6.7's existing grep test covers `app/lib` and needs no change —
but ⚠️ **it would not catch `isSolved`,** which is why §3.2 puts the check in the engine and
§3.4 records the widening as owed.

---

## 10 — Open, and what would settle each

1. ⚠️ **THE CHANNEL-A SEAM FOR THE SHAKE (§4.4).** `digitConflictAt` lives on `GridPainter`,
   which the screen does not hold. **Options:** lift the rule to a free function or a
   `KillerPuzzle` method that both the painter and the screen call; or have `SudokuGrid`
   expose it. ⛔ **What is NOT an option is the screen re-deriving it** — that is two copies
   of §5.2 (a). ✅ **SETTLED — AND EARLIER THAN THIS ITEM PREDICTED.** Not by "the G3 build as
   a small design call in the diff", but by **G2a (`d7f507e`), which lifted the rule to
   `KillerPuzzle.digitRepeatsAt`** — one of the options listed above — so `GridPainter`
   delegates and carries no copy, and the screen reaches the same definition through the
   `_puzzle` it already holds. ⚠️ **What remains is a CONSUMER, not the seam:** nothing fires
   the shake until G3d wires `_onDigit`. The reachability problem this item was about is gone.
2. ✅ **THE PoolLoader LIFETIME (§5.3) — SETTLED.** `docs/SELECTION_SCREEN_DESIGN.md` §1 took the
   measurement this item asked for, on a physical iOS device (`--profile`, cold):
   `availableBuckets()` at **0.9 ms opening zero packs** (M2), and a first 6×6-hard serve at
   **28.1 and 48.4 ms across 82 pack reads** (M3). Its §3 then decided the shape: ONE loader,
   held as a `State` field on the selection screen. **§1.1's closure is that the whole serve is
   under 50 ms, so it was decided on clarity rather than on performance.** ⚠️ Read §1.3 for what
   these numbers do NOT carry — M5 is a 6×6-hard figure and **must not be restated as a flat
   zero**, and Android is measured-owed.
3. ✅ **WHERE `mistakeLimit` AND `hintBudget` COME FROM — SETTLED (SET2, `be491a5`).**
   `SelectionScreen._onPlay` resolves them from `GameSettingsStore` at the tap and threads them in,
   exactly as Splendid does and for Splendid's stated reason: `initState` seeds `_hintsRemaining`
   synchronously, so an async load inside this screen would race its own fresh-init. ⚠️ **The
   parameters and their defaults REMAIN** — they bind only a caller that omits them, which on the
   product path is nobody. **This item read *"but nothing reads it"* until SET2; superseded.**
4. ✅ **`showErrors` — SETTLED WITH ITEM 3 (SET2, `be491a5`), AND THE INVERSION IS CLOSED IN BOTH
   DIRECTIONS.** It had a producer and no consumer; `_onPlay` is now the consumer. The parameter and
   its `true` default remain, on item 3's terms.
5. ✅ **THE COMPLETION DIALOG'S CONTENT — FILLED BY THE STATS PORT, EXACTLY AS THIS ITEM
   PREDICTED.** It read *"beyond 'you won' — best time, stats, replay — depends on the stats
   repository, which is out of scope here. The dialog lands with its structure and minimal
   content; the stats port fills it."* ⭐ The final time arrived earlier, at `c850ae5`; the stats
   rung added the **"New best time!"** line (ST2, `98bd3ea`), which renders the verdict
   `StatsStore.recordGameCompleted` RETURNED rather than re-deriving it — so the label cannot
   disagree with what was stored. ⛔ **REPLAY IS NOT PART OF THIS** — that action belongs to the
   game-over dialog, and the win dialog still has none.
6. ⚠️ **THE STATUS REGION'S HEIGHT IS STABLE ONLY WHILE ITS LABELS DO NOT WRAP — and nothing
   structural guarantees that.** The region has no explicit height: it is
   `lineHeight(15) + 2 + lineHeight(22)`, produced by two `Text` widgets existing at those
   sizes. The board's side is `min(availableWidth, availableHeight)` with this region
   subtracted from the height, so **a wrapped label silently SHRINKS THE BOARD.** Measured
   under `flutter_test`'s em-square fallback font: `"Difficulty"` needs 150pt in a ~119.7pt
   column, and the region swells **54 → 106**, taking 52 points off the board.

   ⛔ **SPLENDID CONSTRAINS NEITHER `Text` — no `maxLines`, `overflow`, `softWrap` or
   `FittedBox` — so this is INHERITED, NOT INTRODUCED, and there was no upstream answer to
   copy.** G3b constrains its placeholder with `maxLines: 1` + `overflow: ellipsis`, which
   makes the region's height a function of structure alone. ✅ **THE LIVE `_StatusTable` CARRIES
   IT.** Both `Text`s keep `maxLines: 1` + `overflow: ellipsis`, so the region's height stays a
   function of structure, and the board-size gate **measured 319.0** unchanged after the counters
   went live. ⛔ **It must keep carrying it** — nothing downstream of that gate re-checks the
   status region.

   ⏸ **OPEN: what should happen at LARGE TEXT SCALE.** Ellipsis keeps the board stable and
   costs legibility; letting the region grow keeps the labels and shrinks the board. ⚠️ **The
   Roboto width estimates that say nothing truncates on-device at default scale ARE
   ESTIMATES**, and neither option has been evaluated on a device. **Settled by:** the
   settings / accessibility work, together with invariant #7's on-device prototype — the same
   prototype that owes `kLabelInsetRatio` and the cage-stroke constants.

---

## 11 — Build steps this design licenses

⛔ **AND NOTHING ELSE.** Each is its own reviewed commit, gated by Rohan on `flutter analyze`
0 / `dart analyze` 0 and a green suite.

1. **G1** — `PoolLoader._decode` reads `s`, expands via `Kpz1.unpackCells`, throws
   `FormatException` on missing/malformed, attaches via `copyWith(solution:)`.
2. **G2** — `KillerPuzzle.isSolvedBy(Board)`, with §9.1's tests.
3. **G3** — the screen: mount, state, mutation path, undo/redo, controls, `_cageRuns`, the
   documented-empty `_persist()` seam.
4. ✅ **G4 — DONE** — terminal states: win, completion dialog, mistake counter, loss, game-over
   dialog, hint, live status table.
5. **G5** — *(independent of the screen)* the §6.7 grep and `CLAUDE.md` seam-4 widening to name
   all four classic-only members, plus the structural-blind-spot note.

⛔ **NOT licensed by this design:** the selection screen, the settings port, the stats port, in-
progress save serialization, the ad seam, the rules screen and its §5.3 copy edits.
