# 6×6-Easy Givens-Free Confirm — Prediction (pre-measurement, blind)

**Committed BEFORE the 6×6-Easy measurement runs.** This is the first step of the PG3
session and it decides a HARNESS RULE (does 6×6 Easy build givens-free, or does it take
the dig-to-N path like 9×9 Easy), so it runs under the house predict → measure → score
discipline. No yield number for this run exists yet; every figure below is a **[prior: …]**
traceable to committed state that predates the run.

Lives in `docs/` (or `spike/results/` alongside the result), deliberately: a scored
pre-registration must outlive the throwaway run directory, same as
`docs/hard_yield_prediction.md` and `docs/givens_sweep_prediction.md`.

---

## What this run measures, and the ONE rule it binds

Draw **6×6 Easy-profile candidates GIVENS-FREE**, adjudicate uniqueness with **CP-SAT**
(the offline build-time adjudicator, never the Dart search), and grade the uniques with
our `Grader`. The question is narrow and binary:

> **Does a usable fraction of givens-free 6×6 Easy-profile draws land at Easy (rung 2),
> at an affordable candidates-per-keeper?**

**The outcome binds the PG3 harness** [prior: this session's step-1 charge]:

- **Givens-free viable** → 6×6 Easy uses the **same no-givens draw** as 6×6 Medium/Hard.
  One draw path for all three 6×6 tiers.
- **Expensive / unreliable** → 6×6 Easy uses the **dig-to-N path** like 9×9 Easy, and the
  sweep-style N-selection question **reopens for 6×6** (a 6×6 givens sweep, its own
  predict→measure→score).

⛔ **This is Rohan's stated rule, not a re-decision:** *6×6 Easy ships givens-free IF it
generates fine givens-free; add givens only IF that's expensive/unreliable.* The run does
not RE-OPEN the rule — it supplies the fact the rule already turns on. The 9×9 finding is
**NOT assumed to transfer**; 6×6 was never measured this way [prior: `givens_sweep.md`
§"Not settled" — *"Anything about 6×6 … untouched by this run"*].

---

## Why 9×9's answer does NOT transfer — the mechanism that differs

9×9 Easy needs N=12 givens because of the measured **9×9 rung-3 floor**: nothing solved
below rung 3, so Easy (rung 2) and Beginner (rungs 0–1) were structurally empty
givens-free [prior: `hard_yield.md` §4 SOLVED-rung table — "Nothing solved below rung 3";
`givens_sweep.md` N=0 anchor — "1×r3, 3×r4, 5×r5"]. The floor is a property of the 9×9
board, and it is exactly what the prediction below asks whether 6×6 shares.

**The prior says 6×6 does NOT share it, and names why:**

1. **6×6 already generates all three lower tiers, graded, givens-free.** The 6×6 Beginner
   run (seed 7, 5 solved grids × 200 partitions) produced **345 unique deduction-solvable
   puzzles: 185 Medium, 152 Easy, 8 Hard — and ZERO Beginner** [prior: CLAUDE.md,
   "BEGINNER IS UNREACHABLE WITHOUT GIVENS", Open items for Amit]. **152 of 345 graded
   Easy givens-free** — Easy is not empty at 6×6 the way it is at 9×9; it is the second
   most populous tier. This is the single strongest prior, and it is a DIRECT observation
   of the exact quantity this run measures (givens-free 6×6 Easy keepers), not an
   extrapolation.

   ⚠️ **The one caveat that keeps this a prediction and not a lookup:** that 345-puzzle
   run drew with the **Beginner profile** (`CageSizeProfile.forDifficulty` for a Beginner
   request), not the **Easy profile** this run draws. Profile biases the draw; the grader
   decides the tier [prior: `CageSizeProfile` class doc — "the profile BIASES; the grader
   DECIDES"]. So the 152/345 is directional support that Easy-grading 6×6 puzzles are
   plentiful givens-free — it is NOT the Easy-profile givens-free Easy rate this run
   reports. That gap is the measurement's job.

2. **6×6 is denser, so low rungs fire EARLIER, not later** [prior: this session's stated
   chat prior]. 36 cells vs 81, 2×3 boxes, region-sum 21 vs 45. A given-free 6×6 board has
   proportionally more cage-sum constraint per cell, so rung-1 combination math and rung-2
   singles have footholds a 9×9 empty board lacks. The 9×9 rung-3 floor is a
   sparsity artifact; 6×6 is the opposite of sparse.

3. **The profile inversion is a 9×9-scale finding and is NOT assumed at 6×6.** At 9×9,
   Easy-profile draws are where Hard keepers come from because big/sparse cages
   underdetermine the grid [prior: `hard_yield.md` §1]. Whether the same anti-correlation
   holds at 6×6 is unmeasured. This run draws Easy-profile for 6×6 Easy because that is the
   natural tier-matched draw; it does not presuppose the inversion transfers.

---

## THE PREDICTION

**Headline call: ~90% probability that 6×6 Easy ships givens-free** [prior: this session's
stated chat prior — the engine already generates all three 6×6 tiers fast and graded, and
6×6's denser constraints make low rungs fire earlier]. The 10% residual is exactly because
it is **UNMEASURED at the Easy profile** — the 152/345 support is Beginner-profile, and a
categorical "usable fraction lands at Easy" claim has never been checked on the
Easy-profile givens-free 6×6 population.

### Bar E1 — a usable fraction grades Easy (rung 2) givens-free

**Predicted: Easy-of-uniques ≥ 20% of givens-free 6×6 Easy-profile uniques.**

- **Band: 15–55%.** Lower anchor from the Beginner-profile 152/345 ≈ 44% Easy [prior:
  CLAUDE.md 6×6 histogram] — but that is a DIFFERENT profile and a DIFFERENT draw, so the
  band is set wide and BELOW it, not centred on it, exactly as HY's B2b refused to centre
  on the 6×6 number [prior: `hard_yield_prediction.md` — "THE 6×6 HISTOGRAM IS DIRECTIONAL
  SUPPORT ONLY"].
- **Falsified below 15%.** If Easy is a sub-15% slice of uniques givens-free, 6×6 Easy is
  "rare, not empty" and the affordability half (E3) decides whether the dig is needed
  anyway.
- ⛔ **A rung-3 floor at 6×6 (nothing grades below rung 3) is the SHARPEST possible
  falsification** — it would mean 6×6 shares the 9×9 floor and the dig path is forced. The
  prior says this is the ~10% case. Report the SOLVED-rung histogram (rungs 1–5), not just
  the tier histogram, so a floor is visible as a floor and not inferred from a low Easy
  count. This mirrors HY6's rung histogram earning its keep.

### Bar E2 — the tier histogram has an Easy band, and Beginner is still empty

**Predicted, of the givens-free 6×6 Easy-profile uniques:**

| tier | predicted | band | rationale |
|---|---|---|---|
| **Beginner** | ~0% | 0–3% | [prior: rung-2-fires-before-rung-1-closes, the standing Beginner finding at BOTH sizes — CLAUDE.md givens-decision block. Givens do not reach it and neither does 6×6 density.] |
| **Easy** | ~25% | 15–55% | E1's band. The load-bearing outcome. |
| **Medium** | ~45% | 25–65% | [prior: 185/345 ≈ 54% Medium Beginner-profile — directional, band set below and wide.] |
| **Hard** | small | 0–15% | [prior: 8/345 ≈ 2.3% Beginner-profile; Easy profile may lift it via the inversion if that transfers, hence a wider top.] |
| **Stalled** | modest | 0–35% | [prior: 6×6 clamps rungs 5–6 → Hard, and 6×6 is dense, so stalls should be RARER than 9×9's 63.8–100%. A DOMINANT stall share would be a surprise and a finding.] |
| **Contradiction** | **0** | **0** | [prior: any is an engine bug; Phase C hard-fails — HY B2a discipline.] |

⚠️ **The Beginner row is predicted, not ignored** — same reason HY's B2d existed: Phase C
prints a row per `Difficulty`, so the row is accounted for rather than unaccounted.

### Bar E3 — affordability: candidates per Easy keeper is CHEAP

**Predicted: < 25 givens-free candidates per graded-Easy 6×6 keeper.**

- **Central estimate ~4–8.** At ≥20% Easy-of-uniques (E1) and a 6×6 unique rate that
  should be HIGHER than 9×9 Easy's 20.5% [prior: `hard_yield.md` §2 — denser constraints
  → more often uniquely determined; 6×6's smaller space compounds this], the compound
  Easy-per-candidate rate lands in the low tens of percent, i.e. a handful of candidates
  per keeper.
- **Falsified at ≥ 25.** Above that, "usable fraction at an affordable rate" is in doubt
  and the dig path earns reconsideration even if E1 holds — this is the *"expensive"* half
  of Rohan's rule firing independently of the *"unreliable"* (floor) half.
- **CP-SAT cost, diagnostic not a bar:** 6×6 uniqueness is far cheaper than 9×9 [prior:
  CLAUDE.md — 9×9 givens-free `countSolutions` 4–22 s is the EXPENSIVE population; 6×6
  in-loop calls are the ~9042-node population `SolverBudget.standard` was sized from]. CP-SAT
  should decide every 6×6 candidate in well under the 60 s cap with **zero cap hits**
  [prior: 12,000+ adjudications, zero cap hits across HY + sweep]. Any cap hit at 6×6 is a
  real finding.

### The affordability line

**E3's < 25 IS the affordability line for this run.** Below it, "generates fine
givens-free" is satisfied and the no-givens draw path is chosen. The line is set generously
loose (the central estimate is ~4–8) precisely so that clearing it is a clean "yes, ship
givens-free" and missing it is a genuine signal, not a boundary quibble.

---

## What each outcome BINDS (stated before the number, so the fork is not chosen post hoc)

| result | binds |
|---|---|
| **E1 held (Easy ≥15%) AND E3 held (<25/keeper)** | **6×6 Easy ships GIVENS-FREE.** Harness: one no-givens draw path for all three 6×6 tiers. The dig is 9×9-Easy-only. |
| **E1 falsified (rung-3 floor OR Easy <15%)** | 6×6 Easy takes the **dig-to-N path**; a **6×6 givens sweep reopens** (its own predict→measure→score to set 6×6 Easy's N). Harness gains a 6×6 dig arm. |
| **E1 held but E3 falsified (≥25/keeper)** | *"Expensive"* clause of Rohan's rule fires. Givens-free Easy grades fine but is dear — **flag to Rohan**; likely the dig path for affordability, but it is his call since the rule's "expensive" threshold is a judgment he owns, not one this doc sets by fiat. |
| **any Contradiction or gate failure** | **red run, no yield reported** — the seam is unsound; fix before any binding [prior: HY's "agreement first, yield second" load-bearing caveat]. |

---

## Sample size and the sample rule (pre-committed)

- **Size the run by KEEPER count**, not candidate count — the headline is a ratio whose
  relative uncertainty is ~1/√keepers [prior: HY and sweep stage-2 sizing]. Target **≥ 30
  graded-Easy keepers** so E1's share and E3's rate are stated as rates, not bounds.
- At the predicted ~25% Easy-of-uniques and a 6×6 unique rate plausibly ≳ 30%, **~400–500
  candidates** should clear 30 Easy keepers comfortably. If a coarse first look
  (order 100) already shows the shape cleanly — dense Easy band, no floor — that MAY
  suffice for the binary rule; widen to the keeper target before quoting E3 as a rate.
- **Fewer than 10 Easy keepers → report a BOUND, not a rate, and extend.** Report
  ±1/√keepers beside every yield.
- ⚠️ **Report VERDICT-FIRST** [prior: this session's step-1 charge, and repo house style]:
  the CP-SAT verdict split (unique / multiple / none / cap-hit) BEFORE the tier histogram.
  A tier histogram over a mis-adjudicated population is worthless; agreement gates the
  yield.

---

## The gates that license every number (agreement first)

Same discipline as HY and the sweep — **this prediction is worthless unless the gates
pass** [prior: `hard_yield_prediction.md` "THE LOAD-BEARING CAVEAT"]:

- **CP-SAT adjudication, NOT the Dart search** [prior: PG1 §"CHECK 3 MUST USE THE CP-SAT
  ADJUDICATOR"]. A Dart-search 6×6 adjudication is cheaper than 9×9 but is still the wrong
  authority and reintroduces the population CP-SAT was adopted to replace.
- **Cross-solver agreement:** every CP-SAT `UniqueSolution` must match the stored solved
  grid element-wise; the `Grader`'s completed board must match that same solution. Non-zero
  exit on mismatch; zero coverage fails too.
- **Tier is OURS** — the rung `Grader`, invariant #3. CP-SAT supplies uniqueness only, never
  tier.

---

## What would falsify the "ships givens-free" thesis (stated before the number)

The thesis is: *6×6 Easy grades Easy givens-free at a usable, affordable rate, so it needs
no dig.* Falsified by any of:

- a **6×6 rung-3 floor** (nothing grades below rung 3) — Easy structurally empty, the 9×9
  finding transfers after all;
- **Easy < 15% of uniques** — Easy too rare givens-free (E1);
- **≥ 25 candidates per Easy keeper** — Easy too expensive givens-free (E3);
- **any cap hit, Contradiction, or gate failure** — unsound seam, no number stands.

Each is a real possible outcome; the prior puts the total probability of any firing at
~10%. Recording them here, before the run, is what makes the result a score rather than a
story — and what keeps the harness fork (no-givens vs dig-to-N) from being chosen after the
numbers are seen.
