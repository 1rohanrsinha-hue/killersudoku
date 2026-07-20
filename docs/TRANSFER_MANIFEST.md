# TRANSFER_MANIFEST.md — Splendid engine → Killer engine

The file-by-file plan for building the Killer engine by copy-adapting Splendid's engine (`../sudoku-app/engine/`). This is the grounding for the engine-build Code prompts: for each source file, what mechanism applies, what changes, and what to **verify by absence** in review.

Read alongside `docs/SOLVER_DESIGN.md` (the solver design this implements) and `CLAUDE.md` (the correctness invariants, the reuse policy, the three copy mechanisms). Governs build-order steps 4 (engine).

**Reuse is copy-adapt into THIS repo — never a shared package Splendid depends on.** Each file below lands as its own reviewed commit in the planning→Code→review loop.

---

## The one structural finding that shapes everything

Splendid's engine has **no unit-list abstraction.** Two consequences drive this whole manifest:

1. **`board.dart` / `solver.dart` have no candidate model at all** — the solver is pure backtracking that *guesses* (tries digits, recurses), never *deduces*. `isValidPlacement` computes validity on demand by walking `peersOf`. So the candidate-propagation core that `SOLVER_DESIGN.md` is built on does **not** live in the solver to be inherited.

2. **The candidate model DOES live in `difficulty.dart`** — `_initCandidates` + `_place` are exactly the propagation core we want, and the five technique functions are exactly the grading ladder's control flow. **But each technique hand-rolls its own "for rows… for cols… for boxes…" sweep inline** (three copies per technique, five techniques). There is no `List<Unit>` to add a cage to.

**Therefore the single highest-value early task is extracting a unit abstraction** — `unitsOf(cell)` and `allUnits()` returning row/col/box **and cage** — and rewriting each technique to iterate it. This turns "add a fourth unit" from five separate inline edits (the classic copy-and-generalize trap CLAUDE.md warns about) into one list to extend. Do this refactor BEFORE porting the techniques, not during.

---

## Decision — candidate representation: keep `Set<int>`, not bitmasks (for now)

`SOLVER_DESIGN.md §1` proposed `int` bitmasks; Splendid's `difficulty.dart` uses `Set<int>` per cell. **DECISION: keep `Set<int>` for the first working engine.** It's proven, readable, and correct. Bitmasks are a perf optimization that matters only if generation-time grading becomes a bottleneck — and we'll have a real generated pool to measure against before committing to that rewrite. If profiling later demands it, the bitmask swap is a localized change to the candidate core, not a redesign. (Recorded here and in SOLVER_DESIGN.md's representation section as a deliberate deviation from the doc's first sketch.)

---

## Per-file plan

### `grid_config.dart` → copy-and-generalize (LOW risk)

Pure geometry, already parameterized 6×6/9×9. Cages are per-puzzle data, not geometry, so nothing existing changes.

**Add:** region-cell enumeration for the Rule of 45 — `cellsInRow(r)`, `cellsInCol(c)`, `cellsInBox(b)`, and a unified `regions()` (all rows + cols + boxes as cell lists). The Rule of 45 needs to ask "which cells make up this region" and "which cages fall inside it"; that starts with enumerating region cells from geometry.

**Verify by absence:** no hardcoded 9 or 81 introduced; every new helper derives from `size`/`boxRows`/`boxCols`.

---

### `board.dart` → copy-and-generalize + add cage model (MEDIUM risk)

The mutable board copies almost verbatim. Killer additions:

**Add a `Cage` type** — cells (list of (row,col)) + target sum. Immutable.
**Add cage storage + membership** — a puzzle carries `List<Cage>`; a `cageOf(row,col)` lookup. Whether cages live on `Board` or a wrapping `KillerPuzzle` type is an implementation call — but **cages must serialize alongside cell values** (CLAUDE.md invariant #5). A save without cages is meaningless.

**Deliberately do NOT** fold cage constraints into `Board.isValidPlacement` / `peersOf`. Keep classic peer logic pure (row/col/box). Cage-sum and cage-no-repeat constraints live at the solver/grader layer. Reason: `peersOf` is used by both classic validity and the candidate init; polluting it with cage logic couples concerns and makes the "verify uniqueness is Killer-aware" check harder to read.

**Verify by absence:** `peersOf` still returns only row/col/box peers; no cage logic leaked into it.

---

### `solver.dart` → copy-as-scaffold, make uniqueness Killer-aware (HIGH risk — the danger file)

This is a guessing solver with zero deduction. Two distinct uses split apart:

**`solve` + `_mostConstrained` (solved-grid generation)** — copies clean. Generating a full valid solved grid is identical to classic (step 1 of the Killer pipeline). No cage awareness needed here; a solved grid is just a filled Latin-square-plus-boxes.

**`countSolutions` + `_count` + `_isLegal` (uniqueness)** — copy the branch-and-count *skeleton* (propagate/guess/recurse/count, short-circuit at limit=2), but the validity test it uses MUST become Killer-aware: a placement is legal only if it violates neither peer constraints NOR cage constraints (cage sum not exceeded, no repeat within cage, cage still completable to its target). **This is CLAUDE.md invariant #1 and the single most important review point in the engine.**

**⚠️ THE TRAP:** a copied `countSolutions` that still calls the classic `_isLegal`/`isValidPlacement` looks finished, compiles, passes shallow tests, and reports false uniqueness — the exact "a classic solver gives false results" failure. 

**Verify by absence:** the Killer uniqueness path must NOT be reachable without cage constraints applied. Grep the uniqueness checker: it must consult cages. A `countSolutions` that never references a cage/sum is broken.

**Tests-first for this file:** write the uniqueness test cases BEFORE the port — known-unique Killer puzzles, known-multi-solution ones, and specifically puzzles that are classically-ambiguous but Killer-unique (a classic-propagator-in-disguise fails exactly these). That test is what converts "Code wrote something that runs" into "Code wrote the right thing."

---

### `difficulty.dart` → the richest file: generalize the core + techniques, write fresh the Killer rungs (HIGH value)

This file holds the grading solver. Three sub-tasks:

**(a) Candidate core — copy-and-generalize.** `_initCandidates` + `_place` become the shared candidate-propagation core (`SOLVER_DESIGN.md §1`). `_place` already does place-and-eliminate-from-peers; extend elimination to also shrink cage-combination possibilities (the cells↔combinations feedback loop, `SOLVER_DESIGN.md §1.3`).

**(b) The unit refactor — DO THIS FIRST (see structural finding above).** Extract `allUnits()` / `unitsOf()` returning row/col/box **and cage**. Rewrite `_nakedSingle`/`_hiddenSingle`/`_nakedPair`/`_hiddenPair`/`_pointingPair` to iterate the unit list instead of three inline sweeps each. After this, adding the cage as a constraint surface is one list entry, not five edits. These five techniques are the inherited rungs (2, 4, 6-partial).

**(c) Write fresh the Killer-native rungs** (`SOLVER_DESIGN.md §2`):
- **Rung 1 — cage combination math.** Compute surviving digit sets from cage size+sum+eliminated candidates (COMPUTED, never hardcoded — invariant #2). Derive the cage mask, eliminate. This is the entry point for a no-givens puzzle.
- **Rung 3 — Rule of 45, single region.** One innie/outie per region, using the region↔cage geometry from `grid_config`'s new region enumeration.
- **Rung 5 — multi-region innies/outies.** 45-rule over 2–3 combined regions.
- **Rungs 4/6 Killer extensions** — cage-line interactions (4), cage-aware chains (6); flesh out when built.

**(d) Tier mapping — rewrite to the tunable table.** Replace `_mapToTier`'s clue-count stall proxy with a rung→tier **table** (`SOLVER_DESIGN.md §5`), and grade by hardest-rung-reached only (invariant #3 — NOT clue count). The 6×6 Expert cap becomes a table entry (rungs 5–6 clamp to Hard). **Do NOT carry over the `clues <= 25 → Expert` proxy** — that's the Splendid deviation Killer explicitly departs from.

**Verify by absence:** no `sum → digits` lookup table anywhere (combinations computed); no clue-count in the tier decision (technique-based only); every technique iterates the unit list, no residual inline three-unit sweeps.

---

### `generator.dart` → split: solved-grid clean, hole-digging DELETED, cage-partition fresh (MEDIUM-HIGH)

**Copies clean:** the solved-grid construction (seeded randomized backtracking — shuffled MRV). Step 1 of the Killer pipeline is identical to classic.

**Deleted entirely:** hole-digging. Killer has no givens (or few, Beginner-only) — there are no holes to dig. This whole half of Splendid's generator is replaced.

**Write fresh:** cage partitioning — grow cages from random seed cells by annexing orthogonal neighbours (size 1–5, 2–4 sweet spot, no dup digits enforced against the solved grid, size distribution per difficulty), compute sums from the solved grid, verify uniqueness via the Killer-aware `countSolutions`, re-partition on failure, grade via the fresh grader. Seeded/deterministic from day one (invariant #6).

**Verify by absence:** no hole-digging logic survives; the uniqueness gate calls the Killer-aware checker, not classic `countSolutions`.

---

### `puzzle_service.dart` → copy-as-scaffold (MEDIUM)

The pool + background-isolate orchestration (the perf architecture that's load-bearing, invariant #8) transfers structurally. What it orchestrates — the generation call underneath — changes to the Killer generator. Read the file before porting to confirm the isolate/pool boundary is clean; classify precisely then.

---

## Build sequence within the engine

Do NOT port files in directory order. Port in dependency + risk order, each its own commit, each gated (analyze 0, tests green) and reviewed:

1. `grid_config.dart` (+ region enumeration) — foundation, low risk, unblocks the Rule of 45.
2. `board.dart` + `Cage` model + serialization — the data the rest sits on.
3. **The unit abstraction + candidate core** (extracted from `difficulty.dart`) — the refactor that makes everything after it clean.
4. Killer-aware `countSolutions` (from `solver.dart`) — **tests first**, then port. The keystone.
5. The inherited technique rungs (2/4/6) rewired to the unit list.
6. The fresh Killer rungs (1/3/5) + the tunable tier table.
7. `generator.dart` — solved-grid + cage partitioning, gated on the uniqueness checker from (4).
8. `puzzle_service.dart` — pool/isolate wiring.

Steps 4 and 6 are where Code's output needs the hardest review — 4 for the false-uniqueness trap, 6 for the computed-not-hardcoded and technique-not-clue-count invariants. Everything before them is mechanical; everything after them depends on them being right.

---

## What review verifies, per mechanism

- **Copy-and-generalize files** (grid_config, board, candidate core, techniques): did it actually generalize, or bolt cage-handling onto a structure that still assumes classic-only? The unit-list refactor is the tell — if techniques still have inline three-unit sweeps, it didn't generalize.
- **Copy-as-scaffold files** (countSolutions, generator, puzzle_service): does the transferred skeleton call the FRESH internals, or silently still call the classic ones? This is verify-by-absence — the classic propagator must be unreachable from the Killer uniqueness path.
- **Write-fresh** (cage combination math, Rule of 45, cage partitioning): does it honor the invariants — computed combinations, technique-based grading, seeded generation?
