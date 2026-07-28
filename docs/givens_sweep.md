# Givens Sweep — Design

**The run that sets the per-tier givens counts for the easier tiers, by measurement.**
Read alongside `docs/givens_sweep_prediction.md` (the blind bands this run is scored
against — commit that FIRST, before this design's numbers can bias it),
`docs/SOLVER_DESIGN.md` (the rung ladder and tier table the dig feeds), and CLAUDE.md
(the invariants, the freeze, the two-bar discipline).

**Direction is settled and not re-litigated here:** givens are the difficulty dial for
the easier tiers ONLY. Medium and Hard are buildable givens-free via the Easy-profile
draw and **must not receive givens.** This run decides *how many* givens per easy tier,
not *whether* to use them.

---

## Why this run is shaped as a sweep, not a lookup

The HY series left one gap: **Easy and Beginner are unreachable givens-free at 9×9** —
nothing solves below rung 3, so the two low tiers are structurally empty, not merely
rare. Givens are the lever, because a placed digit gives rungs 1–2 the footholds they
lack on an empty board. But the count is unknown, and — the load-bearing point —
**knowing which N grades to which tier says NOTHING about how expensive it is to
PRODUCE a unique puzzle at that N.** Those are two questions:

- **GRADEABILITY** (Bar 1): does N givens grade Easy/Beginner, and at what N does the
  tier cross each boundary?
- **GENERATABILITY-AT-RATE** (Bar 2): how many candidates — including the uniqueness-
  preserving dig — does one keeper of the target tier cost?

**The sweep measures both or it proves the wrong half.** This is the PG0 pattern one
level up: PG0 taught that a mechanism can be correct and still not terminate at rate;
the HY stall wall taught that a puzzle can be unique and still ungradeable. The dig is
the returning half of Splendid's DELETED hole-digging, cage-aware — a fresh mechanism
with no measured cost, and a candidate for its own PG0-style budget-resistant tail.

---

## The mechanism under test — what a "dig to N givens" IS

The engine has no dig loop: the Splendid port deleted hole-digging on the assumption
Killer has no givens. So the dig is written fresh. Its shape:

1. **Start from the SOLVED grid + the accepted cage partition** (the normal pipeline
   output — solved grid then partition, sums computed from the grid).
2. **Reveal all cells, then dig** — remove givens one at a time, each removal gated on a
   uniqueness re-check: the puzzle must remain uniquely solvable after the removal. Stop
   when N givens remain. (Digging DOWN to N, rather than placing N up from empty, is the
   shape that keeps uniqueness monotone — removing a given can only ever ADD solutions,
   so each removal is a single yes/no uniqueness question, and the invariant is "never
   cross from unique to multiple".)
3. **On a dig that cannot reach N while staying unique, re-partition or re-dig** — a
   budget-bounded retry, and the budget-exhaustion count is Bar 2's dig-abandonment tail.
4. **Adjudicate the N-given puzzle with CP-SAT** (the offline uniqueness engine, as in
   HY) — the dig's own uniqueness check is a fast approximate gate; CP-SAT is the
   authority, same split as the generator's own gate order.
5. **Grade with our `Grader`** — tier is ours and only ours (invariant #3); the given
   cells are pre-filled on the `CandidateGrid`, so the ladder starts from a partially
   constrained board and records the hardest rung REQUIRED.

⚠️ **The given cells must be consistent with the stored solved grid** — a dig that
reveals a digit not in the solution is an engine bug the cells-match gate catches. The
dig removes from a fully-correct board; it never invents a value.

---

## The sweep grid

**N ∈ {0, 4, 8, 12, 16, 20} givens**, Easy profile throughout.

- **N=0 is the ANCHOR.** It must reproduce the HY givens-free finding — rung-3 floor,
  Easy/Beginner empty, high stall share. If N=0 does NOT reproduce HY, the dig harness
  has altered the population and every other column is suspect. Score N=0 against HY
  before trusting any N>0 column.
- **The upper end brackets the aesthetic band Rohan has not yet fixed** (see Decisions
  below): ~20 ≈ classic-Sudoku-with-cages, ~4 ≈ purist. Once the aesthetic lands, the N
  set narrows to it — but the prediction is written across the full range so no column
  is scored against a band composed after the fact.

**Profile fixed at Easy** — this is a givens study, not a profile study. Holding the
profile at the one that engages the ladder keeps N the only variable. A run varying
both is a different run and the locked prediction does not bind it.

---

## The run shape — three phases, batched, mirroring HY

Deliberately NOT a loop over `KillerGenerator.generate`. Same reasons as HY: that loop
calls the Dart uniqueness search CP-SAT replaces and rejects wrong-tier puzzles, which
offline is inventory, not waste.

- **Phase A — draw + partition + DIG (Dart).** Fresh solved grid → Easy-profile
  partition → dig to each N, streamed to JSONL, one stream per N. **Carries the dig; no
  CP-SAT uniqueness call — the dig's internal gate is the fast Dart check, CP-SAT is
  Phase B.** Records per candidate: N, dig attempts, dig abandonment (budget hit), and
  the timing split (draw / partition / dig) so Bar 2's dig cost is broken out per B2d.
- **Phase B — adjudicate (Python, one long-lived CP-SAT process).** Reads Phase A's
  JSONL through the SAME `corpus_io.parse_puzzle` parser (one parser, no second-reader
  bug class), writes a verdict per candidate. `model.py` UNCHANGED — a given is just a
  pre-fixed cell in the model, which CP-SAT already supports.
- **Phase C — grade (Dart).** Grades ONLY CP-SAT `UniqueSolution` rows with our
  `Grader`, given cells pre-filled. Produces the tier histogram AND the rung histogram
  (reuse HY6's instrumented replica — the loud two-way agreement check earns its keep
  again). Refuses to run if Phase B recorded a gate failure.

**Two histograms out of Phase C, per N:** tier (Bar 1) and candidates-per-keeper incl.
dig (Bar 2). The dig cost rides from Phase A's timing split into Bar 2's reporting.

---

## Stages

- **Stage 1 — coarse wiring.** Small n per N (order 100), all six N values. Answers: does
  the dig terminate at all; is the rung response monotone in N; does any N produce
  Easy/Beginner keepers; does the dig show a cap-hit tail. Bar 1 low-resolution, Bar 2
  weak. **A falsification here is a strong result** — the population broke the coarse
  band on first look.
- **Stage 2 — tight.** n sized for ≥10 keepers of the target tier at the N values stage 1
  flags promising (likely 2–3 of the six). Candidates-per-keeper incl. dig scored at
  ~1/√keepers. Bar 1 re-scored at resolution.

Sized by KEEPER count, not candidate count — the headline is a ratio whose relative
uncertainty is ~1/√keepers, same as HY stage 2.

---

## What the run reports (the deliverable shape)

Per N, in `spike/results/givens_sweep.md`:

- **Tier histogram** — Beginner / Easy / Medium / Hard / Stalled / Contradiction among
  the uniques. (Contradiction hard-fails; Stalled is a routine reject count.)
- **Rung histogram** — hardest rung REQUIRED on solved rows; hardest rung REACHED on
  stalls, with the standing caveat that stall-rung is unattributable by construction.
- **Candidates per keeper of the modal tier, DIG COST BROKEN OUT** — draw+partition,
  dig, adjudicate as separate columns, then the total. Per B2d, a blended single number
  is unscorable.
- **Dig-abandonment tail** — fraction of candidates whose dig hit the retry budget
  without reaching N unique, and whether it clears as the budget rises (the PG0 test).
- **±1/√keepers** beside every yield; **bounds not rates** below 10 keepers.

---

## Scoring against the locked prediction

`docs/givens_sweep_prediction.md` (committed blind, before this run). The bars:

- **B1a** monotone rung response; **B1b** Easy ≥15% by N=16; **B1c** Beginner reachable
  ≥5% by N=20; **B1d** tiers separate by N.
- **B2a** dig terminates (no budget-resistant tail); **B2b** best-N candidates/keeper
  <100 incl. dig; **B2c** candidates/keeper U-shaped not monotone-rising; **B2d** dig
  cost reported separately (reporting bar — makes Bar 2 scorable at all).
- **Headline** — cheapest N that ships Easy (and, if reached, Beginner) below the
  affordability line.

⚠️ **Bars are scored, never moved.** A falsified bar stands. The two most likely to fire
on the priors are B1c (Beginner may need N>20) and B2a (the dig tail) — and B2a is the
one that hurts, because it is invisible to the gradeability half. Score N=0 against HY
first; if the anchor drifts, nothing downstream is trustworthy.

---

## TWO DECISIONS ROHAN OWES BEFORE THE SWEEP RUNS

These are shape calls, Rohan's since Amit delegated the app's shape. Neither is set by
the sweep; the sweep is sized around them.

1. **The givens aesthetic — how many is "too many"?** ~20 givens plays like classic
   Sudoku with cages; ~4 is a purist Killer. Where Rohan sits decides which N columns
   matter and where stage 2 spends its samples. This is taste, not measurement —
   but it bounds the run, so it comes first. (If undecided, the full N∈{0..20} sweep
   runs and the aesthetic is read off the results — at the cost of spreading stage-2
   samples thinner.)

2. **The frozen-files check.** The dig operates on the partition the FROZEN files
   (`cage_partitioner.dart`, `cage_size_profile.dart`) produce. Whether the dig can be
   written WITHOUT touching them is answered by `git diff --stat de61f3b -- <those two>`
   reading empty after the dig lands. **Predicted clean** — the dig reads the solved
   grid and partition as inputs and places/removes givens on the board — but if the dig
   needs to reach into partition structure the frozen files own, **lifting the freeze is
   its own commit with its own reasoning**, never folded into the sweep tooling. Check
   this BEFORE writing the dig, not after.

---

## First actions (this session produced the design + prediction; NO generation-rework code yet)

1. Commit `docs/givens_sweep_prediction.md` BLIND (before any sweep number exists) —
   the locked artifact, scored afterward.
2. Commit this design doc.
3. THEN the frozen-files determination (decision 2) and the aesthetic call (decision 1).
4. THEN the dig mechanism as its own reviewed commit — tests first (a known puzzle dug
   to N stays unique; a dig that would break uniqueness is rejected), then the Phase A
   tool, then B and C reuse from HY with the given-cell additions.

No dig code until the design is committed, the prediction is locked, the aesthetic is
set, and the freeze question is answered.
