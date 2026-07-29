# Givens Sweep — Result

**The measured outcome of the givens sweep.** Scored against the pre-registration committed
blind at `docs/givens_sweep_prediction.md` (commit `23bf806`), which is **not** edited in light
of anything below. Run design is `docs/givens_sweep.md` (commit `548f572`).

Tooling: `766b093` (phase A — `engine/tool/givens_sweep_draw.dart`, draw + partition + dig),
phase B `spike/cpsat/run_hard_yield.py` + `model.py` **UNCHANGED** from the Hard-yield run
(a sweep row is a verified superset of an HY row), phase C
`engine/tool/hard_yield_grade.dart` **UNCHANGED**.

⚠️ **DATA PROVENANCE — READ THIS BEFORE CITING ANY NUMBER BELOW.** The run output lives under
`spike/runs/givens_sweep/` and is **gitignored**. Every row is regenerable from **seed
20260729**, recorded in each file's own envelope, at roughly 8 minutes for the most expensive
column and well under a minute for the cheapest. **This document is the committed record of
that run** — it exists because the evidence base was otherwise reachable only from an
untracked directory, which is the unreachability-not-wrongness failure mode CLAUDE.md names in
Working discipline › Documentation.

⚠️ **A NOTE ON HOW THIS DOCUMENT IS ORGANISED.** The run **confirmed the givens mechanism** and
**falsified part of the bar written about it**. These are kept apart on purpose. **A bar that
falsified stands as a falsification, and no bar below is re-scored in light of a favourable
reading that was available.**

---

## 1. THE HEADLINE — givens are a working difficulty dial, and Easy ships at N=12

**Median hardest-rung-REQUIRED falls 5 → 4 → 2 → 2 → 2 across N = 0, 4, 8, 12, 16.** The tier
follows it down: Hard-modal givens-free, Medium-modal at N=4, Easy-modal from N=8 on.

| N givens | modal tier | Easy share of uniques | median rung required |
|---|---|---|---|
| 0 | **Hard** | 0% | 5 |
| 4 | **Medium** | 13.6% | 4 |
| 8 | **Easy** | 77.0% | 2 |
| **12** | **Easy** | **98.6%** | 2 |
| 16 | **Easy** | 99.8% | 2 |

⭐ **THE DECISION IT FED (Rohan's call, recorded): EASY SHIPS AT N=12 GIVENS** — 98.6% Easy at
**~1.0 phase-B rows per keeper**, so the Easy pool line is buildable at ~1:1.

- **N=8 is the recorded PURIST ALTERNATIVE** — 77% Easy at ~1.3 rows per keeper, more
  Killer-like, and it filters out a Medium fifth.
- **N=16 was explicitly NOT chosen** — redundant with N=12 (99.8% against 98.6%) at the cost of
  aesthetic headroom, and the lowest-N-that-ships-the-tier rule points at 12.
- ⚠️ **The choice is TASTE within the settled ≤16 ceiling, NOT difficulty** — N=8, 12 and 16 all
  grade rung-2 Easy.
- ⛔ **MEDIUM AND HARD GET NO GIVENS.** They are buildable givens-free via the Easy-profile draw
  (the HY profile inversion), untouched by this sweep. **No column here licenses givens on
  Medium or Hard** — the low-N columns exist to bracket the Easy floor from below.

⛔ **BEGINNER IS UNREACHABLE, AND GIVENS DO NOT REACH IT. 0% at every N, including N=16, across
all 2,030 uniques.** Rung 2 (in-cage singles) always fires before rung 1 (combination math
alone) can close a grid. **Beginner-in-v1 is therefore a `TierTable._byRung` question, NOT a
givens one.**

---

## 2. Phase A — the dig, and the node/abandonment data

**N ∈ {0, 4, 8, 12, 16}, Easy profile throughout, seed 20260729, target 500 per column.**
Every column ran at **`digNodeBudget = 100,000` — exactly `SolverBudget.standard`** — and at
`--dig-max-passes 1`, chosen so the five streams stay nested.

| N | candidates | digs run | reached N | **digExhausted** | removals rejected | **removals abandoned** | **worst single call (nodes)** | dig ms median | dig ms p99 | column wall |
|---|---|---|---|---|---|---|---|---|---|---|
| 0 | 30 | 156 | 30 | **126 (80.8%)** | 224 | **10** | **100,000 — SATURATED** | 1,367.2 | 18,124.3 | 482 s |
| 4 | 500 | 506 | 500 | **6 (1.19%)** | 622 | **1** | **100,000 — SATURATED** | 265.7 | 2,548.2 | 246 s |
| 8 | 500 | 500 | 500 | **0** | 458 | **0** | 3,801 | 53.7 | 367.7 | 46 s |
| **12** | 500 | 500 | 500 | **0** | 339 | **0** | **795** | 20.7 | 73.3 | 20 s |
| 16 | 500 | 500 | 500 | **0** | 245 | **0** | 137 | 10.9 | 26.9 | 14 s |

⭐ **THE COLUMN THAT MATTERS TO PG2 IS `worst single call`.** It is
`DigStats.maxUniquenessNodes` — a **MAX, not a cumulative**, so it cannot hide one catastrophic
call behind a hundred cheap ones. At the shipping configuration (N=12) the **worst single
uniqueness call in 500 candidates cost 795 nodes against a 100,000-node ceiling — 126×
headroom, with zero abandonment.**

**The mechanism is the dial working as designed.** A given collapses a cell and propagates
through `unitPeersOf`, which is exactly the foothold the branching search lacks on an empty
board. The same search that saturates a 100,000-node ceiling givens-free costs **795 nodes at
12 givens and 137 at 16**. Givens-free and shipping-Easy are the same code path two to three
orders of magnitude apart — and the givens-free end is a **floor, not a measurement**, since a
saturated column reports the ceiling rather than the cost.

⚠️ **`removalsAbandoned` and `digExhausted` are DIFFERENT FACTS and are never merged here** —
per the prediction's B2d reporting bar. `removalsAbandoned` is "one uniqueness call ran out of
nodes, so nothing was proven and the given was KEPT" (a fact about the budget);
`digExhausted` is "the whole dig never reached its target" (a fact about the puzzle). They
imply opposite fixes.

⚠️ **`SearchAbandoned` KEEPS the given** — an unproven verdict never licenses a removal. So the
worst case of an abandoned removal is **one extra given, never an ambiguous puzzle.** The
single censored removal at N=4 **decided clean under CP-SAT in phase B.**

⚠️ **THE N=0 COLUMN WAS WALL-STOPPED, NOT COMPLETED** (`complete: false`,
`wallStopTripped: true`): 30 candidates against the 500 target, because 80.8% of digs at N=0
never reach zero givens while staying unique. **Its thin n is a consequence of the finding, not
a sampling choice** — see §5.

---

## 3. Phase B — uniqueness verdicts

| N | adjudicated | UniqueSolution | cap hits | cells-match gate | wall |
|---|---|---|---|---|---|
| 0 | 30 | **30 (100%)** | 0 | 30/30 | 0.31 s |
| 4 | 500 | **500 (100%)** | 0 | 500/500 | 1.13 s |
| 8 | 500 | **500 (100%)** | 0 | 500/500 | 0.62 s |
| 12 | 500 | **500 (100%)** | 0 | 500/500 | 0.45 s |
| 16 | 500 | **500 (100%)** | 0 | 500/500 | 0.44 s |

**2,030 adjudications, 100% unique, ZERO cap hits, every gate green.**

⚠️ **100% unique is EXPECTED here and is not a yield figure** — unlike the HY run, where CP-SAT
adjudicated raw partitions at 3.4–20.5% unique. Every row reaching phase B had **already passed
the dig's own per-removal uniqueness gate**, so phase B is a **cross-solver confirmation of the
Dart gate**, not an independent filter. Read it as agreement evidence (§6's
uniqueness-preservation gate), never as a partition-uniqueness rate.

---

## 4. Phase C — tier and rung histograms among the uniques

| N | uniques | beginner | easy | medium | hard | **stalled** |
|---|---|---|---|---|---|---|
| 0 | 30 | 0 | **0** | 4 | 5 | **21 (70.0%)** |
| 4 | 500 | 0 | 68 | **334** | 37 | 61 (12.2%) |
| 8 | 500 | 0 | **385** | 107 | 1 | 7 (1.4%) |
| 12 | 500 | 0 | **493** | 6 | 0 | 1 (0.2%) |
| 16 | 500 | 0 | **499** | 1 | 0 | **0** |

**Zero Beginner in every column. Zero Contradictions anywhere.**

**SOLVED — hardest rung REQUIRED:**

| N | rung 1 | rung 2 | rung 3 | rung 4 | rung 5 | **median** |
|---|---|---|---|---|---|---|
| 0 | 0 | **0** | 1 | 3 | 5 | **5** |
| 4 | 0 | 68 | 140 | 194 | 37 | **4** |
| 8 | 0 | 385 | 66 | 41 | 1 | **2** |
| 12 | 0 | 493 | 3 | 3 | 0 | **2** |
| 16 | 0 | 499 | 0 | 1 | 0 | **2** |

**Rung 1 is empty in every column.** That is the Beginner result stated in rung terms: nothing
was ever solved by combination math alone, at any given count up to 16.

**STALLED — hardest rung REACHED, and cells still empty at the stall:**

| N | stalls | rung 2 | rung 3 | rung 4 | rung 5 | median cells empty (of 81) |
|---|---|---|---|---|---|---|
| 0 | 21 | 0 | 0 | 12 | 9 | **79** |
| 4 | 61 | 2 | 1 | 38 | 20 | 70 |
| 8 | 7 | 1 | 0 | 4 | 2 | 52 |
| 12 | 1 | 0 | 0 | 0 | 1 | 62 |
| 16 | 0 | — | — | — | — | — |

⚠️ **The N=8 and N=12 stall rows are BOUNDS, NOT RATES** (n = 7 and n = 1). Reported because a
zero would be a claim; a count of one is not a distribution.

⛔ **THE STALL RUNG IS UNATTRIBUTABLE BY CONSTRUCTION — 0 of 90 stalls, and that is a result,
not a gap.** At a stall every rung has just been attempted and every one failed, so no rung was
"being attempted"; `Grader.grade` returns `const Stalled()`, a class with no fields. The
unblocking rung lies above the ladder top and **cannot be identified without an implementation
of it to test against.** Carried from the HY run unchanged.

**Rung ↔ tier reconciliation.** The tier histogram comes from `grade()`'s verdict; the rung
histogram comes from the instrumented replica. Computed separately, and they agree **exactly,
in every cell**: **1,940 solved rows checked, 0 rung disagreements.**

---

## 5. The N=0 anchor — it cleared, starkly, and its n is stated honestly

**N=0 is the ANCHOR: it must reproduce the HY givens-free finding, or the dig harness has
altered the population and every other column is suspect.**

**It cleared, on both halves:**

- **The rung floor.** 9 solved of 30 uniques: **1 × rung 3, 3 × rung 4, 5 × rung 5. Nothing
  below rung 3** — reproducing HY's rung-3 floor exactly. **Zero Beginner and zero Easy
  keepers.**
- **The stall signature.** 21 stalls at a **median 79 of 81 cells still empty** — barely-started
  grids, not near-miss ones, matching HY's 78/79/80.
- **The uniqueness half.** **19.2% of digs reached zero givens** while staying unique (30 of
  156), against **HY's 20.5%** Easy-profile givens-free unique rate.

⭐ **THE DIG HARNESS DID NOT ALTER THE POPULATION.** The N>0 columns are therefore **anchored**,
not merely collected.

⚠️ **STATE THE n HONESTLY: IT CLEARED ON NINE SOLVED ROWS.** A floor is a **CATEGORICAL** claim
— *"nothing below rung 3"* — which a thin sample **can** establish where a distribution could
not: one counterexample would have broken it, and none appeared. That is why it clears. **It
was deliberately NOT widened.** ⛔ **A future reader wanting a DISTRIBUTION at N=0 must run
more, not cite this.**

---

## 6. SCORING against the locked prediction (`23bf806`)

### Bar 1 — gradeability

| bar | prediction | result | verdict |
|---|---|---|---|
| **B1a** (non-increasing) | median rung non-increasing in N | 5 → 4 → 2 → 2 → 2 | **HELD** |
| **B1a** (strict decrease) | strictly decreasing across the 0→8→16 span | median(8) = median(16) = **2** | ❌ **FALSIFIED** |
| **B1b** | Easy ≥15% of keepers by N=16 | **99.8%** (499/500) | ✅ **HELD** |
| **B1c** | Beginner ≥5% of keepers by N=20 | N=20 never run | ⬜ **NOT SCORED** |
| **B1d** | modal tiers distinct across the sweep | Hard@0, Medium@4, Easy@≥8 | ✅ **HELD** |

⛔ **B1a IS SPLIT, AND THE FALSIFIED HALF STANDS. DO NOT UPGRADE THIS TO "B1a HELD" ANYWHERE.**
The bar named two clauses and only one holds. **Scored as written; the favourable
endpoints-only reading of "across the 0→8→16 span" — 5 > 2, which would pass — was available
and DECLINED.**

**The mechanism is an EXPLANATION, not an excuse:** the median **saturated at the rung-2 floor
by N=8** because Beginner (rungs 0–1) is empty, so it cannot drop below 2. **The dial works; the
bar as written still fails.**

⬜ **B1c is NOT SCORED because N=20 was SKIPPED on the aesthetic-ceiling call** — 20 givens stops
reading as Killer. It is reported *"not reached in range"* rather than assigned a verdict.
**The standing measurement that stands in its place: Beginner is 0% across all 2,030 uniques,
in every column.** That is the evidence settling Easy-only for v1.

⚠️ **B1d's practical consequence: the usable targeting range is N = 0–8.** Above 8 the
population saturates Easy — N=12 and N=16 are redundant with each other as *targeting* bands,
which is why the choice between them was taste rather than difficulty. **Beginner has no band**,
anticipated by the prediction's own `{Beginner?, …}` question mark, so its absence does not
falsify B1d.

### Bar 2 — generatability at rate

| bar | prediction | result | verdict |
|---|---|---|---|
| **B2a** | dig terminates; no budget-resistant tail, or a bounded and reported one | tail bounded and reported: 0% at N=8/12/16, 1.19% at N=4, 80.8% at N=0 | ✅ **HELD** |
| **B2b** | < 100 candidates per keeper at the best N for Easy | **~1.01** rows per Easy keeper at N=12 | ✅ **HELD** (Beginner half N/A — never reached) |
| **B2c** (not-rising) | curve NOT monotone-rising in N | monotone **falling** | **HELD** |
| **B2c** (shape) | curve U-SHAPED or flat | monotone **falling** across the whole measured range | ❌ **NOT THE PREDICTED SHAPE** |
| **B2d** | dig cost reported separately from draw + partition + adjudicate | §2 breaks out dig ms, draw ms, partition ms, and the two exhaustions | ✅ **HELD** |

✅ **NO PG0-SHAPED SURPRISE THIS TIME — and that was the bar the whole two-bar structure existed
for.** The dig terminates, and its abandonment tail is not budget-resistant: it **vanishes
entirely** by N=8 rather than persisting as the ceiling changes. The 1.19% at N=4 is itself a
**single-pass upper bound** (`--dig-max-passes 1`), so a multi-pass dig would only lower it.

⛔ **B2c IS SPLIT AND THE SHAPE CLAUSE DID NOT OCCUR — recorded, not quietly folded into the
HELD half.** The prediction reasoned that rising N would make each candidate's *uniqueness*
easier but its *dig* harder, producing a U with a cheapest-N minimum somewhere in the middle.
**Both halves moved the same direction instead.** More givens make each uniqueness call
drastically cheaper (100,000 saturated → 137 nodes), and that dominates the extra removals
entirely — dig median falls 1,367 ms → 10.9 ms monotonically. **There is no interior minimum to
locate, which was the stated purpose of the bar.** The aggregate *affordability* finding (B2a +
B2b) is unaffected and holds.

---

## What this run settled, and what it did not

**Settled:**

- **Givens are a working difficulty dial for the easier tiers.** The rung response to N is
  monotone non-increasing and the tier follows it.
- **Easy is buildable at N=12 at ~1:1 rows per keeper**, and the pool line that was in question
  is no longer.
- **The dig is affordable and terminates**, with no budget-resistant tail — the PG0 pattern did
  **not** repeat one level up.
- **The cross-solver seam is sound**: 2,030 adjudications 100% unique, 0 cap hits, 1,940 solved
  rows cell-identical to the stored solution, 0 rung disagreements, 0 Contradictions.
- **The dig harness does not alter the population** — the N=0 anchor reproduces HY.

**Not settled:**

- **Beginner**, at any given count up to 16. It is not a givens question; it is a
  `TierTable._byRung` question.
- **B1c**, which needs an N=20 column the aesthetic ceiling ruled out.
- **Anything about 6×6.** Every column here is 9×9. Whether 6×6 Easy needs givens at all is
  untouched by this run.
- **Which rung would unblock a stall** — unattributable by construction; only an implementation
  answers it.
