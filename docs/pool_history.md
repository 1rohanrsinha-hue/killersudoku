# pool_history.md — the PG1–PG4 gate records

⚠️ **RELOCATED HISTORY, NOT NEW WRITING.** Everything below §1 moved out of `CLAUDE.md`'s *"The
current front — how the pool gets built"* subsection, **verbatim**, as commit 1 of the CLAUDE.md
compaction. Nothing was rewritten and nothing was deleted.

⛔ **`CLAUDE.md` WINS ON ANY CONFLICT.** This file is the DERIVATION layer — what each gate decided,
ran and scored. **The LIVE constraints those gates left behind STAYED in `CLAUDE.md` and are
deliberately NOT duplicated here**, because a constraint with two homes is a constraint free to
drift:

- **PG1's stable-id requirement** — ids must survive updates and top-ups, or LRS corrupts.
- **PG2's kept safety net** and `SolverBudget.standard` = 100,000.
- **PG3's per-geometry draw rule** — 6×6 givens-free on all three tiers, 9×9 digs to N=12 for Easy
  only.
- **The checks-6/7 hazard** — do not run `pg3_manifest.dart` against `pool/out`.
- **The `bucket → arm` finding** — a packId carries the TIER but not the ARM.
- **The carry-forward measured rates** — 6×6 Hard at 100 candidates per keeper, worst dig at 3,092
  nodes.

**If you need a constraint, read `CLAUDE.md`. This file tells you why it is what it is.**

⚠️ **NOT AUTO-LOADED.** Claude Code auto-loads `CLAUDE.md` and never this file. Upload it only when
a specific gate's derivation is needed — see `docs/UPLOAD_GUIDE.md`.

⚠️ **ONE STALE CLAIM WAS CORRECTED ON THE WAY OUT, AND IT IS RECORDED RATHER THAN SILENTLY FIXED.**
The block below was introduced in `CLAUDE.md` by the header *"**The pipeline — PG1–PG4. ✅ BOTH
GATES DISCHARGED — the givens sweep ran and the pool build-out is COMPLETE. PG4 is the only open
row:**"* — which had gone false: PG4 closed (all eight checks green, `docs/pg4_result.md`), and the
same file said so three paragraphs further down. **The rows themselves are verbatim; only that
header was replaced, and this is where it is recorded.**

---

## 1. The pipeline — PG1–PG4

*Verbatim from `CLAUDE.md` as it stood at commit `11432ce`.*

1. ✅ **PG1 — DONE (`b02a902`, `docs/PG1_PACK_FORMAT.md`).** The pack format: versioned, APPENDABLE, stable per-puzzle id, per-pack id, load-all + track-seen. **The one expensive-to-change decision — hardest review of the four, went first.** ⛔ **The per-puzzle id must be STABLE AND UNIQUE ACROSS UPDATES AND TOP-UPS** — the LRS exhaustion decision reads `{puzzleId → lastServedAt}`, and a renumbering scheme corrupts it. See the pool-exhaustion block above.
2. ✅ **PG2 — RESOLVED, and the answer is NO CHANGE: `SolverBudget.standard` STAYS 100,000.** See `docs/PG2_SOLVER_BUDGET.md`. The constant is **read by zero PG3-pipeline paths** — CP-SAT adjudicates uniqueness, and the only Dart caller is the dig's gate via a REQUIRED `--dig-node-budget`. ⚠️ **The original framing is kept as the record of why this row existed, and was authored PRE-CP-SAT:** *"NOT trivial; PG0's numbers are its input. Offline the budget's job is 'cut off calls that will not finish so the RUN makes progress', not per-call latency — so it retunes UP, but how far up is open."* **Superseded, not wrong at the time.** ⛔ **The safety net is KEPT — PG2 did not delete it.**
3. ✅ **PG3 — DONE. THE POOL IS BUILT.** Seeded, sharded across processes, writes packs, runs unattended. ⚠️ **Its 6×6 arm draws GIVENS-FREE for all three tiers; its 9×9 arm digs to N=12 for Easy only** (`spike/results/six_by_six_easy.md`). **THE RUN: all six buckets at target — 9×9 easy 5,450 / medium 8,963 / hard 4,443; 6×6 easy 18,108 / medium 43,524 / hard 4,038. Three arms, ~2 h wall at `--concurrency 8` (shard-size 5,000). Across everything: ZERO aborted shards, ZERO CP-SAT cap hits, ZERO contradictions, ZERO id collisions — invariant A never fired in anger.** Phase E: id-uniqueness across all 388 packs PASS, **zero duplicate content across 84,581 records** (65,670 of them at 6×6, the smallest puzzle space — the strongest evidence available that invariant S held); 187 packs listed / 201 reserve; manifest written to gitignored `pool/out/`, git clean.
4. ✅ **PG4 — DONE. ALL EIGHT CHECKS GREEN, NO BAR MOVED. `docs/pg4_result.md` is authoritative; `docs/pg4_prediction.md` (`f9a9c5f`) holds the locked bars it was scored against.** Checks 1/2/5/6/7 over the whole pool (84,581 records, 388 packs) at 0 failures; the two load-bearing checks — 3 (uniqueness via CP-SAT) and 8 (rung correctness) — at 600/600 and 0/600; check 4 (the drift tripwire, the only one whose subject is the PIPELINE) byte-identical across 3 arms / 7 packs. ⭐ **AND IT CAUGHT A REAL DEFECT BEFORE PASSING: check 4's `--plan` refused to replay a shard its selection rule had not chosen** — the rule assumed `bucket → arm`, which PG1 F4 makes false. Fixed at `14e2beb`, and the clean replay afterwards is what confirms the fix. ⚠️ **HONEST SCOPE, from the result doc: check 4 certifies SAMPLED shards (one per arm), not every pack; checks 3/8 are a 600-record sample; five of the eight are structural re-derivations and were called weak evidence IN ADVANCE. A green PG4 is CONFIRMATION, NOT DISCOVERY** — which is what a format validation should be. **Superseded framings kept in the result doc, not here.**

⚠️ **"See the pool-exhaustion block above" in PG1 and "not here" in PG4 both point back at `CLAUDE.md`,
where these rows used to live.** They are left as written rather than rewritten, per the
quote-old-state convention — the pool-exhaustion block is in `CLAUDE.md`'s pre-generation section.

### 1.1 PG0, check 8, the T-gate discharge and the wave loop

*Moved from `CLAUDE.md` §15 in the regrowth pass (RG2), verbatim. ⛔ **What stayed there** — that brute-force own-generation cannot fill the 9×9 pool and its tail is budget-resistant, CP-SAT being never shipped and never touching tier, the checks-6/7 hazard, the `bucket → arm` finding, the carry-forward measured rates, the LRS-corruption path on a re-tier, and the "do not write baked into every id" prohibition. ⚠️ **The stale heading this material sat under — "The current front — how the pool gets built" — is recorded at its own site in `CLAUDE.md`, which RG2 retitled.***

**PG0's measured tail:** the abandonment tail is budget-resistant (30/22/28% of solver calls across three seeds, unchanged 250k→1M nodes). Not the accept count (1 of 3 seeds), not the multiplier (27, a lucky outlier). Grading is free; the entire cost is the uniqueness search. 5M was deliberately not taken — a bigger ceiling cannot make Hard less rare or clear a budget-resistant tail. — `08b777c`.

**CP-SAT's verification record:** the spike validated it on the proxy corpus and the Hard-yield run confirmed it on the real fresh-grid population: **zero cap hits across 12,000+ adjudications.** CP-SAT was never the binding constraint; it does its job flawlessly.

**What PG4's check 8 was, and what the order probe was not:** ✅ **PG4 IS CLOSED — ALL EIGHT GREEN, NO BAR MOVED. `docs/pg4_result.md` IS AUTHORITATIVE.** ⚠️ **The CLAUDE.md entry tracked an ABSENCE through three states — *"the build is 5 of 6, check 8 has no comparator"*, then *"tools built, nothing scored"*, then *"5 of 8"* — and the absence closed rather than moved.** ⭐ **Check 8 is rung correctness: a fresh phase-C re-grade of the 600-record sample compared against each record's stored `r`, joined on `id`** (which `pack_dump` sets to the record id and phases B and C both carry forward). ⚠️ **`pg4_order_probe.dart` (`399f1f8`) IS NOT CHECK 8** — 188 records drawn from the ORIGINAL build's grades files, a throwaway instrument committed precisely so its result could not be mistaken for the check. ⭐ **AND IT NEVER CAN BE SUPERSEDED BY ONE: check 8 STRUCTURALLY CANNOT MEASURE ORDER-DIFFERING COVERAGE**, because construction order is not recoverable from shipped bytes — KPZ1 stores canonical order only. The probe measured an axis the standing check can never re-measure, which is why the zero bar rests on its 188/188 and not on any check-8 run.

**The T gate, discharged by locking:** ✅ **T HAS SETTLED, AND IT SETTLED BY LOCKING — the requirement "T MUST SETTLE BEFORE THE POOL IS PROMOTED TO `app/` AND SHIPPED" is DISCHARGED, not waived.** The built manifest ships nothing — it is a gitignored `pool/out/` artifact, not an `app/` promotion — so **the BUILD was never gated on T and did not wait for it.** The promotion's four landed steps were assets `e628b2e`, `AssetPackSource` `73ddcae`, `PrefsSeenStateStore` `507ef34` and manifest-held-once `cfb2a78`; step 4 was cloud sync and is CUT by decision 6 (2026-08-10), so `docs/phase3_promote.md`'s step-4 reference is superseded, not outstanding.

**The wave loop, validated live:** ⭐ **the wave loop absorbed the 27% 6×6-hard yield miss WITHOUT A RE-RUN**, self-correcting against actual yield rather than trusting the projection. A fixed shard count would have under-filled that bucket by a fifth.

---

## 2. The Hard-yield run — the run record

*Moved from `CLAUDE.md`'s "The Hard-yield run — what it settled" in commit 2. The four FINDINGS
stayed in `CLAUDE.md` — the profile inversion, the rung-6 falsification, the Easy/Beginner
givens-free wall, and the standing unattributable-stall constraint. What moved is the run's
parameters, its superseded projection, and its bar-by-bar tally.*

Stage 1 (100 Hard-profile candidates) and Stage 2 (4,000 per profile Easy/Medium/Hard, paired seed 20260801) both ran, scored against the LOCKED blind prediction (`docs/hard_yield_prediction.md`, `17f3246`). The four findings that change what a future session does:

⚠️ **THE PROJECTION, SUPERSEDED BY PG3 ACTUALLY RUNNING.** The buildability bullet carried this
forward estimate, which is kept as the record of what was projected and is no longer the number to
use: *"PROJECTED (not measured): ~158,000 candidates for the 4,000-Hard target (band ~142k–174k),
over-delivering Medium, ~70 min single-threaded. No run at that scale has been taken; PG3
confirms."* **PG3 has since run to target on all six buckets**, so the actual fill replaces the
estimate; `docs/POOL_PROVENANCE.md` holds the real parameters.

⚠️ **SCORING DISCIPLINE — THE BAR-BY-BAR TALLY.** *"four bars stand FALSIFIED and the good news
does not rescue them.** B1c, B2b, B2c falsified; the headline is N/A (zero Hard-profile keepers, no
rate exists). B1a, B2a, B2d held; B1b half-scored (median held, p99 never measured)."* ⛔ **The
RULE that tally illustrates stayed in `CLAUDE.md`** — "would have cleared it" is not "passed", and
conflating them is retroactive re-scoring.

---

## 3. The givens sweep — the run record and the scored bars

*Moved from `CLAUDE.md`'s "THE GIVENS SWEEP — RAN AND SCORED" in commit 2. The DECISION it produced
(9×9 Easy ships at N=12), the no-givens-on-Medium-or-Hard rule, the 9×9-only caveat and the
Beginner-unreachable finding all stayed in `CLAUDE.md`.*

**N ∈ {0, 4, 8, 12, 16}, Easy profile throughout, seed 20260729, T=500 per column** (N=0 wall-bounded — see below). Phase A `engine/tool/givens_sweep_draw.dart` → Phase B CP-SAT (`spike/cpsat/run_hard_yield.py` + `model.py`, both UNCHANGED — sweep rows are a verified superset of HY's) → Phase C `engine/tool/hard_yield_grade.dart` (UNCHANGED). ⚠️ **N=20 was SKIPPED on the aesthetic-ceiling call** (20 givens stops reading as Killer), so **B1c is reported "not reached in range" and NOT scored.** Run output is gitignored; every row regenerates from the recorded seed.

✅ **THE N=0 ANCHOR CLEARED, STARK — so the N>0 columns are ANCHORED, not merely collected.** 30 uniques: **9 solved, 21 stalled. Nothing below rung 3** (1×r3, 3×r4, 5×r5), **zero Beginner and zero Easy keepers**, stalls barely-started at **median 79 of 81 cells empty** — reproducing HY's rung-3 floor and stall signature. Uniqueness half: **19.2% reached zero givens vs HY's 20.5%.** The dig harness did NOT alter the population. ⚠️ **STATE THE n HONESTLY: it cleared on NINE solved rows.** A floor is a CATEGORICAL claim ("nothing below rung 3"), which a thin sample can establish where a distribution could not — that is why it clears. It was **deliberately not widened**, and a future reader wanting a *distribution* at N=0 must run more, not cite this.

**THE BARS, held-or-falsified, NEVER MOVED:**

- ⚠️ **B1a — SPLIT, and the falsified half STANDS.** Non-increasing clause **HELD**: median hardest-rung-required **5 → 4 → 2 → 2 → 2** across N=0/4/8/12/16. Strict-decrease sub-clause **FALSIFIED**: median(8) = median(16) = 2, and 2 is not greater than 2. **Scored as written; the favourable endpoints-only reading of "across the 0→8→16 span" (5 > 2, which would pass) was available and DECLINED.** ⛔ **DO NOT UPGRADE THIS TO "B1a HELD" ANYWHERE.** The mechanism is an EXPLANATION, not an excuse: the median **saturated at the rung-2 floor by N=8** because Beginner (rungs 0–1) is empty, so it cannot drop below 2. The dial works; the bar as written still fails.
- ✅ **B1b — HELD overwhelmingly.** Easy is **99.8% at N=16** (499/500) against a committed ≥15%.
- ⬜ **B1c — NOT SCORED** (N=20 skipped). **Standing measurement: Beginner is 0% across all 2,030 uniques**, every column. This is the evidence that settles **Easy-only for v1**.
- ✅ **B1d — HELD.** Three clean modal bands: **Hard at N=0, Medium at N=4, Easy at N≥8.** Beginner has no band — anticipated by the prediction's own `{Beginner?, …}` question mark, so its absence does not falsify. ⚠️ **The usable targeting range is N=0–8**; above 8 the population saturates Easy (N=12 and N=16 are redundant with each other).

### 3.1 The original charge, as written before the sweep ran

*Moved from `CLAUDE.md`'s Open-items entry in commit 6. ⛔ **The rules it produced stayed there** —
givens for the easier tiers only, no givens on Medium or Hard, no Expert in v1, and the
gradeable-is-not-generatable-at-rate lesson.*

✅ **SHAPE DELEGATED TO ROHAN BY AMIT, AND THE DIRECTION IS CHOSEN: GIVENS, FOR THE EASIER TIERS ONLY.** Not a whole-pool rescue — **Medium and Hard need no givens and must not get any.** Per-tier givens counts to be set by a **MEASURED SWEEP**, not picked. ⚠️ **AND THE SWEEP MUST MEASURE GENERATION YIELD, NOT ONLY TIER MAPPING — including the cost of the uniqueness-preserving DIG.** Adding givens means digging, and every candidate dig is its own uniqueness question: a given must be placed so the puzzle **stays uniquely solvable**. **GRADEABLE ≠ GENERATABLE-AT-RATE.** Knowing that *k* givens maps to Easy says nothing about how many attempts it costs to produce one, and the dig may carry its own PG0-style budget-resistant tail — **the same shape of surprise that has now bitten this project twice.** A sweep reporting only the tier mapping would license a plan on half the evidence. **No Expert in v1.**

⚠️ **THE HY-STAGE-2 FINDING THAT MADE THE SWEEP NECESSARY:** *"EASY AND BEGINNER WERE UNREACHABLE
GIVENS-FREE AT 9×9, and the agreed Easy = 1,500 pool line"* — the volume as it stood then, now
4,000 and final — *"was therefore IN QUESTION."* Zero Easy and zero Beginner keepers from **12,000
candidates and 1,364 uniques** across all three cage-size profiles; **nothing solves below rung 3**,
so both tiers were structurally empty rather than merely rare (`spike/results/hard_yield.md`,
`b5c83b5`).

**The 6×6 measurement and the A/B it produced** — *moved from `CLAUDE.md`'s Open-items Beginner row
in the regrowth pass (RG1), verbatim. ⛔ **What stayed in `CLAUDE.md`** is the decision (v1 ships no
Beginner), the instruction to spend no engine time on either resolution, and the rule that the
documented-gap test's flip trigger is a `TierTable._byRung` recalibration.*

**Evidence** (6×6, seed 7, full budget of 5 solved grids × 200 partitions): **345 puzzles were unique AND deduction-solvable, and ZERO graded Beginner** — 185 Medium, 152 Easy, 8 Hard. Easy, Medium and Hard all generate fine; only Beginner is empty. Two resolutions, and the choice is **Amit's** because it decides the difficulty floor the app ships:

- **(A) Beginner gets a few givens.** CLAUDE.md already anticipates this ("no givens, or few, Beginner-only"). Keeps technique-based tiering honest and matches what real Killer apps do, but adds a givens code path nothing else in the engine has.
- **(B) Recalibrate — rung 2 → Beginner, everything shifts up.** Cheaper (a `TierTable._byRung` edit, squarely T's territory) and the histogram supports it, since rung-2 puzzles are plentiful. But it redefines every tier, and it arguably papers over "make easy puzzles easy" as "redefine easy."

⚠️ **The row also carried this, written before the tier work landed:** *"**Commit R2 lands WITHOUT Beginner working**: its Beginner tests become a documented-gap test asserting today's real behaviour (`GenerationFailure`), which flips when this decision lands. Sits alongside the rung-6 / 9×9-Expert scope item as the second launch-scope difficulty question."* ⛔ **That `R2` is the ENGINE commit R2 and has nothing to do with the regrowth pass's RG-numbered commits** — the collision is why this pass is numbered RG1/RG2/RG3.

### 3.2 Bar 2 — affordability

✅ **BAR 2 AFFORDABILITY — HELD; no PG0-shaped surprise this time.** The dig terminates, cost inverts toward low N (median dig 10.9 ms at N=16 → 265.7 ms at N=4 → 1,367 ms at N=0), and there is **no budget-resistant tail**: DigExhausted was 0% at N=8/12/16 and **~1.2% at N=4**, itself a **single-pass upper bound** (`--dig-max-passes 1`, chosen so the four streams stay nested). N=4's one censored dig-removal **decided clean under CP-SAT** — `SearchAbandoned` keeps the given, so the worst case is one extra given, never an ambiguous puzzle. **Cross-solver evidence: 2,030 adjudications 100% unique, 0 cap hits, 1,940 solved rows cell-identical, 0 rung-agreement disagreements.**

---

## 4. The 6×6-Easy givens-free confirm — the run record

*Moved from `CLAUDE.md`'s "THE 6×6-EASY GIVENS-FREE CONFIRM" in commit 2. Its four BINDING rules
stayed in `CLAUDE.md` (all three 6×6 tiers from one no-givens draw; the dig is 9×9-Easy-only; no
6×6 givens sweep; 9×9 Easy unchanged at N=12), as did the non-transfer of the profile inversion and
the wider-stall caution.*

⭐ **6×6 EASY SHIPS GIVENS-FREE — a HARNESS RULE SETTLED BY MEASUREMENT, and the fork was bound in the prediction BEFORE any number existed** (`docs/six_by_six_easy_prediction.md`, locked blind at `85e20d6`). 500 Easy-profile candidates, seed 20260802, **givens-free**; CP-SAT adjudicated; our `Grader` tiered. **23 of 85 uniques (27.1%) graded Easy at 21.7 candidates per keeper.** E1, E2 (all six rows) and E3 held; gates green — 0 cap hits, 85/85 solutions cell-identical, 76/76 boards identical, 0 contradictions, 0 rung disagreements.

**The solved ladder behind the rung-3-floor finding:** r1 **0**, r2 **23**, r3 **30**, r4 **17**, r5 **6** — the 23 at rung 2 printed as its own histogram row so *"no floor"* is a MEASUREMENT, not an inference from a healthy Easy count.

⚠️ **A HELD BAR DID NOT LAUNDER A FALSIFIED PRIOR.** The 6×6 unique rate was predicted HIGHER than 9×9's 20.5% and measured **LOWER at 17.0%** (~2.1 SE). E3's 21.7 is ~3× its own ~4–8 central estimate and clears only because the bar was set loose. **Density helps the ladder fire; it does not raise the unique rate** — the same predicted sentence produced the run's best call and its worst.

**Tooling:** phase A `hard_yield_draw.dart` gained `--grid-size` (`7b69131`, default 9); phases B and C **UNCHANGED**. **The default 9×9 stream was proven un-perturbed** — the existing on-disk column regenerated and diffed empty under an eleven-field wall-clock mask that was itself audited. Output gitignored; every row regenerates from seed 20260802.
