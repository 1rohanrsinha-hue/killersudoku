# Hard-Yield Run — Prediction (pre-measurement, blind)

**Committed BEFORE any Phase B adjudication has run.** No verdict histogram has
been produced. This document is written against priors only — the spike's
proxy-corpus verdict distribution and PG0's fresh-grid abandonment tail — and is
scored against the run afterward, never composed once a number is visible. This
is the discipline of `spike/corpus/README.md` §7, applied to the adoption run.

Provenance of every figure below is stated inline as **[prior: …]**. Anything not
traceable to a prior that predates Phase B is a defect in this document.
References are symbolic, never by line number — line numbers rot, and this
document is meant to be read long after the run.

**It lives in `docs/`, not `spike/`, deliberately:** a scored pre-registration
must outlive the throwaway spike directory.

---

## What this run measures, and the two bars

The run adjudicates freshly-drawn 9×9 Hard-profile partitions (fresh solved grid
per candidate — PG0's real population, **not** the spike's one-grid proxy) and
grades the uniques with our own `Grader`. Two separate falsifiable claims:

- **Bar 1 — the CP-SAT verdict split** (Unique / Multiple / None / CpSatAbandoned)
  on the real fresh-grid population. **This is the load-bearing bar.** The spike
  validated CP-SAT on the *proxy* corpus; it did **not** confirm it on PG0's real
  generator population. That confirmation is this run's job, and this bar is where
  it is scored.

- **Bar 2 — the graded-tier split among the uniques** (Beginner / Easy / Medium /
  Hard / Stalled / Contradiction), including the **Stalled share as a first-class
  yield number**. This bar produces the headline: candidates per graded-Hard
  keeper.

## Which bar each stage scores

- **Stage 1 (n = 100, the existing wiring file): COARSE.** It can resolve *only*
  the gross shape — does CP-SAT decide this population at all, is the unique rate
  in the right order of magnitude, are there cap hits. At n=100 the counts are
  small and their bands are wide. Bar 1 is scored here at low resolution; Bar 2 is
  scored only weakly (few uniques → few graded rows).
- **Stage 2 (n sized for ~30–50 graded-Hard keepers): TIGHT.** The headline
  (candidates-per-Hard) is scored here, with relative uncertainty ~1/√keepers. Bar
  1 is re-scored at higher resolution.

A prediction falsified at **stage 1** is a strong result — the population behaved
outside the coarse band on the first look. A prediction that survives stage 1 but
fails **stage 2** is a resolution the small sample could not see.

---

## BAR 1 — CP-SAT verdict split on the fresh-grid population

**Predicted, of all adjudicated candidates:**

| verdict | predicted share | band (stage 1, n=100) | band (stage 2) |
|---|---|---|---|
| **Unique** | ~15% | 5–30% | 10–25% |
| **Multiple** | ~85% | 65–92% | 72–88% |
| **None** | ~0% | 0–3% | 0–2% |
| **CpSatAbandoned** (cap hit) | **0** | **0** (any hit is a finding) | **0** |

**Falsifiable bars:**

- **B1a — decisiveness: ZERO cap hits across the whole run** at the 60 s ceiling.
  Even one `CpSatAbandoned` on this population is a real finding against the
  thesis that CP-SAT resolves the fresh-grid population as cleanly as the proxy.
- **B1b — median CP-SAT solve < 0.15 s; p99 < 2 s.** Deliberately slacker than the
  proxy's 0.084–0.086 s max **[prior: `spike/results/phase2_tail_timing.md`]**,
  because this is a new population — a miss here is a finding, not a tuning issue.
- **B1c — Unique share in 5–30% (stage 1), 10–25% (stage 2).** Below 5% at stage 2
  makes Hard genuinely hard to reach and shifts the plan toward S-d / fork 3; above
  30% would be a pleasant surprise worth understanding.

**Rationale.** The spike's proxy corpus returned 6 givens-free uniques of 43
adjudicated **[prior: `spike/corpus/README.md` §5 and §8 Limitations — B/00, B/04,
B/05, B/11, C/00, C/19]**, ~14%, with ~23% censored by *our* engine (the tail
CP-SAT then decided). A random Hard-profile 9×9 partition, once solved, is much
more often ambiguous than unique — most cage layouts admit multiple fillings — so
a low-double-digit unique rate and a large Multiple majority is the expected
shape. `None` should be ~0: every candidate carries a stored solved grid the sums
came from, so at least one solution provably exists; a `None` verdict would be a
model or geometry bug, which the cells-match gate is there to catch. Zero cap hits
is predicted because on the proxy CP-SAT decided the entire censored tail in
<0.09 s **[prior: `spike/results/phase2_tail_timing.md`]** — the diagnosis was
that PG0's failure was slow *search*, not near-ambiguous puzzles, and propagation
is exactly what CP-SAT brings. That diagnosis is what is on trial here against the
real population.

## BAR 2 — graded-tier split among the uniques

**Predicted, of the UniqueSolution candidates only:**

| outcome | predicted share of uniques | band |
|---|---|---|
| **Hard** | ~20% | 5–40% |
| **Medium** | ~35% | 20–55% |
| **Easy** | ~25% | 10–45% |
| **Stalled** (unique, above our ladder) | ~20% | 5–45% |
| **Beginner** | ~0% | 0–2% |
| **Contradiction** | **0** | **0** (any is an engine bug) |

**Falsifiable bars:**

- **B2a — ZERO Contradictions.** A contradiction on a CP-SAT-proven-satisfiable
  puzzle is an engine bug (a sound elimination cannot empty a cell on a satisfiable
  puzzle). Phase C hard-fails on it. Predicting zero is predicting the engine is
  sound across the seam.
- **B2b — Hard is a MINORITY of the uniques but non-trivial: 5–40%.** Below ~5%,
  Hard is rare enough that the keeper multiplier balloons; the wiring stage surfaces
  that cheaply. ⚠️ **This band is set from the reasoning below, NOT from the 6×6
  histogram** — see the caveat on that prior.
- **B2c — Stalled is a real, non-zero share (5–45%), NOT ~0 and NOT dominant.**
  Rung 6 is absent, so any unique needing chains stalls by design **[prior:
  `KillerGenerator.generate`'s `stats.stalled++` — "needs guessing — never
  servable"; CLAUDE.md's rung ladder, rung 6 deferred]**. A near-zero Stalled share
  would be a surprise; a dominant one would mean most unique 9×9 puzzles are above
  our ladder, which materially reduces usable yield and is itself a finding.
- **B2d — Beginner ~0% (0–2%).** Beginner means `hardestRung <= 1`: cage-combination
  math alone completes the grid, which essentially never happens givens-free
  **[prior: CLAUDE.md — "BEGINNER IS UNREACHABLE WITHOUT GIVENS", Open items for
  Amit: 345 unique and deduction-solvable puzzles, ZERO graded Beginner]**. Phase C
  prints a row for every `Difficulty` value, so this bar exists to keep that row
  predicted rather than unaccounted.

**Rationale.** Difficulty is the hardest technique *required* (invariant #3), and a
Hard profile *biases* toward Hard without *deciding* it — most Hard-profile draws,
once solved, need only Easy/Medium technique, so Hard is a minority even among
uniques.

⚠️ **THE 6×6 HISTOGRAM IS DIRECTIONAL SUPPORT ONLY, AND ITS NUMBER MUST NOT BE READ
AS SETTING B2b.** CLAUDE.md records 185 Medium / 152 Easy / 8 Hard of 345 **[prior:
CLAUDE.md — "BEGINNER IS UNREACHABLE WITHOUT GIVENS", Open items for Amit]**. That
run **requested Beginner**, so `CageSizeProfile.forDifficulty` drew it with the
**BEGINNER profile** — it is a statement about Beginner-profile draws on 6×6, not
about Hard-profile draws on 9×9. Its 8-of-345 (**2.3%**) therefore sits *below*
B2b's 5% floor, and citing it as support for the 5–40% band would be citing a
number that predicts the band's own falsification. It supports exactly one claim —
**"the profile biases, the grader decides, and Hard is a minority even among
uniques"** — and is a **weak lower anchor**, nothing more.

Stalled is predicted meaningful-but-not-dominant because rung 6's absence removes
exactly the chain-needing puzzles, which are a real but not majority slice at 9×9.

---

## THE HEADLINE — candidates per graded-Hard keeper

Derived, not independently predicted: it is Bar 1's Unique share × Bar 2's Hard
share, inverted.

- **Predicted: < 100 candidates per graded-Hard keeper.** At ~15% unique × ~20%
  Hard-of-uniques ≈ 3% Hard, that is **~33 candidates per Hard keeper** central
  estimate; **100 is ~3× slack** on that figure. ⚠️ **The bar is derived from THIS
  document's own predicted shares, not imported from any prior run** — no
  measurement of a Hard keeper rate exists yet.
- **Falsifiable bar: < 100.** **≥ 100 is a falsification** — it would mean fast
  verification did not improve the effective yield, because the rarity was
  wrong-tier grading (which CP-SAT does not touch), not abandonment (which it does).
- ⚠️ **PG0 IS CITED QUALITATIVELY ONLY, AND DELIBERATELY CARRIES NO NUMBER INTO THIS
  BAR.** Under brute force, **two of three seeds never accepted a 9×9 Medium at all,
  having spent ≥59 and ≥94 attempts when the clock stopped them** **[prior: CLAUDE.md
  — the PG0 row in the S–T table]**. The one seed that did accept recorded a
  multiplier of 27, and CLAUDE.md explicitly disowns it as *"an outlier, not an
  estimate."* Two further reasons no PG0 figure may become this bar: it measured
  **Medium**, not Hard, so it is a different quantity; and an attempts-per-accepted
  count from a loop that rejects wrong-tier puzzles is not comparable to a
  candidates-per-keeper count from a batched pipeline that keeps them. The contrast
  is qualitative: **brute force largely did not finish; this run predicts it
  finishes and keeps the byproducts.**
- **Sample rule, pre-committed:** fewer than 10 Hard keepers in a stage → report a
  **bound**, not a rate, and extend. Report ±1/√keepers beside every yield.
  ⚠️ **STAGE 1 TRIPS THIS RULE BY DESIGN, and that is expected rather than a miss:**
  at ~15 uniques from 100 candidates and ~20% Hard-of-uniques, stage 1 yields ~3
  Hard keepers — below the threshold. **That is precisely why stage 2 is sized off
  the UNIQUE count, not the Hard count.** A bound-only stage-1 headline is the
  predicted outcome.

**Projection (extrapolation, NOT a measurement).** At ~33 candidates/keeper, 4,000
Hard ≈ 132,000 candidates. At Phase A ~15 ms/candidate **[prior: commit `535048b`'s
HY1 wiring run — gridBuild median 15.0 ms, partition median 0.08 ms, warmup
excluded]** plus Phase B <0.15 s/candidate, that is dominated by verification:
~132,000 × ~0.1 s ≈ **~3.7 hours single-threaded, under an hour across 4 shards** —
Hard *included*, Easy and Medium as byproducts (at the predicted shares, 132,000
candidates yield ≈4,950 Easy and ≈6,930 Medium, both above their targets).
⚠️ Inherits CLAUDE.md's caveat: the tier→volume mapping is positional-as-given and
unconfirmed — verify before PG3's run.

---

## THE LOAD-BEARING CAVEAT — agreement gates everything

**This prediction is worthless unless the correctness gates pass.** A CP-SAT verdict
this run cannot corroborate is not a verdict, and a fast wrong answer is worse than
a slow one. Two gates license every number above:

- **Phase B:** for every `UniqueSolution`, CP-SAT's solution must equal the stored
  solved grid the cage sums came from. Non-zero exit on mismatch; zero coverage
  fails too.
- **Phase C:** the `Grader`'s completed board must equal that same stored solution,
  element-wise. Same discipline as `KillerGenerator`'s cross-solver `StateError`.

If either gate fails, **no yield is reported** — the run is red and the histogram is
not to be trusted. Agreement first, yield second. This is the spike's "agreement
first, speed second" (§7 caveat), carried to the adoption run.

## What would falsify the thesis (stated before the number exists)

The thesis is: *CP-SAT resolves the real fresh-grid population as decisively as it
did the proxy, and fast verification makes the Hard pool buildable in process-hours.*
It is falsified by any of:

- **any cap hit** (B1a) — the population contains cases CP-SAT cannot decide in 60 s;
- **Unique < 5% at stage 2** (B1c) — verification is fine but uniques are too rare;
- **Hard < 5% of uniques** (B2b) or **Stalled dominant** (B2c) — the rarity is
  wrong-tier/above-ladder, which CP-SAT does not fix, and the headline breaks;
- **≥ 100 candidates/keeper** — fast verification did not improve effective yield;
- **any Contradiction or gate failure** — the seam is unsound and no number stands.

Each is a genuine possible outcome. Recording them here, before the run, is what
makes the eventual result a score rather than a story.
