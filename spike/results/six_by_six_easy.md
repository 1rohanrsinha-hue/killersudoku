# 6×6-Easy Givens-Free Confirm — Result

**The measured outcome of the 6×6-Easy givens-free run.** Scored against the pre-registration
committed blind at `docs/six_by_six_easy_prediction.md` (commit `85e20d6`), which is **not**
edited in light of anything below.

Tooling: phase A `engine/tool/hard_yield_draw.dart` at `7b69131` (`--grid-size`, default 9 — the
ONLY change this run needed); phase B `spike/cpsat/run_hard_yield.py` + `model.py` **UNCHANGED**;
phase C `engine/tool/hard_yield_grade.dart` **UNCHANGED**. ⛔ **The dig was NOT carried** —
`givens_sweep_draw.dart` is not on this path. Whether 6×6 needs it at all is the question this
run answers.

⚠️ **DATA PROVENANCE — READ THIS BEFORE CITING ANY NUMBER BELOW.** Output lives under
`spike/runs/hard_yield/` and is **gitignored**. Every row regenerates from **seed 20260802**,
recorded in each file's own envelope, in under two seconds of pipeline wall clock. **This
document is the committed record of that run.**

⚠️ **A NOTE ON HOW THIS DOCUMENT IS ORGANISED.** All three bars **held**, and a **prior inside
one of them was falsified**. These are kept apart on purpose. **A held bar does not launder a
wrong prior**, and §6 states the miss at full size rather than resting on the pass.

---

## 0. The anchor — the arg surface did NOT perturb the 9×9 stream

`--grid-size` defaults to 9 so every hard-yield invocation is unchanged. **That was VERIFIED, not
asserted, BEFORE this run.**

The existing on-disk column `candidates_9x9_hard_s20260801_n20` — written on 2026-07-28 by the
pre-change tool — was regenerated twice into scratch paths (`hy_regen/default`, no `--grid-size`
at all; and `hy_regen/explicit9`) and diffed under a mask over the **eleven wall-clock fields**
phase A writes. **Both diffs printed nothing:**

- **baseline vs default — EMPTY**
- **default vs explicit-9 — EMPTY**

Both scratch files present, correct filenames, and **no `OVERWRITING` warning** — the baseline
was never written to and is not tracked in the first place.

⭐ **THE MASK WAS ITSELF AUDITED, because a loose mask would have hidden exactly the regression
the diff exists to catch.** Applied to a 22-line and a 4,002-line phase A file, it changed
**exactly eleven distinct keys on each and produced zero key-set breaks**: `startedAt`;
`gridBuildMs` and `partitionMs` per row; `gridBuildMsMedian`, `gridBuildMsP99`,
`partitionMsMedian`, `partitionMsP99`, `serializeMsMedian`, `serializeMsTotal`, `totalWallMs`,
`finishedAt` in the trailer. The 4,002-line file put 4,000 distinct puzzle payloads through the
regex and **nothing nested matched**.

⚠️ **THE AUDIT ALSO ASSERTS THE MASK NEITHER RENAMES NOR DROPS A KEY, and that assertion exists
because the FIRST version of the mask would have failed it.** That version substituted the KEY
rather than the value, which renames every masked field and collapses the trailer's seven
`…Ms…` keys into a single one under JSON parsing. It was caught while designing the check rather
than by running it — the assertion is there so the next such flaw fails loudly instead of
looking clean.

⚠️ **"Byte-identical" would have been the WRONG claim and a raw diff would have failed on 100% of
rows.** Phase A stamps eleven wall-clock fields that differ on every run of identical arguments.
The true and tested claim is **identical in every DETERMINISTIC field** — filename, candidate
ids, envelope parameters, puzzle payloads, and all trailer counts.

---

## 1. THE HEADLINE — 6×6 Easy ships givens-free, and the 9×9 rung-3 floor does NOT transfer

**23 of 85 uniques (27.1%) graded Easy givens-free, at 21.7 candidates per Easy keeper.** Both
bars cleared. The single sharpest falsification the prediction named — *a 6×6 rung-3 floor* —
**did not fire: 23 puzzles solved at rung 2.**

| | 9×9 (HY, `b5c83b5`) | **6×6 (this run)** |
|---|---|---|
| lowest rung any puzzle solved at | **3** | **2** |
| Easy keepers, givens-free | **0** of 1,364 uniques | **23** of 85 uniques |
| Easy share of uniques | **0%** | **27.1%** |

**The two grid sizes genuinely differ, and the difference runs in the direction the prediction
reasoned.** 9×9's Easy tier is structurally empty givens-free; 6×6's is the second most populous.
**The dig exists because of the 9×9 floor, and 6×6 does not have that floor.**

---

## 2. Phase B — CP-SAT verdicts (agreement gates the yield, so it is reported FIRST)

| adjudicated | UniqueSolution | MultipleSolutions | NoSolution | **cap hits** |
|---|---|---|---|---|
| 500 | **85 (17.0%)** | 415 (83.0%) | **0** | **0** |

| cpsat wall median | p99 | max | call (build+solve) median | batch wall |
|---|---|---|---|---|
| 0.0010 s | 0.0067 s | 0.0086 s | 0.0012 s | **0.812 s** |

**Zero cap hits**, continuing the streak across the hard-yield run and the givens sweep. The
slowest single adjudication in the run (`hy6x6easy/0004`) took **8.6 milliseconds** against a
60-second ceiling — roughly four orders of magnitude of headroom. **6×6 uniqueness is not a cost
centre.**

⚠️ **CP-SAT IS THE AUTHORITY ON UNIQUENESS AND SUPPLIES NOTHING ELSE.** Tier is ours, measured in
phase C by our own rung ladder on our own `CandidateGrid` (invariant #3). The Dart search was
never consulted for adjudication.

⚠️ **DIAGNOSTIC, NOT A GATE — the presolve probe reported a 4.1× time divergence**, and both
probe solves are excluded from the statistics above. **It bears on nothing here.** At a median of
1.0 ms per solve, a 4.1× ratio is a sub-10 ms absolute difference, which is the regime where
timer granularity and scheduler noise dominate ratios. Recorded because it printed, not because
it means anything.

---

## 3. Phase C — tier histogram among the 85 uniques

| beginner | easy | medium | hard | **stalled** | contradiction |
|---|---|---|---|---|---|
| **0 (0%)** | **23 (27.1%)** | **47 (55.3%)** | **6 (7.1%)** | **9 (10.6%)** | **0** |

**The modal tier is Medium; Easy is a real band, not a rarity.** Stalls are 10.6% — against
9×9's 63.8–100%, and comfortably inside the prediction's 0–35%.

**Expert is 0 STRUCTURALLY, not empirically.** `TierTable` clamps rungs 5–6 → Hard at 6×6 from a
single table entry, so no 6×6 puzzle can grade Expert. **Its zero is not a finding.**

⛔ **BEGINNER IS 0 AGAIN — AT THE THIRD INDEPENDENT POPULATION.** 0% givens-free at 9×9 (1,364
uniques), 0% at every N up to 16 givens with the dig (2,030 uniques), and now **0% givens-free at
6×6** (85 uniques). The mechanism is unchanged: rung 2 (in-cage singles) always fires before
rung 1 (combination math alone) can close a grid. **Beginner remains a `TierTable._byRung`
question for Amit — not a givens question and not a grid-size question — and this run adds a
third population saying so.**

---

## 4. SOLVED-rung histogram — the no-floor result, printed DIRECTLY

**The prediction required this table specifically**, so that *"no floor"* reads as a measurement
rather than an inference from a healthy Easy count.

**SOLVED — hardest rung REQUIRED (76 rows):**

| rung 1 | **rung 2** | rung 3 | rung 4 | rung 5 |
|---|---|---|---|---|
| 0 | **23** | **30** | 17 | 6 |

⭐ **23 PUZZLES SOLVED AT RUNG 2. THE RUNG-3 FLOOR IS ABSENT — DIRECTLY, NOT BY INFERENCE.** The
modal solved rung is 3 (Rule-of-45 single region, 30 of 76), with rung 2 immediately behind it.
At 9×9 both of those columns below rung 3 were empty across 1,364 uniques.

**Rung 1 is empty**, which is §3's Beginner result restated in rung terms: nothing was solved by
cage-combination math alone.

**Rung ↔ tier reconciliation.** The tier histogram comes from `grade()`'s verdict; the rung
histogram comes from the instrumented replica. Computed separately, and they agree **exactly, in
every cell**:

- rung 2 = 23 → **23 Easy** ✓
- rungs 3 + 4 = 30 + 17 = 47 → **47 Medium** ✓
- rung 5 = 6 → **6 Hard** ✓ (the 6×6 clamp maps rungs 5–6 → Hard from one `TierTable` entry)

**76 solved rows checked, 0 rung disagreements.** The instrumented replica has not drifted from
`Grader.grade`.

**STALLED — hardest rung REACHED, and cells still empty (9 stalls):**

| rung 2 | rung 3 | rung 4 | rung 5 | below ladder top | cells empty (of 36) |
|---|---|---|---|---|---|
| 1 | 0 | 6 | 2 | **7 of 9 (77.8%)** | **median 30, min 16, max 36** |

⚠️ **n = 9. EVERY FIGURE IN THIS TABLE IS A BOUND, NOT A DISTRIBUTION.** Reported because a
silent omission would be a claim.

**The 6×6 stall signature is WIDER than 9×9's, and that is a real difference.** At 9×9 stalls
were uniformly barely-started (median 78–80 of 81 empty, a 96% floor). Here the median is 30 of
36 (83% empty) but the range spans **max 36 — a grid where the entire ladder fired nothing at all
— down to min 16**, a puzzle 56% complete before it stopped. 9×9 had no near-miss end to its
distribution; 6×6 has one. **On nine rows this is a signal to check at scale, not a finding.**

⛔ **THE STALL RUNG REMAINS UNATTRIBUTABLE BY CONSTRUCTION.** At a stall every rung has just been
attempted and every one failed, so no rung was "being attempted"; `Grader.grade` returns
`const Stalled()`, a class with no fields. Carried from the hard-yield run and the givens sweep
unchanged.

---

## 5. Cross-solver gates — all green

- **85 / 85** CP-SAT `UniqueSolution` results **cell-identical** to the stored solved grid
- **76 / 76** `Grader` completed boards identical to that same solution
- **0 Contradictions**, **0 cap hits**, **0 rung disagreements**
- **Geometry confirmed 6×6** — phase C derived a **36-cell** board from the payloads themselves,
  never from a literal (invariant #4)

**Agreement first, yield second.** Any red here and no number above would stand.

**Phase A draw accounting (500 rows):** 500 written of a 500 target, 5 warmup, statistics over
495, **501 draw attempts, 1 partition rejected (0.2%), 501 solved grids built**, grid-build
median **1.064 ms**, total wall **600.682 ms**. The identity holds: 501 attempts = 500 written +
1 rejected, and one fresh solved grid per attempt (`--partitions-per-grid 1`), so this is the
fresh-grid population and not an amortized one.

**Measured pipeline cost, per row:** phase A ~1.2 ms, phase B ~1.6 ms. For comparison, 9×9
phase A ran ~15 ms and its Easy arm ~11 ms per row in phase B. ⛔ **NO VOLUME PROJECTION IS MADE
HERE — this is a measurement, not a pool build.** PG3 sizes the run.

---

## 6. Affordability — E3 clears, and the prior underneath it is FALSIFIED

**21.7 candidates per graded-Easy keeper (500 / 23), ±21% (1/√23).** Against the **< 25** bar:
**HELD.** (The denominator is all 500 adjudicated rows including the 5 warmup — warmup is
excluded from *timing* statistics only, never from the population.)

⚠️ **AND IT MUST BE READ AS A BARE PASS, NOT A CONFIRMATION.** The prediction's central estimate
was **~4–8**. Actual is **21.7 — roughly 3× that** — sitting inside the bar's own uncertainty
edge (~17.2–26.3). **It clears because the bar was set loose, and the prediction said so in
advance** (*"set generously loose … so that clearing it is a clean yes"*) — **not because the
estimate was good.**

**Where the miss comes from — the unique rate, and this is a FALSIFIED PRIOR:**

| quantity | prediction | measured | verdict |
|---|---|---|---|
| Easy share of uniques | ~25% | **27.1%** | good |
| 6×6 unique rate | *"plausibly ≳30%"*, **HIGHER than 9×9's 20.5%** | **17.0%** | ❌ **FALSIFIED — it is LOWER** |

17.0% against 9×9 Easy's 20.5% is **lower by ~2.1 standard errors** (SE ≈ 1.7 pp at n = 500) — a
real difference on this sample rather than noise, though not a chasm. ⚠️ **It is NOT a paired
comparison**: different geometry, different seed, different partitioner pressure. The direction
is what was predicted and what failed.

⛔ **AND A SECOND, SEPARATE DEFECT: THE CENTRAL ESTIMATE DID NOT FOLLOW FROM ITS OWN STATED
INPUTS.** ~25% Easy × ≳30% unique = **7.5%** compound, i.e. **~13 candidates per keeper — not
4–8.** The prediction described 7.5% as *"low tens of percent"* (it is below ten) and then
converted that to *"a handful"*. **Two roundings, both favourable, compounding.** The measured
compound is **4.6%** (23 / 500). So ~4–8 was optimistic **twice over**: once in a prior this run
falsified, and once in arithmetic the run did not need to touch.

⚠️ **THE DENSITY ARGUMENT SPLIT, AND ONLY HALF OF IT HELD.**

- *"6×6 is denser, so low rungs fire EARLIER"* — **HELD, decisively.** No rung-3 floor; rung 2
  populated with 23 keepers.
- *"…and denser means MORE often uniquely determined"* — **FALSIFIED.** 17.0% against 9×9's
  20.5%.

⭐ **DENSITY HELPS THE LADDER FIRE; IT DOES NOT RAISE THE UNIQUE RATE.** Recording this is the
point: **the same sentence produced the run's best call and its worst**, and only measuring both
halves separated them.

---

## 7. SCORING against the locked prediction (`85e20d6`)

| bar | prediction | result | verdict |
|---|---|---|---|
| **E1** | Easy ≥ 15% of uniques; **no rung-3 floor** | **27.1%**; rung-2 population = 23 | ✅ **HELD** |
| **E2** beginner | ~0% (band 0–3%) | **0%** | ✅ **HELD** |
| **E2** easy | ~25% (band 15–55%) | **27.1%** | ✅ **HELD** |
| **E2** medium | ~45% (band 25–65%) | **55.3%** | ✅ **HELD** |
| **E2** hard | small (band 0–15%) | **7.1%** | ✅ **HELD** |
| **E2** stalled | modest (band 0–35%) | **10.6%** | ✅ **HELD** |
| **E2** contradiction | **0** | **0** | ✅ **HELD** |
| **E3** | < 25 candidates per Easy keeper | **21.7** (±21%) | ✅ **HELD** — read §6 |
| **headline call** | ~90% that 6×6 Easy ships givens-free | it does | borne out |

**All six E2 rows landed in band.** The headline was a **probability, not a bar** — it is
recorded as *borne out*, never as *passed*, because a probability has no threshold to clear.

⚠️ **THE PROJECTION BLOCK PHASE C PRINTS IS NOT CITED ANYWHERE IN THIS DOCUMENT.** It reads
`kPoolTargets`, whose `'easy': 1500` is stale (Easy is 4,000, final) and which is not grid-size
aware at all. It feeds **no** number here — rows-per-keeper is computed independently of it.
**The `kPoolTargets` fix remains its own OWED code commit and was deliberately kept out of this
chain.**

---

## 8. The 9×9 profile inversion does NOT transfer to 6×6

The prediction explicitly declined to assume it (§*"Why 9×9's answer does NOT transfer"*, point
3). **Measured: it does not hold at 6×6.**

| draw | Easy keepers | Medium | Hard |
|---|---|---|---|
| 9×9 Easy profile (hard-yield) | **0** | 196 | **101** |
| **6×6 Easy profile (this run)** | **23** | 47 | **6** |

At 9×9 the Easy profile is where **Hard** puzzles come from and Easy is empty. At 6×6 the same
profile produces a real Easy band and **Hard is the smallest graded tier.** The anti-correlation
is a **9×9-scale phenomenon**, and the mechanism is consistent with the one already documented:
at 9×9, sparser cages underdetermine an 81-cell grid so the uniqueness gate kills them; 36 cells
under 2×3 boxes are not sparse enough for that effect to dominate.

⛔ **DO NOT CARRY "DRAW EASY TO GET HARD" TO 6×6.** The standing production instruction for the
profile inversion is 9×9-only. **Profile names still describe the BIAS APPLIED, not the TIER
PRODUCED** — that part is unchanged at both sizes.

---

## 9. THE FORK THIS BINDS — stated here, acted on in step 2

The prediction fixed the mapping **before any number existed**: *E1 held AND E3 held → 6×6 Easy
ships GIVENS-FREE.*

⭐ **BOTH HELD. 6×6 EASY SHIPS GIVENS-FREE.**

- **One no-givens Easy-profile draw path for all three 6×6 tiers** — Easy, Medium and Hard.
- **The dig is 9×9-Easy-only.** No 6×6 dig arm.
- **No 6×6 givens sweep.** That branch is closed **by measurement, not by preference.**
- **9×9 Easy is unchanged at N=12 givens.** Nothing in this run touches it.

⛔ **STATED, NOT ACTED ON.** Step 2 (harness architecture) implements it. **No harness code
changes ride on this commit.**

---

## What this run settled, and what it did not

**Settled:**

- **6×6 Easy is buildable givens-free**, at 21.7 candidates per keeper and ~2.8 ms of pipeline
  per candidate.
- **The 9×9 rung-3 floor is 9×9-specific.** It does not transfer to 6×6, and it was the whole
  reason the dig exists.
- **The profile inversion is 9×9-specific.**
- **The cross-solver seam holds at 6×6** — 85 adjudications, 0 cap hits, 85 solutions
  cell-identical, 76 boards identical, 0 rung disagreements.
- **`--grid-size` carries the draw path to 6×6 with no other change**, and provably without
  perturbing the 9×9 stream (§0).

**Not settled:**

- **Beginner**, now 0% in a third independent population. Not a givens question, not a grid-size
  question — a `TierTable._byRung` question for Amit.
- **6×6 Medium and Hard yield rates.** This run drew the **Easy profile**; its 47 Medium and 6
  Hard keepers are **byproducts of that draw, not measured rates for those tiers.** ⛔ Do not
  quote them as such.
- **Whether 21.7 per keeper holds at scale.** This is a 500-row sample; PG3 confirms.
- **The wider 6×6 stall distribution** (one grid where nothing fired, one 56% complete) — n = 9,
  a signal to watch, not a result.
- **Which rung would unblock a stall** — unattributable by construction; only an implementation
  answers it.
