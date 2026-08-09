# CAGE_BOARD_DESIGN.md — the Killer cage board

**The paper design for the cage layer: how a cage is outlined, where its sum sits, how a
cell's space is divided, and what turns a digit red.** Written before any board code, and
what that code is grounded against. If the implementation diverges from this doc, one of
them is wrong — reconcile before committing.

Read alongside `CLAUDE.md` (the invariants, the classic-solver containment seam, the
device rules — **it wins on any conflict**), `docs/TRANSFER_MANIFEST.md` (the copy-adapt
mechanisms, and its standing record that Splendid's board is a **plain grid with no cage
concept**), and `docs/STEP8_POOL_LOADER.md` (what a served puzzle is).

⚠️ **THIS IS A DESIGN DOC, NOT A SCORED PREDICTION.** Unlike `docs/pg4_prediction.md` or
`docs/hard_yield_prediction.md` it carries no falsifiable bars, because it specifies build
work rather than a measurement. What it *does* inherit from those gates is the
predict-then-build order: the decisions are settled here, in writing, before code exists.

⭐ **THE PERIMETER SECTION IS THE ONE PART THAT RESTS ON MEASUREMENT.** It was prototyped
first, in a throwaway spike (`spike/cage_perimeter/`), against the real `Cage`,
`GridConfig` and `CagePartitioner` — not against invented types. Every number in §1 is
from that run. **Invariant #7 demanded exactly this** (*"Prototype this EARLY"*), and the
spike is that prototype.

---

## 0 — Scope

**In:** cage outline derivation and painting; the cage-sum label and the cell-space
reservation it needs; cage-aware selection feedback; cage-aware conflict (the red digit);
the colour-class extension and repaint obligations; the test plan.

⛔ **Out, deliberately:** how the board obtains a puzzle (the loader wiring is its own
step); save/resume and serialization of in-progress cage state; settings threading;
completion and game-over; the combination helper; cage-completion animation, cage-tint
palettes and VoiceOver cage announcements (**all Part 2** — `CLAUDE.md`'s out-of-scope
list). Nothing here licenses building any of those.

---

## 1 — The perimeter

### 1.1 Coordinate convention (inherited, not invented)

Unchanged from the render substrate:

- A cell `(row, col)` occupies `Rect.fromLTWH(col * cs, row * cs, cs, cs)`.
- Origin top-left; **row is y, col is x**.
- A **lattice point** `(row, col)` is the pixel corner `(col * cs, row * cs)`.
- `cs` is `constraints.maxWidth / config.size`, from the `LayoutBuilder`.

⚠️ **`cs` IS CURRENTLY DERIVED TWICE** — once in the widget for hit-testing, once in the
painter for drawing — and the two agree only because `AspectRatio(1)` forces square. The
cage layer adds a third consumer (perimeter → pixels). **It must not add a fourth
derivation**: pass `cs` down or derive it in exactly one place. Recorded because three
copies of one quantity is how they start disagreeing.

### 1.2 Edge emission

For each cell `(r, c)` in the cage, emit the edge on each side whose neighbour across it
is **not in the same cage**:

| side | emit when | segment |
|---|---|---|
| top | `(r-1, c) ∉ cells` | `(r, c) → (r, c+1)` |
| right | `(r, c+1) ∉ cells` | `(r, c+1) → (r+1, c+1)` |
| bottom | `(r+1, c) ∉ cells` | `(r+1, c) → (r+1, c+1)` |
| left | `(r, c-1) ∉ cells` | `(r, c) → (r+1, c)` |

⭐ **THE EMITTER TAKES ONLY THE CELL SET — NO `GridConfig`, AND THAT IS NOT AN OVERSIGHT.**
A cell on the grid boundary has an out-of-grid neighbour, which is simply absent from the
set, so the boundary edge emits from the *same* test that handles a neighbouring cage.
Geometry is needed to **paint** the result, never to **derive** it. Do not "fix" the
signature by passing a config it does not use.

**Iterate a row-then-column-sorted copy of the cells**, so output order is stable
regardless of how the caller's set is ordered. `Cage.cells` is already in that order (see
§1.6), but the emitter must not depend on its caller having used a `Cage`.

### 1.3 Validity — a THREE-predicate check that ASSERTS

Run **per cage**, on that cage's complete emitted perimeter:

1. **Closure** — no lattice point has **odd** degree.
2. **No hole** — the edge set is **one** connected component (loop count `== 1`).
3. **No pinch** — no lattice point has degree **4**.

⛔ **ALL THREE ARE REQUIRED, AND THE SPIKE PROVED IT BY EXHIBITING A SHAPE THAT EACH PAIR
LETS THROUGH:**

- An **8-cell ring** (a cage with a hole): every vertex is degree 2 and the perimeter is
  closed — **and it is TWO loops**, outer rim plus the hole's rim. Predicates 1 and 3 pass
  it; only the **loop count** catches it.
- **Two diagonally-touching cells** (disconnected): closed, and the **loop count says 1 —
  wrongly**, because the two squares meet at a single lattice point so the edge graph is
  vertex-connected there. Predicates 1 and 2 pass it; only the **pinch** test catches it.

**Each of those shapes is caught by exactly the predicate the other one passes.** Dropping
any predicate leaves a real malformed shape undetected.

⛔ **ON VIOLATION, THROW. DO NOT ATTEMPT TO RENDER.** A malformed cage produces a leaking
border — ink that starts and stops mid-side — which reads as a rendering glitch rather
than as the data defect it is. **This is the project's drift-tripwire idiom applied to
geometry**, the same shape as PG4's check 4: the property is guaranteed *elsewhere*, so
the check exists to fire loudly if that elsewhere ever changes.

⚠️ **WHY A TRIPWIRE AND NOT A CONTRACT: THE GUARANTEE LIVES IN THE PARTITIONER, NOT IN THE
TYPE.** Read from `engine/lib/src/cage_partitioner.dart`:

- **Growth** — `_frontier` only returns cells from `_neighbours(config, cell)` for cells
  already in the cage, and `_neighbours` is strictly N/E/S/W. **There is no code path that
  adds a diagonal cell**; diagonal-only adjacency is unrepresentable, not rejected.
- **Absorption** — `_absorbSingletons` finds its host by walking the singleton's own
  `_neighbours`, and its doc comment says so explicitly, citing invariant #7: *"the
  singleton is orthogonally adjacent to a cell OF THE HOST … so the merged blob is
  connected … this is the only step that could have broken that."*
- **Holes are impossible by SIZE.** The smallest orthogonally-connected set enclosing an
  interior cell is the **full 8-cell ring** (a 4-cell "plus ring" is not orthogonally
  connected — its cells are pairwise diagonal). Max cage size is **5 at 9×9** and **4 at
  6×6** (`CageSizeProfile.maxSize == weights.length`). **8 > 5.**

⛔ **BUT `Cage`'s CONSTRUCTOR NEVER CHECKS CONNECTIVITY.** It validates cell count ≤
`config.size`, in-bounds, no repeated cell, and sum range — nothing else. `Cage(config,
[(0,0),(1,1)], n)` is a legal `Cage`, and an 8-cell ring is legal at 9×9 (8 ≤ 9). **A
renderer handed a `Cage` therefore has a strictly weaker contract than a renderer handed
a cage the partitioner made.** Pool puzzles come from the partitioner, so this is latent
rather than live — which is exactly what a tripwire is for.

**Measured basis:** over **2,861 real `CagePartitioner` cages** (easy/medium/hard × 40
seeds, 9×9; size histogram `{1:3, 2:900, 3:1041, 4:682, 5:235}`), **2,861/2,861 were a
single closed outline with zero pinch vertices.**

### 1.4 Dedupe, then merge — the order is load-bearing

**Pipeline, in this order, and the order is part of the spec:**

```
emit every cage's perimeter
  → validate PER CAGE (assert; throws)
  → DROP edges lying on the GRID BOUNDARY
  → dedupe coincident unit edges GLOBALLY
  → merge collinear end-to-end edges into maximal straight runs
  → paint
```

⛔ **VALIDATE BEFORE ANYTHING ELSE.** Validation is a per-cage property of that cage's
*complete* outline. Both later steps destroy that completeness — dedupe deletes shared
edges, and the boundary drop deletes outer edges — so a cage reaching predicate 1 or 2
after either would fail on correct data.

⛔ **DROP THE GRID-BOUNDARY EDGES (resolution #5).** An edge lying on lattice row `0` or
`n`, or lattice column `0` or `n`, is **discarded and never painted.** Phase 2's outer
border already delimits those cells, so the cage run would be a second stroke on the same
pixels — **and the two disagree at the four board corners**, because phase 2's border is a
**rounded** rect (radius 8) while a cage run is square. Dropping sidesteps the mismatch
instead of clipping or insetting around it. Visible in the spike's `real_partition.svg`,
where cage dashes run along the black outer border.

⚠️ **THE CONSEQUENCE IS DELIBERATE AND SHOULD NOT READ AS A BUG: a cage touching the grid
edge has an OPEN outline on that side**, closed visually by the board border rather than by
its own ink. **This is exactly why the drop happens AFTER validation** — the closure
predicate is asserted on the true perimeter, so the geometry is proven closed before the
renderer is allowed to leave a side to the board border.

⛔ **DEDUPE BEFORE MERGE.** Two adjacent cages each emit the border between them, so a
shared side arrives **twice**. Merging first would run the interval arithmetic over
duplicated unit edges and double-count every shared run. Dedupe is on the **canonical**
form of a unit edge (endpoints ordered row-then-col) so that an edge emitted as `top` by
one cage and as `bottom` by its neighbour compares equal.

**Run-merge** groups horizontal edges by lattice row and vertical edges by lattice column,
sorts each group, and joins intervals that meet end-to-end.

⚠️ **WHY MERGE AT ALL — IT IS NOT A MICRO-OPTIMISATION.** A dash pattern restarts at the
beginning of every stroke, so N unit edges along one side give N independent dash
sequences and the dashes visibly **re-phase at every cell boundary**. Merging makes one
dash run flow along the whole side. Measured: **L-tromino 8 → 6 runs, T-tetromino 10 → 8,
U-pentomino 12 → 8, whole corpus 22,978 → 15,184 (−33.9%)**. ⚠️ **It is not a guarantee
per shape — a plus-pentomino is 12 → 12**, because every side of a plus is a single unit
edge and there is nothing to join.

⛔ **EVERY NUMBER IN THIS SECTION WAS MEASURED WITHOUT THE BOUNDARY DROP, WHICH DID NOT
EXIST WHEN THE SPIKE RAN — AND SEVERAL OF THOSE SHAPES SIT ON THE BOUNDARY.** The spike
placed its fixtures at the origin, so the domino, the L and the T all touch row 0. The drop
only ever **removes** edges, so it can only lower both sides of each figure; it cannot
invalidate the conclusion that merging reduces edge count, and the corpus percentage is a
floor rather than an estimate. ⚠️ **But the exact counts are only reproducible on a shape
placed AWAY from the boundary** — which §6.4 has to account for, or its expectations will
be wrong for a reason that looks like a merge bug.

### 1.5 What the board holds, and when it is computed

⭐ **CAGES ARE IMMUTABLE FOR THE LIFE OF A GAME.** They come from the served
`KillerPuzzle` and no gameplay action changes them. So:

- **The base outline — emit, validate, drop-boundary, dedupe, merge — is computed ONCE per
  puzzle**, not per paint, and handed to the painter as a finished list of runs. It changes
  only when the puzzle does.
- **The two OVERLAY outlines are computed PER PAINT**, each from a single cage: the
  **selected** cage (tracks `selected`) and any **sum-conflicting** cage (tracks the board).
  A cage is at most 5 cells / ~20 edges, so both are cheap.

⚠️ **AN OVERLAY OUTLINE RUNS THE SAME PIPELINE MINUS THE DEDUPE STEP.** It is emitted,
boundary-dropped and merged for that one cage alone — **deliberately not deduped against
its neighbours**, because an overlay's whole job is to overdraw the shared edges the base
layer collapsed. See §3 and §5.1.

### 1.6 The label cell

**`cage.cells.first`.**

⭐ **IT IS FREE FROM THE TYPE, AND THAT MATTERS MORE THAN THE SAVING.** `Cage`'s
constructor sorts cells row-then-column and stores them `List.unmodifiable`, so
`cells.first` **is** the min-row, then-min-col cell. No scan — and, more importantly, **no
second definition of the convention** that could drift from the one the engine already
commits to.

⭐ **THE LABEL CORNER IS ALWAYS A PERIMETER CORNER, AND THIS IS PROVABLE RATHER THAN
OBSERVED:**

- `cells.first` has the **minimum row** `r` over the whole cage, so no cage cell has row
  `r-1`; therefore `(r-1, c) ∉ cells` and **the top edge always emits**.
- `cells.first` has the **minimum col** `c` *within row r*, so `(r, c-1) ∉ cells` and
  **the left edge always emits**.

Both hold for **any** cell set, connected or not. The spike confirmed 7/7 on its shapes,
but the proof is the reason, not the sample.

⛔ **SO THE BORDER STROKE AND THE LABEL CONTEND FOR THE SAME CORNER BY CONSTRUCTION — the
collision is guaranteed, not incidental**, and two perimeter strokes meet there at exactly
90°. §2's reservation is what resolves it.

⭐ **SUMS ARE AT MOST TWO GLYPHS ON BOTH GEOMETRIES** — verified against `Cage.maxSumFor`:
**9×9 max 35** (5 cells: 9+8+7+6+5), **6×6 max 18** (4 cells: 6+5+4+3). The reserved corner
can be sized to exactly two digits and never to an open-ended string.

---

## 2 — Cell space: a uniform reserved corner

### 2.1 The decision, and what it buys

**Reserve a small, UNIFORM top-left corner in EVERY cell for the sum label.** Not an
overlay with a special case for label cells; not a shrink-one-note scheme.

⭐ **UNIFORMITY IS THE WHOLE POINT: every cell has identical geometry, so there is NO
special-case "label cell" branch in the paint code and NO conditional note arithmetic.**
The alternative — inset only the ~26% of cells that carry a label — makes note layout
depend on cage membership, which is the kind of conditional geometry that produces one
cell that looks subtly wrong on one puzzle and cannot be reproduced.

⚠️ **THE ACCEPTED COST, STATED SO IT IS NOT REDISCOVERED: about 74% of cells reserve space
that stays empty.** Mean cage size over the measured corpus is **3.79 cells**, so one cell
in 3.79 carries a label. That is the price of uniformity and it was paid deliberately.

### 2.2 The geometry

Define, per cell:

```
inset       = cs * kLabelInsetRatio
contentRect = Rect.fromLTWH(col*cs + inset, row*cs + inset, cs - inset, cs - inset)
contentSide = cs - inset
```

The reserved region is the L-shaped band above and left of `contentRect`; the label sits
in the `inset × inset` square at the cell's top-left.

⭐ **THE INVARIANT THE INSET BUYS: `contentRect` NEVER INTERSECTS THE LABEL CORNER.** Digits
and notes cannot collide with a sum, in any cell, without any code asking whether this
cell has a label.

### 2.3 What changes in the existing draw code

Both routines currently derive everything from the **full cell**. Every occurrence
re-bases to `contentSide`, and positions re-base to `contentRect`'s origin:

| | today (full cell) | with reservation |
|---|---|---|
| value font | `cs * 0.62` | `contentSide * 0.62` |
| value origin | centred in `_cellRect` | centred in `contentRect` |
| note sub-cell | `cs / boxCols` × `cs / boxRows` | `contentSide / boxCols` × `contentSide / boxRows` |
| note font | `cs * 0.22` | `contentSide * 0.22` |
| note origin | `c*cs + noteCol*noteW + …` | `contentRect.left + noteCol*noteW + …` |
| sum label | *(did not exist)* | in the `inset` square, from `contentRect`'s top-left corner outward |

The note **index** arithmetic is unchanged — digit `d` still sits at
`((d-1) ~/ boxCols, (d-1) % boxCols)`, which is what keeps 6×6's 3×2 note grid working
without a special case.

### 2.4 The starting value, and why the doc does not settle it

**Start at `kLabelInsetRatio = 0.26`**, derived rather than picked: a two-glyph label needs
roughly `1.1 × fontSize` of width, and a label font of about `0.9 × inset` keeps two digits
inside the corner, which puts the label at ≈ `0.23 × cs` — a shade larger than a pencil
mark (`0.22 × cs`), which is the right relative weight since a sum outranks a note.

⚠️ **BUT THE COST IS REAL AND MUST BE LOOKED AT, NOT CALCULATED AWAY.** At a 360 pt board
(9×9, `cs = 40`): inset ≈ 10.4 pt, `contentSide` ≈ 29.6 pt, so the **entered digit drops
from 24.8 pt to 18.3 pt (−26%)** and a **pencil mark from 8.8 pt to 6.5 pt**. That is
precisely the cramping invariant #7 predicts, arriving as arithmetic.

⛔ **THIS RATIO IS SETTLED ON DEVICE, NOT IN THIS DOC.** Invariant #7 requires the
prototype on **the smallest target screen** (iPhone SE) with **a 5-cell cage that spans
boxes**. The doc fixes the *mechanism*; 0.26 is the starting point that mechanism is first
measured at.

---

## 3 — Paint phases

**The painter stays ONE `CustomPainter` with one `paint()`.** Splendid's structure is three
numbered phases; this adds one and extends another.

| # | phase | contents |
|---|---|---|
| 1 | cell backgrounds | **UNCHANGED.** Selection zone / same-number / selected-cell fills, still one fill per cell via the existing if/else-if. |
| 2 | grid lines | **UNCHANGED.** Thin cell lines, thick box lines, the rounded outer border. |
| **2.5** | **cage borders** *(new)* | three sub-layers, painted in order: **base** deduped+merged runs → **selected** cage overlay → **sum-conflicting** cage overlay. |
| 3 | cell content | values, notes, **and sum labels**. |

⭐ **WHY 2.5 SITS EXACTLY THERE.** Above phase 2 so a cage border **out-ranks the thin grid
lines it crosses** — a cage side that runs along an interior cell line must read as cage
ink, not as a grid line. Below phase 3 so **digits and notes stay on top** and a border can
never occlude a value.

⭐ **THE THREE SUB-LAYERS, AND WHY OVERLAYS RATHER THAN A RECOLOURED BASE (resolution #1).**
The base layer is deduped, so a shared side between two cages exists as **one** stroke owned
by neither. Recolouring it in place would need an owner. Instead each overlay is **its own
pass over the base**, emitted from one cage and not deduped (§1.5), so it simply overdraws
whatever the base put there.

⚠️ **THE VISIBLE CONSEQUENCE IS ACCEPTED, NOT A BUG: the neighbour's shared side changes
colour too.** When cage A is selected, the A|B border is painted in A's highlight ink, so
part of B's outline looks highlighted. **This is correct** — the player tapped into A, only
one cage is ever selected, and the alternative (leaving the shared side in base ink) puts a
dull gap in the outline of the cage they are actually working in, which reads as broken.

⛔ **CONFLICT PAINTS LAST, ABOVE SELECTION, AND THE ORDER IS THE SPEC.** A cage that is both
selected and sum-conflicting reads **red**. Selection is orientation — where the player is,
already carried by phase 1's fill — while conflict is information they need in order to act.
Losing a conflict under a selection highlight would hide the more important of the two.

**Within phase 3**, values/notes and labels **cannot overlap** (§2.2), so their relative
order is free; **specify labels last** so the rule is stated rather than incidental.

---

## 4 — `_GridColors` extension

**Four** new fields, in all **three** factories:

| field | role |
|---|---|
| `cageBorder` | the resting dashed outline |
| `cageBorderSelected` | the selected cage's brightened/thickened outline |
| `cageBorderConflict` | the sum-conflicting cage's outline (§5.2 channel B) |
| `cageSumText` | the sum label glyph |

⚠️ **`cageBorderConflict` IS A CONSEQUENCE OF RESOLUTIONS #2 AND #3, NOT AN INDEPENDENT
CHOICE.** Moving sum conflicts into the border channel means the border needs a third
state, and it cannot reuse `conflictText` — that is a *glyph* colour tuned for a digit on a
cell fill, while this is a *stroke* over grid lines and possibly a photo.

⛔ **AND THE MATCHING ADDITIONS TO THE HAND-WRITTEN `==` AND `hashCode` — THIS IS THE PART
THAT FAILS SILENTLY.** `_GridColors` has value equality written out field by field
*specifically* so `shouldRepaint` can compare it. A new field added to the class but not to
`==` means **a colour change stops triggering a repaint**: switch theme or wallpaper and
the cage ink keeps its old colour until something else happens to dirty the painter. The
class goes from 9 fields to 13, and **all three members must move together** (the field
list, `==`, and `hashCode`).

**Proposed values, to be verified not adopted:**

| | light | dark | wallpaper |
|---|---|---|---|
| `cageBorder` | `#5A6478` | `#7A88A8` | `#E6E9F2` |
| `cageBorderSelected` | `#1A6FC4` (primary) | `#4A9FE4` | `#6FB1FF` |
| `cageBorderConflict` | `#D32F2F` | `#EF5350` | `#FF6B6B` |
| `cageSumText` | `#1A1A2E` | `#E4E8F5` | `#FFFFFF` |

⚠️ The conflict row starts from the existing `conflictText` values in light and dark, and
lightens for wallpaper for the same reason the border does — **but a stroke and a glyph are
not interchangeable ink**, so this row inherits the verification obligation below rather
than the tuning already done for digits.

⚠️ **THE WALLPAPER ROW FOLLOWS AN ESTABLISHED PRECEDENT AND AN OPEN GAP.** `_GridColors
.wallpaper()` differs from `.dark()` in **only the two line colours**, because dark-toned
lines vanish against a busy photo — cage ink has exactly that problem, hence the near-white
border. ⛔ **But `CLAUDE.md` already records that cage outlines and sum labels are two ink
classes Splendid never measured.** Splendid's wallpaper set was contrast-checked per cell
against *entered digits*; these four need the same treatment before any wallpaper ships.

---

## 5 — Selection, conflict, and repaint

### 5.1 Selection: fill and stroke are different channels

**Classic row/column/box keeps the FILL. The cage speaks through its BORDER.** On
selection, the selected cell's cage outline brightens and thickens; **it adds no competing
zone fill.**

⭐ **THIS IS WHY PHASE 1 IS UNCHANGED.** Phase 1 gives each cell exactly one colour through
an if/else-if chain, so a cage-zone fill would have to be *ordered against* row/col/box
rather than layered over it — forcing an answer to "which wins when a cell is both in the
selected cage and the selected row". Putting the cage in the stroke channel makes the
question not arise.

⭐ **AND THE CHANNEL SPLIT NOW CARRIES MORE THAN SELECTION — IT IS THE ORGANISING RULE FOR
CONFLICT TOO (resolutions #2, #3).** Read §5.2 with this in mind:

| level of the fact | channel |
|---|---|
| **cell-level** — this digit repeats another | the **digit** reddens |
| **cage-level** — this cage's total is wrong | the **border** reddens |

**A cage-level fact has no single guilty cell**, so it is expressed by the ink that belongs
to the cage rather than by picking a digit to blame.

**Mechanically, the selected-cage outline is its own pass over the deduped base layer**
(§3, phase 2.5) — resolution #1 — which is also what the conflict outline does.

### 5.2 Conflict: cage-aware, cheap only, and in TWO channels

**Conflict is driven by `KillerPuzzle.unitPeersOf` plus a cage-sum tally, and it surfaces
in two different inks depending on whether the fact is about a cell or about a cage.**

⛔ **NOT `Board.isValidPlacement`, AND THIS IS THE TRAP THE CONTAINMENT SEAM EXISTS FOR.**
That call is the **classic** peer check — row/column/box only, cage-blind — and
`CLAUDE.md`'s containment seam 4 confines `Board.peersOf` / `Board.isValidPlacement` to
`board.dart` and `solved_grid_builder.dart`. The current `_drawValue` calls it. **Porting
that line verbatim puts a cage-blind check on a Killer board**, where it compiles, renders,
and quietly ignores every cage — the same failure shape invariant #1 exists to prevent, one
layer up.

**THE CHEAP CONFLICT SET — a rule violation, visible without deduction:**

**Channel A — reddens the DIGIT (cell-level):**

- **(a) Repeat within a unit.** `unitPeersOf(r,c)` returns row ∪ column ∪ box ∪ cage mates
  in one call, so a single membership sweep covers **all four unit kinds**.
  ⭐ **CAGE REPEATS *ADD* TO THE CLASSIC THREE — THEY DO NOT REPLACE THEM (resolution #6).**
  Red still fires on a row, column or box duplicate exactly as it does today; the cage is a
  fourth surface, which is precisely what `unitPeersOf` returns and why it is the right
  call. **A reading in which only cage repeats redden would silently drop the classic three
  and regress player-facing behaviour with no reason; it is not what is specced.**

**Channel B — reddens the cage BORDER (cage-level), no single cell (resolutions #2, #3):**

- **(b) Running total exceeds the target.** The cage's placed digits already total more
  than its label.
- **(c) A COMPLETE cage whose total ≠ its target — over OR under.**

⭐ **(b) AND (c) ARE ONE RULE, NOT TWO, AND STATING THEM AS ONE IS THE POINT.** The test is
*"the cage's total is now provably wrong"*, which is true when a partial cage has already
overshot **and** when a full cage lands anywhere but on its label. Both are **facts, not
deductions**: every relevant cell is filled, or the target is already passed, and the
player can read the violation straight off the board without solving anything.

⛔ **SUM-UNREACHABLE STAYS OUT, AND (c) DOES NOT WEAKEN THAT LINE.** *"These remaining
empty cells cannot reach the target"* is a **deduction** — it requires reasoning about
digits not yet placed — so marking it red does the puzzle's work for the player and hands
out a free solver. **The dividing line is FACT vs DEDUCTION, and it is the same line before
and after resolution #3:** a complete cage with a wrong total is arithmetic on what is
visibly there; an incomplete cage that cannot reach its target is arithmetic on what is
not. **Recorded as a possible future optional "assist" setting, explicitly NOT v1.** Do not
build toward it.

⚠️ **CHANNEL B IS WHY `cageBorderConflict` EXISTS** (§4) and why phase 2.5 has a third
sub-layer painted above selection (§3).

### 5.3 The mistake/conflict split is preserved exactly

| | test | drives |
|---|---|---|
| **MISTAKE** | `solution.valueAt(r,c) != digit` | the mistake counter and the loss condition |
| **CONFLICT — cell-level** | §5.2 (a), repeat within row / column / box / cage | the **red digit** and the shake |
| **CONFLICT — cage-level** | §5.2 (b) or (c), the cage's total is provably wrong | the **red cage BORDER** — no digit reddens, no shake |

**They genuinely diverge** — a digit can be wrong without being red, and a correct digit can
turn red against a wrong one placed earlier. **Givens are never marked red**, unchanged: if
a given participates in a cage repeat, the non-given partner reddens and the given does not.

⚠️ **A CAGE-LEVEL CONFLICT REDDENS NO DIGIT AND FIRES NO SHAKE.** The shake is a
cell-anchored animation (`_shakingCell` plus an x-offset in `_drawValue`), and a cage
overshoot has no cell to anchor it to — the same reason the border owns the ink. **Do not
"complete" the feedback by shaking the last-placed cell**: that would re-introduce exactly
the blame-a-single-digit semantics resolution #2 rejected.

⛔ **THIS IS LOAD-BEARING USER-FACING COPY.** `rules_screen.dart`'s header records that its
"why is my digit red" text was checked against source and must not be tidied without
re-reading it. Killer's copy needs **two** edits, and the second has no Splendid analogue
at all:

1. **The existing sentence widens by one word** — *"repeats another digit in the same row,
   column, or box"* → *"…row, column, box, **or cage**"*.
2. **A NEW sentence for the cage-sum case, describing the BORDER and not a digit** —
   covering both that a cage whose digits already total more than its label turns red, and
   that a **full** cage whose digits do not total its label turns red **whether the total is
   over or under**. ⚠️ **It must not promise more than §5.2 delivers:** the app does *not*
   flag a cage that merely can no longer reach its target, and copy implying otherwise would
   be a promise the code deliberately does not keep — the failure mode `rules_screen.dart`'s
   header exists to prevent.

### 5.4 Repaint

⭐ **THE DESIGN ADDS NO NEW STORED BOARD STATE, WHICH IS THE CHEAPEST ANSWER TO THIS
QUESTION — AND THAT STILL HOLDS AFTER RESOLUTIONS #2 AND #3.** Cage conflicts are **derived
inside `paint()`**, from the board and the cages, exactly as `_drawValue` derives conflict
today. The base outline is derived once per puzzle (§1.5) from immutable data. **So
`boardVersion` already covers everything**, and no new `shouldRepaint` field is required
beyond `colors` growing (§4).

⛔ **SPECIFICALLY: BORDER-RED NEEDS NO FLAG OF ITS OWN, AND ADDING ONE WOULD BE A
REGRESSION.** Moving sum conflicts into the border channel looks like it introduces cage
state — a "this cage is in conflict" bit — but it does not. The per-cage running total is
**recomputed from the board each paint**, so the red border is a pure function of
`(board, cages)` and the existing `boardVersion` bump on every mutation already dirties it.
**A stored conflict flag would be new mutable state that has to be invalidated on EVERY path
that mutates the board** — the exact shape of the staleness `boardVersion` exists to make
impossible. ⛔ **AND THE ARGUMENT DELIBERATELY DOES NOT ENUMERATE THOSE PATHS, BECAUSE THE
ENUMERATION IS WHAT ROTS.** `boardVersion` is bumped inside every mutating `setState` **by
construction**, so a derived value is covered by the idiom rather than by a checklist — and
the SET is open, growing with the surfaces that own each path (hint with G4, restore with
persistence, reset with Settings). An earlier draft named "six mutation paths (digit, erase,
undo, redo, hint, restore)" and **omitted reset, which is a real board mutation** — no integer
was correct for both codebases at once (Splendid has seven, Killer at G3 has four), which is
why the count is gone rather than corrected. See `GAME_SCREEN_DESIGN.md` §2.1. This mirrors
`_exhaustedDigits()`, which Splendid
recomputes every build for the same stated reason rather than caching it.

⚠️ **Compute the per-cage tally ONCE per paint, into a paint-local map keyed by cage** —
not per cell inside the value-drawing loop, which would be O(cells × cage size) per frame.
Phase 2.5 (border conflicts) and phase 3 (digit conflicts) both read it, so it is built
before 2.5 and shared, not built twice.

⛔ **THE RULE IF THAT EVER CHANGES, STATED NOW BECAUSE THE FAILURE IS SILENT:** any
cage-derived state the board *stores* and *mutates in place* inherits the `boardVersion`
idiom exactly. `Board` is mutable and mutated in place, so `old.puzzle != puzzle` can never
fire — the reference is identical across a move — and `_boardVersion` is a monotonic `int`
bumped inside every mutating `setState`. **A new mutable cage structure that does not bump
it produces a silently stale board, not a crash.** The same applies to any mutable
collection (Splendid's `notes` is covered this way, not by its own field).

---

## 6 — Test plan

Written as a plan, not as code. **Everything in §6.1–§6.4 is pure geometry over the real
`Cage` type and needs no Flutter**, so it belongs in the engine-style headless suite;
§6.5–§6.9 are app-side.

**§6.1 Perimeter emission.** The spike's shapes, with their measured edge counts: domino 6,
L-tromino 8, T-tetromino 10, S-tetromino 10, plus-pentomino 12, U-pentomino (concave notch)
12, boundary-hugging L at the grid corner 8. A boundary-hugging case is **not optional** —
it is the one that proves an out-of-grid neighbour emits an edge.

**§6.2 The three predicates, each proved NECESSARY by the shape the other two admit.**
⛔ **A test that only checks the three predicates pass on good shapes is worthless here** —
it would pass with any predicate deleted. Required: the **8-cell ring** (closure ✅, pinch ✅,
**loop count catches it**) and the **diagonal pair** (closure ✅, loop count ✅ — *wrongly* —
**pinch catches it**). Plus a hand-broken edge list (drop one edge) to prove the closure
predicate fires at all.

**§6.3 Dedupe.** Two adjacent cages sharing a multi-cell border: the shared unit edges
appear **once** after dedupe, and the canonical form makes one cage's `top` equal its
neighbour's `bottom`.

**§6.4 Merge, the BOUNDARY DROP, and the ORDER.** Before/after counts on L (8 → 6) and T
(10 → 8); the **plus-pentomino no-merge case (12 → 12)**, which pins that merging is not
assumed to reduce. ⛔ **PLACE THESE SHAPES AWAY FROM THE GRID BOUNDARY.** The quoted counts
come from the spike, which ran before the boundary drop existed and placed its fixtures at
the origin (§1.4) — a merge test at row 0 will see fewer edges for a reason that looks
exactly like a merge bug. **Boundary drop:** a cage in the grid corner loses exactly its edges on
lattice row/column `0` and `n` and keeps the rest — and, paired with §6.2, **a cage that
validates as closed BEFORE the drop and is deliberately open after it**, which is what pins
the ordering that makes the drop safe. ⛔ **And two order tests, because the pipeline order
is a spec clause:** merge-before-dedupe yields a different, wrong count; drop-before-validate
makes a boundary-touching cage fail the closure predicate.

**§6.5 Label and cell space.** `labelCell == cage.cells.first` across the shape set; the
always-a-perimeter-corner property (top edge and left edge both emitted) on every shape,
including one whose first cell is *not* at the cage's leftmost column (the plus and S
shapes both qualify); and that `contentRect` never intersects the label corner, at both
geometries.

**§6.6 Cage-aware conflict — and the assertions must name the CHANNEL, not just "red".**

*Channel A, the digit reddens:* repeat-within-cage fires; **a row/column/box repeat still
fires** (resolution #6 — the `unitPeersOf` union must not have *lost* the classic cases,
and this is the test that would catch the narrow reading); a given never reddens.

*Channel B, the BORDER reddens and NO cell does:* running-total-exceeded fires; **a complete
cage totalling MORE than its target fires**; **a complete cage totalling LESS than its
target fires** — over and under are separate cases and both are required, since an
implementation testing only `total > target` passes the first and fails the second.
⛔ **Each of these must assert BOTH halves: the border is in the conflict ink AND no digit
in that cage reddened.** A test that only checks "something went red" passes an
implementation that reddened the last-placed digit instead, which is exactly the semantics
resolution #2 rejected.

*Still out:* **sum-unreachable does NOT fire** — a partial cage that can no longer reach its
target leaves both channels untouched.

*The split:* a cell that is a **mistake but not a conflict**, and a cell that is a
**conflict but not a mistake**. Plus a **cage-level conflict that moves no mistake counter
and fires no shake** (§5.3).

**§6.7 Verify by absence — the containment check.** The board render path must not
reference `Board.isValidPlacement` or `Board.peersOf`. Greppable, in the standing idiom:

```
grep -rn "isValidPlacement\|peersOf" app/lib | grep -v unitPeersOf
```

**§6.8 Colours.** That `==`/`hashCode` cover **all four** new fields — for each in turn,
construct two `_GridColors` differing **only** in that field and assert they compare
unequal. ⛔ **Per field, not one representative:** a single `cageBorder` case passes while
`cageBorderConflict` is missing from `==`, which is the field most likely to be forgotten
because it was added last. ⚠️ **This test is the only thing standing between a forgotten
`==` line and cage ink that stops repainting on a theme change**, which is invisible in
every other test.

**§6.9 Paint-layer order.** That phase 2.5's sub-layers paint base → selected → conflict,
so a cage that is **both selected and sum-conflicting reads CONFLICT ink** (§3). Cheap to
assert at the run-building level rather than by reading pixels: the conflict overlay is
last in the emitted draw list.

---

## 7 — Forced sub-choices, and how each was resolved

**Each of these is a place where a settled decision, taken to its precise form, forced a
question the decisions did not answer. All six are now resolved and folded into the body.**

⭐ **THE SECTION IS KEPT RATHER THAN DELETED, DELIBERATELY.** Once a resolution is folded
in, the body reads as though it were always obvious — and the next reader cannot tell a
considered call from an unexamined default. **This section is the record that each was
neither.** It is the same replace-not-delete discipline the rest of the repo runs on.

1. ✅ **RESOLVED — shared edge under selection: OVERLAY PASS, and the neighbour's side
   changing colour is CORRECT.** Dedupe collapses the border between two cages to one
   stroke owned by neither, so the selected outline is painted as **its own pass over the
   deduped base** (§3, phase 2.5; §1.5's overlay rule; §5.1). The alternative — leaving the
   shared side in base ink — puts a dull gap in the outline of the cage the player is
   working in, which reads as broken. **Folded into §1.5, §3, §5.1.**

2. ✅ **RESOLVED — sum-exceeded reddens the CAGE BORDER, no single cell.** An overshoot is a
   **cage-level fact and no one digit's fault**, so blaming a cell (any filled one, or the
   most recent) would be arbitrary. Border-red also preserves §5.1's channel split:
   **cell-level conflicts redden the digit, cage-level conflicts redden the border.**
   **Folded into §5.1, §5.2 (channel B), §5.3, and it is why `cageBorderConflict` exists
   in §4.**

3. ✅ **RESOLVED — a COMPLETE cage whose total ≠ its target reddens its border, OVER or
   UNDER, and it UNIFIES with #2 rather than sitting beside it.** The single rule is *"the
   cage's total is now provably wrong"*. The dividing line is unchanged and is **FACT vs
   DEDUCTION**: a full cage with a wrong total is arithmetic on what is visibly there,
   while an incomplete cage that can no longer reach its target is arithmetic on what is
   not — so **sum-unreachable stays out**. **Folded into §5.2.**

4. ⏸ **DELIBERATELY DEFERRED — value font RATIO vs SIZE, settled on device, not on paper.**
   `0.62` was tuned against the full cell; re-basing to `contentSide` preserves the ratio
   and **shrinks the digit 26%** (§2.4). The doc specs the re-base and `kLabelInsetRatio =
   0.26` as the starting point. ⚠️ **This is a deferral with a named trigger, not an open
   question:** invariant #7's on-device prototype — smallest target screen, a 5-cell cage
   spanning boxes — is where both numbers are settled together, because they trade against
   each other and neither can be judged alone.

5. ✅ **RESOLVED — DROP the runs lying on the grid boundary.** The outer rounded rect
   already delimits those cells, so dropping removes the double stroke **and** sidesteps
   the square-vs-rounded corner disagreement, rather than clipping or insetting around it.
   ⚠️ **Its consequence is spec'd rather than left to be discovered: a boundary-touching
   cage has a visually open side**, and the drop therefore happens **after** validation so
   closure is still asserted on the true perimeter. **Folded into §1.4, §1.5, §6.4.**

6. ✅ **CONFIRMED — cage repeats ADD to the classic three; red covers all four unit kinds.**
   `unitPeersOf` returns row ∪ column ∪ box ∪ cage in one call, which is exactly this
   semantics. The narrow reading (only cage repeats redden) is rejected: it would drop the
   classic three with no stated reason and regress player-facing behaviour. **Rules copy:
   *"row, column, or box"* → *"…or cage"*.** **Folded into §5.2 channel A, §5.3, and §6.6
   carries the test that would catch the narrow reading.**

---

### 7.1 One NEW sub-choice, created by resolutions #2 and #3

⚠️ **DECIDED IN THIS PASS RATHER THAN BY CHAT, AND FLAGGED SO IT CAN BE OVERRIDDEN.** Moving
sum conflicts into the border channel gave phase 2.5 a **third** sub-layer, which forces an
order the resolutions above do not cover: **what does a cage that is BOTH selected AND
sum-conflicting look like?**

**Spec'd as: base → selected → conflict, so conflict paints last and such a cage reads
RED.** The reasoning is that selection is *orientation* — where the player is, already
carried by phase 1's fill — while conflict is *information they need in order to act*, so
losing the conflict under a selection highlight would hide the more important of the two.

**If chat prefers selection-wins, the change is one line of paint order in §3 and the
assertion in §6.9.** Nothing else in the doc depends on it.
