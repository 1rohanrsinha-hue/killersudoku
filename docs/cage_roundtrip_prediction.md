# Cage-Carrying Save Round-Trip — Prediction (pre-measurement, blind)

**Committed BEFORE commit 1 of the persistence rung, and before any round-trip test
exists.** This is the measurement that decides whether CLAUDE.md **invariant #5** —
*"Cage definitions serialize alongside grid state … a Killer save without its cages is
meaningless"* — actually holds through the app-layer save envelope, as opposed to holding
only inside `KillerPuzzle` where it is already type-enforced.

⚠️ **PROPORTIONALITY, STATED UP FRONT.** The other docs in this series
(`hard_yield_prediction.md`, `pg4_prediction.md`, `t_calibration_prediction.md`)
pre-register multi-hour runs over tens of thousands of records. This one pre-registers a
**unit test**. It runs under the same predict → measure → score discipline because the
thing it binds is an INVARIANT rather than a yield, and an invariant confirmed by a test
written after the code is a test written to pass. The bars are therefore stated now, while
no test exists to be shaped by them.

---

## What this measures

An in-memory save envelope → `jsonEncode`/`jsonDecode` → envelope, asserting the
reconstruction **element-wise** across every field the game screen owns, INCLUDING the
cages. Plus the negative half: a malformed cage block must be REJECTED, not silently
absorbed.

The envelope composes `KillerPuzzle.toJson()` with the play state that `_GameScreenState`
holds [prior: recon of `app/lib/screens/game_screen.dart`]. Both halves already exist
independently; nothing about their COMPOSITION has ever been exercised.

---

## The priors, and why they make this a prediction rather than a lookup

1. **`KillerPuzzle` already serializes, at `schemaVersion = 1`** [prior:
   `engine/lib/src/killer_puzzle.dart` — `static const int schemaVersion = 1`, `toJson`
   emitting `'v'`, `'boxRows'`, `'boxCols'`, `'cells'`, `'solution'`, `'cages'`]. Cage
   entries serialize as `{'sum': int, 'cells': [[r,c], …]}`.

2. **`Board` deliberately has NO `toJson`** [prior: same file's class doc — *"a save
   without its cages is not expressible — CLAUDE.md invariant #5 enforced by the type
   system rather than by discipline"*]. So the envelope cannot express a cageless save even
   by accident. **This is the strongest prior here, and it is why R2 is predicted to hold
   rather than merely hoped to.**

3. ⭐ **`Cage`'s factory CANONICALIZES cell order** [prior: `engine/lib/src/cage.dart` —
   `final sorted = List<(int,int)>.of(cells)..sort(...)` row-major, then
   `List.unmodifiable(sorted)`]. Both the pre-save cage and the post-load cage pass through
   that same factory, so their `cells` lists are sorted identically. **Element-wise cage
   equality is therefore order-stable BY CONSTRUCTION, not by luck of iteration order.**

4. **`Cage`'s factory validates and THROWS** — empty, over-size, out-of-grid, repeated
   cell, and sum outside `minSumFor..maxSumFor` [prior: same file, five `FormatException`
   sites, with the stated reason: *"this same path builds cages from deserialized save
   data, and asserts are stripped in release AOT"*].

5. **Splendid's envelope is the shape precedent** — `PersistedGameState` at
   `_schemaVersion = 5`, whole-object `try/catch` returning `null` on any malformed field
   [prior: `sudoku-app/app/lib/persisted_game_state.dart`]. Killer's engine half throws
   instead. **The two error disciplines meet in this envelope, which is exactly the seam
   R3 is about.**

---

## THE PREDICTION

### Bar R1 — the play state round-trips element-wise  *(structural)*

`board`, `notes`, `undoStack`, `redoStack`, `paused`, `mistakeCount`, `hintsRemaining`
and `elapsedMs` all reconstruct equal to what went in.

- **Board:** equal cell-for-cell across all `size²` cells, not merely equal in length or
  in filled-count.
- **Notes:** equal as SETS per cell, over a fixture with at least one multi-digit note
  cell, at least one empty note cell, and at least one note on a cell that also has no
  value. ⚠️ A notes fixture that is uniformly empty would pass a broken serializer.
- **Both stacks:** equal in DEPTH and, at every level, equal in board and notes. ⚠️ **The
  stacks are the field most likely to be silently dropped**, because an empty-stack fixture
  round-trips through a serializer that omits them entirely. The fixture must have ≥2
  entries on EACH stack, with DIFFERENT contents per level, or the bar is not exercised.
- **Scalars:** `paused`, `mistakeCount`, `hintsRemaining`, `elapsedMs` equal exactly.
  `paused` must be fixtured **true** at least once — `false` is the default and would
  round-trip through a field that was never written.

**Predicted: HOLDS.** No mechanism in the composition can lose a field that is written and
read by name.

⚠️ **The honest risk, named in advance:** the likely failure here is not corruption but
OMISSION — a field present in the class and absent from `toJson`. That is a failure R1
catches only for the fields it names. **R1 is a claim about EIGHT named fields, and about
nothing else.**

### Bar R2 — the cages round-trip element-wise  *(⭐ LOAD-BEARING — this is invariant #5)*

Every cage reconstructs with its `sum` equal and its `cells` equal **in order and in
content**, and the cage COUNT is equal. Asserted per cage, never in aggregate — a total-sum
check or a count-only check would pass a partition that had lost a cell from one cage and
gained it in another.

**Predicted: HOLDS, and the mechanism is prior 3** — both sides are sorted row-major by
`Cage`'s factory, so the comparison cannot be defeated by iteration order.

⭐ **The fixture must include a cage that SPANS A BOX** and a cage of size ≥3, per invariant
#7's own prototype rule. A partition of only 1- and 2-cell within-box cages would exercise
neither the sort nor the geometry.

⛔ **This bar is what "a Killer save without its cages is meaningless" cashes out to. If R2
fails, the persistence rung does not ship** — it is not a tuning result, it is the
invariant.

### Bar R3 — malformed cage input is REJECTED, and by a named layer  *(⭐ LOAD-BEARING)*

Feeding a malformed cage block throws `FormatException`, and the save is not partially
applied. Predicted per malformation, WITH the layer that throws — because "it throws" is a
weaker claim than "it throws from where the validation lives":

| malformation | predicted thrower |
|---|---|
| `'cages'` not a list | `KillerPuzzle.fromJson` |
| a cage entry not a Map | `KillerPuzzle.fromJson` |
| a cell not a 2-element list | `KillerPuzzle.fromJson` |
| cage sum outside `minSumFor..maxSumFor` | **`Cage`'s factory** |
| cage repeats a cell | **`Cage`'s factory** |
| cell outside the grid | **`Cage`'s factory** |
| version ≠ `schemaVersion` | `KillerPuzzle.fromJson`'s version gate |

**Predicted: HOLDS, with the split above.** ⚠️ **The split is the interesting half of this
bar.** Predicting only "it throws" would be unfalsifiable in practice; predicting WHICH
layer throws can be wrong, and if it is wrong that tells us the validation is not where the
comments say it is.

⛔ **`FormatException` and NEVER an assert** — asserts are stripped in release AOT and a
corrupt save must fail loudly on a real device [prior: `cage.dart`'s own stated reason, and
CLAUDE.md's loader-fact 3 discipline].

### ⬜ NOT A BAR — what this measurement CANNOT establish

Stated in advance so a green run is not over-read, per the honest-scope discipline
`pg4_result.md` set:

- **It does not establish that resume WORKS.** A round-trip through memory is not a
  round-trip through `shared_preferences`, and not a restore into a live widget.
- **It does not establish the version-gate POLICY.** Whether the envelope discards or
  migrates an older save is a decision, not a measurement; this bar only pins that a
  mismatched version does not silently load.
- **It does not exercise the encode boundary.** If the test compares maps rather than
  round-tripping through `jsonEncode`/`jsonDecode`, a non-JSON-encodable value (a record, a
  `Set`, a `DateTime`) would pass here and throw on a device. ⛔ **The test MUST go through
  a real encode/decode**, and if it does not, R1 and R2 are weaker than they read.

---

## What each outcome BINDS  *(stated before the result, so the fork is not chosen post hoc)*

- **R1 + R2 + R3 all hold** → the envelope shape is settled and the remaining commits are
  wiring (repository, lifecycle, restore, entry point). No schema re-open.
- **R2 fails** → the composition is wrong and the schema re-opens BEFORE any wiring lands.
  Do not proceed to the repository commit on a failing R2.
- **R3 fails at the layer split only** (it throws, but not from the predicted layer) → the
  bar is scored FALSIFIED as written, the code is not necessarily wrong, and the comments
  claiming where validation lives get corrected. **Scored as written; no favourable
  re-reading.**

## What would falsify the thesis

The thesis is *"`KillerPuzzle`'s existing serialization is sufficient for the save envelope
and needs no schema change."* It is falsified by: R2 failing; or R3 revealing that a
malformed cage produces a USABLE puzzle; or the envelope needing a field `KillerPuzzle`
cannot express, forcing `schemaVersion` to 2. **A `schemaVersion` bump is the loud outcome
here, and it is worth naming now: it would mean the round-trip found something the type
system did not.**
