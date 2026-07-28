# Hard-Yield Run — Result

**The measured outcome of the HY series, stages 1 and 2.** Scored against the
pre-registration committed blind at `docs/hard_yield_prediction.md` (commit
`17f3246`), which is **not** edited in light of anything below.

Tooling: `535048b` (phase A), `503a4e0` (phases B and C), `32202de` (HY5 — CLI arg
surface, off-target labelling), `21b15aa` (HY6 — rung histogram). Data lives under
`spike/runs/` and is gitignored; every row is regenerable from the seed in its own
envelope.

⚠️ **A NOTE ON HOW THIS DOCUMENT IS ORGANISED.** The run produced both a
**falsification** of several predicted bars and a **separate, better-than-expected
finding** about where Hard puzzles actually come from. These are kept apart on
purpose. The good news does not rescue the failed bars, and no bar below is
re-scored in light of it.

---

## 1. THE HEADLINE — the profile inversion

**Every Hard 9×9 keeper this run produced came from a draw labelled EASY.**

| draw profile | Hard keepers | Medium keepers | Easy keepers | Beginner keepers |
|---|---|---|---|---|
| **Easy** | **101** | **196** | 0 | 0 |
| **Medium** | 8 | 12 | 0 | 0 |
| **Hard** | **0** | **0** | 0 | 0 |

*(n = 4,000 candidates per arm; keepers are uniques that graded to a tier.)*

**The mechanism, and it is the design working as documented rather than a bug.** The
Hard profile draws larger cages (mean 3.77 cells vs Easy's 2.45), which means *fewer*
cages and *fewer* cage-sum constraints over the same 81 cells. That makes a partition
**less likely to be uniquely determined** — 3.4% unique vs Easy's 20.5% — and does
**not** make it harder. Difficulty is the hardest technique **required** (invariant
#3); a sparsely-constrained grid is **underdetermined, not difficult**.
Underdetermined partitions are rejected by the uniqueness gate; they never reach the
grader to be graded hard.

`CageSizeProfile`'s own class doc says this in advance: *"the profile BIASES; the
grader DECIDES"*, and warns that *"reading it as 'big cages mean Hard' inverts the
design."* **That inversion is now measured, and at 9×9 it is total** — the Hard
profile's Hard yield is zero.

⚠️ **The practical consequence: to produce Hard 9×9 puzzles, draw with the EASY
profile.** The profile names describe the *bias applied*, not the *tier produced*, and
at 9×9 the two are anti-correlated.

---

## 2. Phase B — uniqueness verdicts

n = 4,000 per arm, **paired seed 20260801**, CP-SAT time cap 60 s, all gates green,
**zero cap hits in any arm**.

| draw | unique | rate | CP-SAT median | max | batch |
|---|---|---|---|---|---|
| Easy | 821 / 4,000 | **20.5%** | 0.0045 s | 0.137 s | 45 s |
| Medium | 406 / 4,000 | **10.2%** | 0.0295 s | 1.53 s | 182 s |
| Hard | 137 / 4,000 | **3.4%** | 0.106 s | 7.91 s | 901 s |

**A clean monotone gradient in both directions**: sparser cages → fewer uniques *and*
more expensive adjudication (20× median, 20× batch, Easy → Hard). Both follow from the
same cause — fewer constraints means a larger search space, which is slower to exhaust
and less likely to contain exactly one solution.

⚠️ **THE PAIRED DESIGN, AND HOW TO JOIN IT.** All three arms share seed 20260801, and
`SolvedGridBuilder.build` runs **before** the profile is consulted — so the three arms
drew **byte-identical solved grids** and differ only in partitioning. This is a
controlled comparison, not three independent samples, and it is **not** the spike
corpus's one-grid proxy: there are 4,000 distinct grids per arm, the same 4,000 in
each. **PAIR BY `gridSeed`, NEVER BY ROW POSITION** — partition rejection rates differ
by profile (Easy tolerates one surviving singleton; Medium and Hard tolerate none), so
row *k* of two files can come from different grids.

---

## 3. Phase C — tier histograms among the uniques

Cross-solver gates green in all arms: Easy **297/297**, Medium **20/20**, Hard **0/0**
(empty-set-correct — the zero-coverage guard correctly does not fire when there were no
solved rows to cover). **Zero Contradictions anywhere.**

| draw | uniques | beginner | easy | medium | hard | **STALLED** |
|---|---|---|---|---|---|---|
| Easy | 821 | 0 | 0 | 196 | 101 | **524 (63.8%)** |
| Medium | 406 | 0 | 0 | 12 | 8 | **386 (95.1%)** |
| Hard | 137 | 0 | 0 | 0 | 0 | **137 (100.0%)** |

**Stalls dominate every arm and worsen monotonically with cage size: 63.8 → 95.1 →
100.0%.** Across all three arms: **12,000 candidates → 1,364 uniques → 317 gradeable
keepers and 1,047 stalls.**

**Zero Beginner and zero Easy keepers from 1,364 uniques**, in any arm, at any profile.

---

## 4. HY6 — rung histograms, and the number that decides the rung-6 question

**SOLVED — hardest rung REQUIRED:**

| draw | rung 1 | rung 2 | rung 3 | rung 4 | rung 5 |
|---|---|---|---|---|---|
| Easy | 0 | 0 | 21 | 175 | 101 |
| Medium | 0 | 0 | 2 | 10 | 8 |
| Hard | — | — | — | — | — |

**Nothing solved below rung 3, in any arm.** Under `TierTable._byRung` (0–1 →
beginner, 2 → easy, 3–4 → medium, 5 → hard), that makes Beginner and Easy
**structurally empty by mechanism, not by sampling luck** — no puzzle *required* a
technique easy enough to grade there.

**STALLED — hardest rung REACHED before the ladder stopped firing:**

| draw | rung 1 | rung 2 | rung 3 | rung 4 | rung 5 | below ladder top |
|---|---|---|---|---|---|---|
| Easy (524) | 11 | 2 | 15 | 274 | 222 | **57.6%** |
| Medium (386) | 38 | 0 | 44 | 159 | 145 | **62.4%** |
| Hard (137) | 38 | 0 | 24 | 44 | 31 | **77.4%** |

### ⛔ THE DECISIVE NUMBER — cells still empty at the stall

**Median 78 (Easy), 79 (Medium), 80 (Hard) — of 81.**

**Stalls are not near-miss puzzles. They are barely-started puzzles.** The entire
ladder, rungs 1 through 5, collectively placed **one to three digits** before no
technique could fire again.

**This kills the rung-6 hypothesis.** HY6 was built to separate *"Hard needs
recalibration"* from *"Hard genuinely needs rung 6 (chains)"*. Chains operate on a
constrained candidate lattice; there is no such lattice here. A rung that finishes a
grid with 78 of 81 cells still empty is not rung 6 — and the majority of stalls
(58–77%) did not even reach the top of the existing ladder, so they stopped for want of
something *below* rung 6, not above it.

HY6's output labels reached-rung and cells-remaining as **proxy signals**, with the
caveat that stalling at the ladder top is *consistent with* "the next rung would finish
it" and **consistent is not demonstrated**. The cells-remaining figure resolves that
ambiguity in the negative.

⚠️ **STALL RUNG: UNATTRIBUTABLE, 0 of 1,047, BY CONSTRUCTION — a result, not a gap.**
At a stall, every rung in the ladder has just been attempted and every one failed, so
no rung was "being attempted". `Grader.grade` returns `const Stalled()`, a class with
no fields, so nothing is recoverable from it either. The rung that would unblock a
stall lies above the ladder top, and **which one cannot be known without an
implementation of it to test against.** Re-grading the same data can never answer it;
only building rung 6 and re-running can. **That constraint survives this run and
governs how the rung-6 decision can be made at all.**

---

## 5. Rung ↔ tier reconciliation — independently derived, agreeing to the unit

The tier histogram comes from `grade()`'s verdict; the rung histogram comes from HY6's
instrumented re-run of the same ladder. They are computed separately and must agree:

- **Easy draw:** 21 (rung 3) + 175 (rung 4) = **196 Medium** ✓ · 101 (rung 5) = **101
  Hard** ✓
- **Medium draw:** 2 + 10 = **12 Medium** ✓ · 8 = **8 Hard** ✓

**Exact, in every cell.** HY6's per-row agreement check — outcome always,
`hardestReached` against `hardestRung` on every solved row — passed on all 317 solved
rows and all 1,047 stalls, with zero disagreements. The instrumented replica has not
drifted from `Grader.grade`.

---

## 6. SCORING against the locked prediction (`17f3246`)

⚠️ **The prediction's numeric bars are bound to the HARD-PROFILE draw** — its own text
reads *"the run adjudicates freshly-drawn 9×9 Hard-profile partitions"*. Easy and
Medium are **new measurements the prediction does not numerically bind**, and are
reported in §2–§4 as measurements, never scored against bars written for a different
profile.

| bar | prediction | Hard-profile result | verdict |
|---|---|---|---|
| **B1a** | zero cap hits | 0 in every arm, both stages | **HELD** |
| **B1b** (median) | median < 0.15 s | 0.106 s | **HELD** |
| **B1b** (p99) | p99 < 2 s | not reported; max 7.91 s | ⚠️ **UNSCORED** |
| **B1c** | unique 10–25% (stage 2) | **3.4%** | **FALSIFIED** |
| **B2a** | zero Contradictions | 0 in every arm | **HELD** |
| **B2b** | Hard 5–40% of uniques | **0 of 137 = 0%** | **FALSIFIED** |
| **B2c** | Stalled 5–45%, "not dominant" | **100%**, dominant | **FALSIFIED** |
| **B2d** | Beginner ~0% (0–2%) | 0% | **HELD** |
| **headline** | < 100 candidates per graded-Hard keeper | zero keepers | **N/A — no rate exists** |

**B1b is recorded as half-scored, deliberately.** The bar named two quantities and only
one was measured. Max is not p99, and a 7.91 s max means the p99 half cannot be assumed
to have held. Reporting B1b as "HELD" would claim a measurement that was not taken.

### ⚠️ CRITICAL — the ~40 figure does NOT make the headline bar pass

The Easy-profile draw yields **~40 candidates per graded-Hard keeper** (4,000 / 101).
That number is **below** the headline bar's threshold of 100.

**It does not make the bar pass, and must never be recorded as doing so.** The bar was
bound to the **Hard-profile** draw, where the quantity is **undefined — zero keepers, so
there is no rate to compute.** The ~40 comes from a draw the prediction never
contemplated.

**The honest statement is: the bar is N/A, and separately, a measurement the prediction
does not bind would have cleared it.** Scoring the Easy draw against a Hard-profile bar
would be retroactive re-scoring — selecting, after seeing the numbers, whichever arm
makes a failed prediction look successful. That is precisely what the blind
pre-registration exists to prevent, and the temptation is strongest exactly here, where
the falsified prediction and the favourable measurement sit side by side.

**Four bars stand falsified. That is the result.** The Easy-draw finding is a
*different* result, in §1 and §7.

---

## 7. The revised pool picture

### Medium and Hard are buildable — via an Easy-profile production draw

| tier | candidates per keeper (Easy draw) | uncertainty (±1/√keepers) |
|---|---|---|
| Hard | **~40** (4,000 / 101) | ±10% |
| Medium | **~20** (4,000 / 196) | ±7% |

**Projection to the v1 targets** — an extrapolation, not a measurement:

- 4,000 Hard needs **~158,000 candidates** (band ~142k–174k at ±10%)
- The same run over-delivers Medium (~7,800 against a 4,000 target)
- At Phase A ~15 ms + Phase B ~11 ms per candidate: **~70 minutes single-threaded**,
  less when sharded

⚠️ Inherits CLAUDE.md's standing caveat: the tier→volume mapping is recorded
**positionally as given** and is not independently confirmed — verify before PG3's run.

⚠️ **The Medium-profile draw is strictly worse and should not be used**: ~500
candidates per Hard keeper (n = 8, ±35%) against the Easy draw's ~40. Its keeper counts
are too small to state as rates and are reported as counts.

### Easy and Beginner are UNREACHABLE givens-free at 9×9

Zero keepers from **12,000 candidates and 1,364 uniques**, with the mechanism visible in
§4: **nothing solves below rung 3**, and Beginner (rungs 0–1) and Easy (rung 2)
therefore have no source.

**This is a product decision, not a bug**, and it is the same shape as the 6×6 Beginner
finding already routed to Amit — now one tier wider and at the other grid size. The
agreed pool scope includes **Easy 1,500**, and that line is currently unbuildable. The
levers are the ones CLAUDE.md already names: **a few givens for the easier tiers**, or
**recalibrating `TierTable._byRung`** so the existing rung-3/rung-4 population maps
lower. Both change what the app ships, so neither is an engineering call.

---

## What this run settled, and what it did not

**Settled:**

- CP-SAT decides the real fresh-grid population cleanly — zero cap hits across 12,100
  adjudications in both stages. The adoption is vindicated on its own terms.
- Verification was **never** the binding constraint.
- Hard 9×9 is reachable **now**, under the current `TierTable`, with no new rung — from
  the Easy profile.
- Stalls are barely-started grids, so **rung 6 is not the unlock** for the stalled
  population.

**Not settled:**

- Which rung *would* unblock a stall — unattributable by construction; only an
  implementation answers it.
- Whether Easy/Beginner ship at 9×9 at all, and by which lever. **Amit's call.**
- B1b's p99 half, which was never measured.
