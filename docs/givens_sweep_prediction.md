# Givens-Sweep Run — Prediction (pre-measurement, blind)

**Committed BEFORE any sweep candidate has been drawn, dug, adjudicated, or graded.**
No givens-based tier histogram exists. No dig-yield number exists. This document is
written against priors only — the HY series' rung-floor finding, the HY uniqueness
gradient, and PG0's abandonment-tail shape — and is **scored against the run
afterward, never composed once a number is visible.** Same discipline as
`docs/hard_yield_prediction.md` (commit `17f3246`), applied to the givens sweep.

Provenance of every figure is stated inline as **[prior: …]**. Anything not traceable
to a prior that predates the sweep is a defect in this document. References are
symbolic, never by line number.

**It lives in `docs/`, not `spike/`, deliberately** — a scored pre-registration must
outlive the throwaway spike directory.

⚠️ **THIS PREDICTION IS NOT REWRITTEN WHEN A BAR FAILS.** A bar that falsifies stands
as a falsification. Adjusting a band after seeing the number converts the exercise
back into transcription — the exact thing the blind commit prevents. If the sweep
falsifies half these bars, that is a result, recorded as one.

---

## What this run measures, and WHY it has TWO bars that must BOTH be scored

The direction is chosen and recorded: **givens are the difficulty dial for the easier
tiers.** The sweep does not decide *whether* to use givens; it decides *how many*, per
tier, from measurement rather than fiat. The load-bearing structural fact — the reason
this is a sweep and not a lookup — is that **"givens make the easy tiers buildable" is
TWO independent claims, and a sweep that measures only the first proves the wrong
half** [prior: CLAUDE.md Open-items-for-Amit, the HY-stage-2 givens item — *"GRADEABLE
≠ GENERATABLE-AT-RATE"*].

- **Bar 1 — GRADEABILITY.** For a puzzle drawn and dug to N givens, what tier does our
  `Grader` assign? This is the tier histogram as a function of N. It answers *"does N
  givens produce rung-1–2 (Easy/Beginner) keepers, and at what N does the tier cross
  each boundary?"* **Cheap to measure, high prior confidence** — grading is pure logic
  over a `CandidateGrid` and has been free (~1–4 ms) all series [prior: HY Phase C,
  `spike/results/hard_yield.md`].

- **Bar 2 — GENERATABILITY-AT-RATE.** How many draw→partition→**dig-to-N-under-
  uniqueness-budget**→adjudicate candidates must be spent to yield ONE keeper of the
  target tier — **the dig cost INCLUDED**? This is candidates-per-keeper as a function
  of N, and it is where the unmeasured risk lives. **The dig is the hole-digging
  DELETED from the Splendid port, returning cage-aware** [prior:
  `docs/TRANSFER_MANIFEST.md`, `generator.dart` — *"hole-digging DELETED … Killer has
  no givens"*]. Every candidate given is its own uniqueness question (a given must be
  placed so the puzzle STAYS uniquely solvable), so **the dig may carry its own
  PG0-style budget-resistant tail** [prior: PG0 — the 30/22/28% abandonment tail
  unchanged 250k→1M]. That surprise has bitten this project twice (PG0 own-generation;
  the HY stall wall). This bar exists so it cannot bite a third time silently.

**A run reporting only Bar 1 licenses a plan on half the evidence.** Both are scored.

## Which stage scores which bar

- **Stage 1 (coarse — the wiring pass).** Small n per N, a handful of N values. Resolves
  gross shape ONLY: does the dig loop terminate at all; does raising N monotonically
  lower the graded rung; is there any N at which Easy/Beginner keepers appear; does the
  dig show a cap-hit tail. Counts are small, bands wide. Bar 1 scored at low
  resolution; Bar 2 scored only weakly.
- **Stage 2 (tight).** n sized for a usable keeper count at the N values stage 1
  flags as promising. Candidates-per-keeper (incl. dig) scored here at ~1/√keepers.

A prediction falsified at **stage 1** is a strong result — the population behaved
outside the coarse band on the first look. One that survives stage 1 but fails
**stage 2** is a resolution the small sample could not see.

---

## The sweep grid

**N ∈ {0, 4, 8, 12, 16, 20} givens.** N=0 is the anchor — it MUST reproduce the HY
givens-free finding (rung-3 floor, ~100% stall on the tighter draws) or the dig
harness has changed the population and every other column is suspect [prior: HY stage
2 — 0 Easy/Beginner keepers from 12,000 candidates, nothing below rung 3]. The upper N
values bracket the aesthetic band Rohan has yet to fix: **~20 givens ≈ classic-Sudoku-
with-cages, ~4 ≈ purist.** If the aesthetic call lands before stage 2, the N set
narrows to it; the prediction below is written across the full range so no column is
scored against a band composed after seeing it.

**Draw profile: EASY profile throughout** [prior: HY stage 2 — the profile inversion;
the Easy profile's tighter cages are what actually engage the ladder]. The sweep is a
givens study, not a profile study; holding the profile fixed at the one that produces
gradeable puzzles givens-free keeps N the only variable. ⚠️ If a later run varies
profile AND givens together, this prediction does not bind it.

---

## BAR 1 — graded-tier split as a function of N (GRADEABILITY)

**The mechanism predicted, stated before the numbers:** a given collapses one cell to a
known digit and propagates through `unitPeersOf`, which is precisely the foothold rungs
1–2 lack on a givens-free board [prior: SOLVER_DESIGN §2 — rung 1 is *"the only
technique that works on a no-givens puzzle at move zero"*; HY6 — SOLVED keepers cluster
rung 4–5 with NOTHING at rung 1–2]. So **more givens should monotonically lower the
hardest rung REQUIRED**, sliding the tier down. The whole dial rests on that monotone,
and B1a is the bar on it.

**Predicted hardest-rung-required, and the tier it maps to under the SHIPPED
`_byRung`** (0–1→Beginner, 2→Easy, 3–4→Medium, 5→Hard) [prior: CLAUDE.md — the
machine-verified `_byRung`]:

| N givens | predicted modal tier | band (stage 1) |
|---|---|---|
| **0** | Stalled / Hard | rung-3 floor; ~most STALLED — reproduces HY |
| **4** | Hard → Medium | Medium/Hard, Stalled still a real share |
| **8** | Medium | Easy–Hard spread, Medium modal |
| **12** | Easy / Medium | Easy appears as a real share |
| **16** | Easy | Easy modal; first Beginner keepers possible |
| **20** | Beginner / Easy | Beginner a real share |

**Falsifiable bars:**

- **B1a — MONOTONICITY: median hardest-rung-required is non-increasing in N**, strictly
  decreasing across at least the 0→8→16 span. This is the dial itself. **A non-monotone
  or flat response falsifies the entire givens-as-dial mechanism** and is the single
  most important bar in this document — if it fails, the direction is wrong, not the
  numbers.
- **B1b — Easy (rung 2) becomes a NON-TRIVIAL share (≥15% of keepers) by N=16.**
  Easy is the tier HY proved structurally empty givens-free [prior: HY — Easy unreachable
  at 9×9]; this bar is the claim that givens reach it. Below ~5% at N=16 says givens do
  not reach Easy at an aesthetically tolerable count, which shifts the plan toward a
  higher-N Easy or a `_byRung` recalibration.
- **B1c — Beginner (rungs 0–1) is reachable by N=20, at ≥5% of keepers.** Beginner
  means combination-math alone finishes [prior: SOLVER_DESIGN §2; CLAUDE.md —
  *"BEGINNER IS UNREACHABLE WITHOUT GIVENS"*]. This is the weakest-confidence Bar-1
  claim: it is possible Beginner needs N well above 20, or that in-cage singles (rung 2)
  fire before combination-math alone ever closes the grid, capping the easy floor at
  Easy not Beginner. **A Beginner-empty result at N=20 is a real finding, not a
  failure** — it would say the Beginner floor is higher-N than the aesthetic tolerates,
  handing the Beginner-in-v1 question back to a `_byRung` decision.
- **B1d — TIER SEPARATION: the per-N modal tiers are DISTINCT across the sweep** — there
  exists an N-partition assigning each of {Beginner?, Easy, Medium, Hard} its own N-band
  with modal-tier agreement. **A mushy response — every N from 8 to 20 grading modal-
  Medium, or Easy and Medium indistinguishable at every N — falsifies clean per-tier
  N-targeting** and forces the fallback (fewer tiers on givens, or accept overlap and
  widen bands). This is the risk Rohan named as "whether the bands cleanly separate".

⚠️ **INVARIANT #3 GOVERNS THIS BAR.** Tiers are read off the hardest rung REQUIRED at
the tier's N, in aggregate — **never by removing givens from an individual puzzle until
it grades Hard.** Per-puzzle difficulty-chasing is the manufacture-a-tier trap the
invariant forbids [prior: CLAUDE.md invariant #3; the tuning-discipline note]. If a
band comes out empty, it comes out empty.

## BAR 2 — candidates per keeper, DIG COST INCLUDED (GENERATABILITY-AT-RATE)

**Predicted, per N, as draw→partition→dig→adjudicate candidates spent per keeper of
the N-band's modal tier:**

| N givens | predicted candidates/keeper | band | dominant cost |
|---|---|---|---|
| **0** | (no easy keeper exists) | N/A | — reproduces HY |
| **4** | ~40–80 | wide | uniqueness search |
| **8** | ~20–50 | wide | uniqueness + dig |
| **12** | ~15–40 | wide | dig rising |
| **16** | ~15–50 | wide | dig |
| **20** | ~20–80 | wide | **dig-dominated** |

The shape predicted is a **U, not a monotone**: as N rises, per-candidate uniqueness
gets EASIER (each given removes ambiguity, so the raw unique rate climbs — the same
lever the HY gradient runs on) [prior: HY — unique rate 20.5% Easy-profile givens-free,
and givens only tighten it], but the DIG gets HARDER (more givens to place, each under
its own uniqueness re-check, more re-partition/re-dig on failure). **The minimum of the
U — the cheapest N to actually produce a keeper — is a genuine unknown this run
locates.**

**Falsifiable bars:**

- **B2a — THE DIG TERMINATES at an affordable per-candidate budget across the whole
  sweep: zero budget-exhaustion on the dig loop, or a bounded and reported tail.**
  **A budget-resistant dig-abandonment tail that does not clear as the ceiling rises is
  a PG0-shaped falsification** [prior: PG0 — the tail unchanged 250k→1M] and the most
  consequential Bar-2 outcome: it would mean givens make puzzles gradeable but NOT
  generatable-at-rate, killing the plan on the half Bar 1 cannot see. This is the bar
  the whole two-bar structure exists for.
- **B2b — candidates/keeper < 100 at the BEST N for each of Easy and (if reached)
  Beginner**, dig included. ≥100 says the easy tiers are as expensive to produce as
  brute-force Hard was, and the givens plan buys gradeability without buying a
  pool [prior: `docs/hard_yield_prediction.md`'s <100 headline bar, borrowed as the
  same affordability line].
- **B2c — the candidates/keeper curve is U-SHAPED (or flat), NOT monotone-rising in
  N.** A monotone-rising curve — every extra given strictly more expensive — would mean
  the dig cost dominates from the first given and there is no cheap Easy N; the plan
  then trades aesthetic (few givens) against cost (many candidates) with no free lunch.
  Predicted U; a monotone rise is a scored miss.
- **B2d — DIG COST IS REPORTED SEPARATELY from draw+partition+adjudicate**, per N, not
  folded into a single candidates/keeper figure. Not a prediction — a
  reporting-discipline bar. A single blended number cannot distinguish "uniqueness is
  cheap, dig is the wall" from "dig is cheap, uniqueness is the wall", and those imply
  opposite fixes. **Bar 2 is UNSCORABLE if the dig cost is not broken out**, the same
  way B1b of the HY run was half-scored because two quantities hid behind one bar
  [prior: `spike/results/hard_yield.md` — B1b recorded HALF-scored].

---

## THE HEADLINE — the cheapest N that ships each easy tier

Derived, not independently predicted: for each of {Beginner, Easy}, the N at which Bar
1 puts that tier modal AND Bar 2 puts candidates/keeper below B2b's line.

- **Predicted: Easy ships at some N in [12, 20] at < 100 candidates/keeper incl. dig.**
  This is the plan's load-bearing claim — that the 1,500-Easy pool line, currently
  unbuildable [prior: CLAUDE.md pool scope — *"THE ~1,500 EASY LINE IS NOW IN
  QUESTION"*], becomes buildable at an aesthetically tolerable given count.
- **Beginner: predicted reachable but at the HIGH end (N≥16) or NOT within N≤20** — the
  genuine open question. Whether v1 ships Beginner at all is downstream of this number
  and of Rohan's aesthetic call, not settled by this prediction.
- ⚠️ **MEDIUM AND HARD ARE NOT IN THIS SWEEP AND MUST NOT BE GIVEN GIVENS** [prior:
  CLAUDE.md — *"Medium and Hard need no givens and must not get any"*; the profile
  inversion made them buildable givens-free]. A sweep result that appears to "improve
  Hard with a few givens" is out of scope and must not be read as licensing givens on
  Hard — the N=4 column exists to bracket the Easy floor from below, not to dial Hard.

**Sample rule, pre-committed:** fewer than 10 keepers of a tier at an N → report a
**bound**, not a rate, and extend. Report ±1/√keepers beside every yield. Fewer than 10
dig-abandonments at an N with a visible tail → report the tail as a bound, not a rate.

---

## THE FROZEN-FILES QUESTION — flagged before any code, because it gates the run

The dig-givens mechanism is written fresh (the port deleted hole-digging), and it
operates on the partition the FROZEN files produce [prior: CLAUDE.md — the freeze on
`cage_partitioner.dart` + `cage_size_profile.dart`; `git diff --stat de61f3b`]. **Whether
the dig can be written WITHOUT touching the frozen files is an open question that must be
answered before the sweep runs, not during.** If the dig needs to reach into partition
structure the frozen files own, **lifting the freeze is its own commit with its own
reasoning** — never folded into the sweep tooling. Predicted: the dig reads the solved
grid and the partition as INPUTS and places/removes givens on the board, touching
neither frozen file — but that is a prediction, and it is verified by `git diff --stat`,
not assumed.

---

## THE LOAD-BEARING CAVEAT — agreement gates every number

**This prediction is worthless unless the correctness gates pass**, same as the HY run:

- **Adjudication gate:** for every candidate CP-SAT calls `UniqueSolution`, its solution
  must equal the stored solved grid the givens and cage sums came from. Non-zero exit on
  mismatch. **A given placed during the dig must be consistent with that solved grid** —
  a dig that places a digit not in the solution is an engine bug, and the cells-match
  gate catches it.
- **Grading gate:** the `Grader`'s completed board must equal that same solved grid,
  element-wise, on every SOLVED row.
- **Uniqueness-preservation gate (dig-specific):** the dig must never produce a puzzle
  with MORE than one solution. Removing givens can only ever ADD solutions, so the dig's
  own uniqueness re-check is what licenses each removal; a keeper that adjudicates
  non-unique means the dig's re-check is unsound. **This gate is new to the givens sweep
  and has no HY analog** — it is the dig's version of invariant #1.

If any gate fails, **no yield is reported** — the run is red and the histogram is not to
be trusted. Agreement first, yield second.

## What would falsify the thesis (stated before the number exists)

The thesis is: *givens are a working difficulty dial for the easier tiers — more givens
lower the required rung monotonically (Bar 1), and Easy is producible at an
aesthetically tolerable N and an affordable candidates-per-keeper with the dig cost
counted (Bar 2).* It is falsified by any of:

- **B1a fails** — the rung response to N is flat or non-monotone: givens are not a dial;
- **B1b fails** — Easy stays below ~5% even at N=16: givens do not reach Easy at a
  tolerable count;
- **B1d fails** — the tiers do not separate by N: no clean per-tier N-targeting;
- **B2a fails** — the dig carries a budget-resistant abandonment tail: gradeable but not
  generatable-at-rate, the PG0 pattern one level up;
- **B2b fails** — best-N candidates/keeper ≥ 100: the easy tiers cost as much as
  brute-force Hard did;
- **any gate failure** — the dig or the seam is unsound and no number stands.

Each is a genuine possible outcome. **The two most likely to fire, on the priors, are
B1c (Beginner may need N > 20) and B2a (the dig tail) — and B2a is the one that would
hurt, because it is invisible to the gradeability half everyone will look at first.**
Recording them here, before the run, is what makes the result a score rather than a
story.
