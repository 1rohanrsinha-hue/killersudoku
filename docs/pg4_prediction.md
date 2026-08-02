# PG4 Format Validation — Prediction (pre-measurement, blind)

**Committed BEFORE any PG4 validation code is written and before any validation run.**
PG4 is the last of the four PG steps, and it runs under the house predict → measure → score
discipline: every bar below is written blind, scored after, and **no bar is moved once the
numbers are in**. Every figure is a **[prior: …]** traceable to committed state that predates
the run.

Lives in `docs/` alongside `hard_yield_prediction.md`, `givens_sweep_prediction.md` and
`six_by_six_easy_prediction.md`, deliberately: a scored pre-registration must outlive the
throwaway run directory it scores.

---

## ⛔ WHAT PG4 IS, AND WHAT IT IS NOT

**PG4 is FORMAT VALIDATION. It is NOT a substitute for PG0.** It does not re-answer
feasibility, it does not re-measure yield, and it is not a re-fill. The pool is **already
built** and is not being regenerated: PG4 reads existing packs and asks whether the shipped
artifact round-trips and re-adjudicates correctly.

⚠️ **THE ORDERING HAS INVERTED SINCE PG1 WROTE THIS ROW.** PG1's PG4 guard was written to run
*before* the fill and to gate it. **PG3 has already run**, so PG4 gates nothing — it validates
a sample drawn **from the built packs**. The cost of a format defect found now is a measured
**~2 h re-fill**, not the process-days the original ordering was protecting against [prior:
`PG1_PACK_FORMAT.md` §"PG4 VALIDATION GUARD", corrections (a) and (b); `CLAUDE.md` PG4 row].

⚠️ **AND A CONSEQUENCE WORTH STATING BEFORE THE BARS, BECAUSE IT SHAPES WHAT THEY MEAN.**
Every puzzle in the pool was **already adjudicated unique by CP-SAT and already graded by our
`Grader`** during the build. PG4 re-runs both on the **same puzzles reconstructed from shipped
bytes**. So checks 3 and 8 are **not** independent discoveries about uniqueness or difficulty —
**their real subject is the KPZ1 round trip.** If the codec mangled a cage, a sum or a given,
the decoded puzzle adjudicates differently, and *that* is what these checks detect. Stated here
so a green run is not over-claimed as "the pool was re-verified from scratch."

---

## Provenance — what the built pool came out of

The PG3 run finished clean, and that is the single strongest prior on every bar below
[prior: `CLAUDE.md` PG3 row; `PG3_HARNESS.md` §§1–2, 7]:

| quantity | value |
|---|---|
| records across all packs | **84,581** (65,670 of them 6×6) |
| packs on disk / listed in the manifest | **388 / 187** (201 reserve) |
| aborted shards | **0** |
| CP-SAT cap hits | **0** |
| contradictions | **0** |
| id collisions (phase E, across all 388 packs) | **0** |
| duplicate content across 84,581 records (phase E) | **0** |
| per-bucket counts | 9×9 easy 5,450 / medium 8,963 / hard 4,443; 6×6 easy 18,108 / medium 43,524 / hard 4,038 |

⭐ **Invariant A never fired in anger**, so no pack carries an `index` gap from a dropped
undecided row — the failure mode PG1's loudest warning and PG3's write-side twin both exist to
prevent [prior: `PG3_HARNESS.md` §1 invariant A].

**Cross-solver history behind check 3:** CP-SAT has decided **12,000+ adjudications with zero
cap hits** across the Hard-yield run and the givens sweep, plus 500 more at 6×6, and every
`UniqueSolution` matched the stored solution element-wise [prior: `hard_yield.md`,
`givens_sweep.md`, `six_by_six_easy.md`].

**The measured basis behind check 8** — see check 8; it is a measurement taken for this
document, not an argument.

---

## The instruments, and the three tiers they run at

Pre-committed here so the population each bar is scored against cannot be chosen after the
numbers are seen.

| tier | instrument | population |
|---|---|---|
| **Tier 1** | `tool/pg4_validate.dart` (new) — Dart only, no CP-SAT | **the whole pool**: all 388 packs, all 84,581 records. No sampling — a check costing milliseconds has no reason to sample. |
| **Tier 2** | `tool/pack_dump.dart` (new) → `spike/cpsat/run_hard_yield.py` **UNCHANGED** → `tool/hard_yield_grade.dart` **UNCHANGED** | **600 records: 100 per BUCKET.** ⛔ Six buckets `(gridSize, tier)`, never three tiers. Drawn from the **187 LISTED** packs — PG4 validates what ships; reserve is Tier 1's business. |
| **Tier 3** | shard replay of phases A→D into a **scratch out-root, never `pool/out/`** | **one shard per arm** (`9x9-mh`, `9x9-easy`, `6x6-all`) |

⛔ **The Tier-3 shard is named by RULE, before the run: the shard behind the FIRST listed pack
of that arm's first bucket, in `packId` order.** Pre-committing the selection rule is what stops
a replay being retried until one matches.

⛔ **Checks 6 and 7 re-run `tool/pg3_manifest.dart`. No second reader is written** — PG1's
one-definition-one-parser discipline, the same reasoning that rejected a Python KPZ1 decoder.

---

## The gates that license every number (agreement first, yield second)

Same discipline as HY, the givens sweep and the 6×6 confirm — **this prediction is worthless
unless the gates pass** [prior: `hard_yield_prediction.md` "THE LOAD-BEARING CAVEAT"]:

- **Uniqueness is CP-SAT's, NEVER the Dart search.** ⛔ PG1 is explicit, and the reason is
  concrete: Medium and Hard are the givens-free 4–22 s `countSolutions` population, so ~600
  calls through `KillerSolver.countSolutions` would run for hours and some would abandon under
  `SolverBudget.standard`, which sits below the real 9×9 median. **A PG4 that loops the Dart
  search will look hung and may fail for reasons that have nothing to do with the format**
  [prior: `PG1_PACK_FORMAT.md` §"CHECK 3 MUST USE THE CP-SAT ADJUDICATOR"].
- **Every CP-SAT `UniqueSolution` must equal the stored solution element-wise**, and the
  `Grader`'s completed board must equal that same solution. Non-zero exit on mismatch.
- **ZERO COVERAGE IS A FAILURE, NEVER A PASS.** A gate that never ran proves nothing — the rule
  `run_hard_yield.py` already enforces, and it binds every check here: a check whose population
  came out empty is reported as *failed to test*, never as green.
- **Tier is OURS** — the rung `Grader`, invariant #3. CP-SAT supplies uniqueness only and is a
  **build-time tool that is never shipped**.

---

## THE EIGHT CHECKS

Checks 1–7 are PG1's **PG4 VALIDATION GUARD**, unchanged. Check 8 is an addition made for this
run, with its own justification and its own measured basis.

⭐ **The bars are of three kinds, and conflating them would flatter the run.** Counted by hand
against the summary table below, because a miscount here would misrepresent what a green run
proves:

- **FIVE are STRUCTURAL RE-DERIVATIONS — checks 1, 2, 5, 6, 7.** Properties phase D or phase E
  already asserted at write time, so they can only fail if the *reader* disagrees with the
  *writer*. A green structural check is weak evidence.
- **TWO are LOAD-BEARING — checks 3 and 8.** They push shipped bytes back through an external
  adjudicator and through our own ladder. These are the run's real content.
- **ONE has the PIPELINE as its subject — check 4.** Alone among the eight, it asks whether the
  generator still produces the artifact, rather than asking anything about the artifact itself.

---

### Check 1 — WELL-FORMED  *(structural)*

**What it does.** For every record: `p` base64-decodes; `Kpz1.decode` accepts it;
`KillerPuzzle` constructs (its constructors already validate cage overlap, cell bounds, cage
size against the digit count, and sum plausibility against `Cage.minSumFor`/`maxSumFor`);
`isCompletePartition` is true; and **`encode(decode(p)) == p` byte-for-byte**.

**Predicted: 0 failures of 84,581. Band: exactly 0.**

⭐ **The round-trip clause is the one genuinely new assertion in this check**, and it is
available only because the encoder sorts cages by minimum cell index — so a decode returning
canonical order re-encodes to the identical bytes. It pins the codec's totality on real shipped
data rather than on unit fixtures.

**Falsified by:** any record failing any clause. **What a nonzero would MEAN:** a decode failure
or a round-trip mismatch is a **codec defect**, and because the content hash is taken over these
bytes, it would invalidate the hash on every affected record. A failed `isCompletePartition`
means a partition that does not tile the grid survived phase A's own `StateError` — an engine
bug, not a format one.

---

### Check 2 — SOLUTION CONSISTENCY, ELEMENT-WISE  *(structural)*

**What it does.** Expand `s` to a `Board`; assert it is complete; assert it satisfies classic
row/column/box (`Board.isSolved`); assert **every cage — no repeated digit within the cage AND
digits totalling exactly `cage.sum`**; and assert it **agrees element-wise with `p`'s givens at
every given cell** (9×9 Easy only, where givens exist).

**Predicted: 0 failures of 84,581. Band: exactly 0.**

⭐ **This is the check that stops a generation bug shipping a puzzle paired with the wrong
solution**, and the givens clause is the only place the shipped given mask is checked against
the shipped solution — two independently packed nibble runs, compared.

**Falsified by:** any mismatch. **What a nonzero would MEAN:** `p` and `s` describe different
puzzles. Given phase C's build-time `boardMatchesSolution` gate already passed on every one of
these rows, a failure here would mean the **pairing was broken at pack time**, i.e. in phase D's
accumulator — precisely the class of bug the `_Keeper` single-accumulator design was chosen to
remove [prior: `pg3_pack.dart` `_Keeper` doc-comment].

---

### Check 3 — UNIQUENESS, VIA CP-SAT  *(⭐ LOAD-BEARING)*

**What it does.** `pack_dump.dart` decodes the 600-record sample **losslessly from `p` + `s`**
into phase-A-shaped JSONL; `run_hard_yield.py` adjudicates it **unchanged**; every row must come
back `UniqueSolution` with `first_solution` equal to the stored solution element-wise.

⛔ **An abandoned/undecided verdict is a HARD FAIL, never a pass.** An unproven verdict cannot
license shipping (invariant #1). There is no softer variant of this bar.

**Predicted: 600 of 600 `UniqueSolution`; 0 `CpSatAbandoned`; 600 of 600 cells match.
Band: exactly 0 non-unique, exactly 0 abandoned.**

**Basis:** every sampled puzzle was already adjudicated `UniqueSolution` by this same adjudicator
during the build, and CP-SAT stands at 12,500+ adjudications with zero cap hits [prior: HY,
sweep, 6×6 confirm, PG3].

⚠️ **STATE PLAINLY WHAT THIS MEASURES.** Because the same adjudicator already passed these
puzzles, check 3 is **not** re-discovering uniqueness — **it is testing whether the puzzle
survives the round trip through KPZ1 intact.** A cage dropped, a sum off by one, a given
misplaced, or an `[r,c]` transpose in the decode would surface here as a `MultipleSolutions`,
`NoSolution`, or a cells mismatch. That is the check's real content and why it is load-bearing.

**Falsified by:** any verdict other than `UniqueSolution`; any cells mismatch; **any**
`CpSatAbandoned`.

**What a nonzero would MEAN, by verdict:**
- **`MultipleSolutions` / `NoSolution`** → the decoded puzzle is not the puzzle that was drawn.
  A **format defect**, and the most serious outcome available to this run: it would stale the
  shipped pool and force the ~2 h re-fill.
- **cells mismatch on a unique verdict** → the puzzle round-tripped but `s` did not, or the two
  disagree. Same severity.
- **`CpSatAbandoned`** → undecided. ⚠️ **Report it SEPARATELY and never sum it with a decided
  reject**, and never with the engine's `SearchAbandoned`, which is a node budget and a different
  quantity from a different search architecture. Unlike PG3 — where a cap hit aborts a shard and
  spends a seed — at PG4 a cap hit simply means **the check could not conclude**, which PG1
  defines as a hard fail.

---

### Check 4 — DRIFT TRIPWIRE (SHARD REPLAY)  *(the only check whose subject is the PIPELINE)*

**What it does.** `regenerate(id)` is defined as **shard replay**, not per-record regeneration —
the record carries no `gridIndex`, and PG1's D4 declined the sidecar that would have supplied one
[prior: `PG3_HARNESS.md` §6]. So: replay one shard per arm through phases A→D with its recorded
parameters into a scratch out-root, and compare the resulting **pack file** against the shipped
one.

**Predicted: the replayed pack is BYTE-IDENTICAL to the shipped pack, for all three arms.
Band: exactly 0 differing records.**

**Basis:** the draw seeds **per candidate** — `Random(genSeed + gridIndex)`, threaded grid →
partition → dig within a candidate and nothing else — so a candidate is reproducible in isolation
[prior: `PG3_HARNESS.md` G2, §6]. The routing layer imports no `dart:math` and can consume no
randomness. Nothing in `engine/lib` has changed since the run, and the frozen pair
(`cage_partitioner.dart`, `cage_size_profile.dart`) is unchanged — the standing diff check still
prints nothing.

⚠️ **THE BAR IS ON THE PACK FILE, NOT ON THE INTERMEDIATE JSONL, AND THAT IS NOT A WEAKENING.**
Phase A's candidates file carries `startedAt` and per-candidate timings, and phase B carries wall
clocks — all wall-clock fields that legitimately differ on a replay. `PackFile.toJson` carries
**no timestamp of any kind**, so byte-identity is a legitimate bar there and a meaningless one
upstream.

**Falsified by:** any differing record in the replayed pack.

⛔ **ONE OUTCOME THAT IS NOT A CHECK-4 FAILURE, NAMED BEFORE THE RUN SO IT CANNOT BECOME AN
ESCAPE HATCH AFTERWARDS.** If a row that decided during the original run hits the CP-SAT wall
clock on replay, invariant A aborts the replayed shard and **nothing is written** — so there is
no pack to compare. That is a **cap-hit finding, reported under its own name**, not evidence of
drift, because the verdict for a row near the ceiling is a function of machine load rather than
of the candidate. Predicted probability: very low [prior: 12,500+ adjudications, zero cap hits].
⚠️ **It must be reported as "check 4 did not run on this arm", never as "check 4 passed."**

**What a nonzero would MEAN:** the pipeline no longer produces what it produced — a
`generatorVersion`-worthy event. The hash **enforces**; `generatorVersion` **explains**. Given
the frozen files are untouched, the most likely cause would be an unnoticed change in a
draw-path dependency.

---

### Check 5 — CHECKED REDUNDANCIES  *(structural)*

**What it does.** Per record: `id == formatPuzzleId(packId, i)`; the record's non-zero given
nibble count `== pack.givens`; `TierTable.tierFor(r, config) == pack.tier`; record geometry ==
pack geometry; **`h` recomputes from the stored `p`**. Per pack: `count == puzzles.length`. Per
manifest: `min`/`maxPackFormatVersion` match the packs actually listed.

**Predicted: 0 failures of 84,581. Band: exactly 0.**

⚠️ **DECLARE THE CIRCULARITY RATHER THAN LET THE GREEN OVERSTATE ITSELF.** `pg3_pack.dart`
asserts the id, the nibble count, the geometry and the tier **at write time**, and routes *by*
`tierFor`. PG4 re-deriving them can therefore only fail if the reader disagrees with the writer,
or if `TierTable` has changed since the run. That is a real thing to catch and worth catching —
but it is **not** independent confirmation, and this check must never be reported as though it
were.

⭐ **The `h` clause is the exception and carries the most information here.** ⛔ **And it is NOT
check 4:** recomputing `h` from the stored `p` proves only that the hash field is self-consistent
with bytes already on disk. **It says nothing about whether the pipeline still produces those
bytes** — that claim belongs to check 4 alone, and collapsing the two would let check 4 read as
discharged when nothing regenerated.

**Falsified by:** any mismatch. **What a nonzero would MEAN:** an `id`/`i` disagreement is the
position-in-pack corruption arriving through the parser; a `tierFor` disagreement means the tier
table moved since the build, which is an **id-changing event** and fires PG1's hard sequencing
gate; an `h` mismatch means the stored hash was computed over different bytes than the ones
shipped.

---

### Checks 6 & 7 — GLOBAL ID UNIQUENESS, AND DUPLICATE CONTENT  *(structural; weakest information of the eight)*

**What it does.** Re-run `tool/pg3_manifest.dart` over the pool: no two records anywhere share an
`id` (checked across **every pack on disk, listed or not** — phase E's own strengthening of PG1's
bar, because a collision sitting in reserve is latent and would otherwise surface at a future
top-up); and report records sharing an `h`, distinguishing a genuine duplicate puzzle (same `h`,
same `p`) from a hash collision (same `h`, different `p`).

**Predicted: 0 id collisions; 0 duplicate-content pairs. Band: exactly 0 collisions; duplicate
content 0, tolerance 0–3.**

⚠️ **SAY WHAT THIS IS WORTH, WHICH IS LESS THAN IT LOOKS.** Phase E already ran exactly this tool
over exactly these files and reported both as zero. Re-running it on unchanged files is close to
tautological; its honest value is a **regression check that nothing on disk has changed since
PG3**, and a re-check after any record PG4 causes to be removed. **Reported as the weakest of the
eight, not padded out as a third independent pass.**

⭐ **Duplicate content is a REPORT, not necessarily a failure** — PG1 says so, and the reason is
that a genuine coincidence is far more plausible at 6×6, whose puzzle space is much smaller and
which supplies 65,670 of the 84,581 records. **Zero duplicates across that population is the
strongest available evidence that invariant S held** — that shard seeds really were strided and
no two shards drew the same population. A duplicate *count in the thousands* would be the
signature of adjacent rather than strided seeds, and that is what this check is really watching
for.

**Falsified by:** any id collision (hard). Duplicate content above ~3 pairs is a **signal to
investigate invariant S**, not an automatic red.

---

### Check 8 — RUNG CORRECTNESS  *(⭐ LOAD-BEARING; the addition)*

**What it does.** Phase C (`hard_yield_grade.dart`, **unchanged**) re-grades the 600-record
sample as decoded from shipped bytes, and the re-derived `hardestRung` is compared against each
record's stored `r`.

**⛔ BAR = ZERO DISAGREEMENTS of 600. Band: exactly 0.**

**Why it exists.** Check 5 verifies `tierFor(r) == pack.tier` — **the table lookup only**. It
never verifies that `r` *itself* was graded correctly. **`r` is the one pack field no other check
independently confirms**, and it decides tier, and tier is baked into the coordinate id — so a
wrong `r` is a wrong id, and a wrong id is the LRS-corruption path.

⭐ **THE ZERO BAR RESTS ON A MEASUREMENT, NOT ON AN ARGUMENT — and that distinction is the whole
reason this check is scoreable.** Re-grading from the artifact **crosses a cage-order boundary**:
stored `r` was graded on cages in **partitioner construction order** (via `fromJson`), while a
decode returns them in **canonical minimum-cell-index order** (because `Kpz1.encode` sorts). Cage
order reaches the ladder at four sites — rung 1 iterating `puzzle.cages`, rungs 3 and 5 through
`RegionSum`, and rungs 2 and 4 via cage units appended to `allUnits` in `cages` order. There is a
soundness-and-monotonicity **argument** that `hardestRung` is order-invariant regardless; **an
argument is not a measurement, and a zero bar resting on an unmeasured invariance claim is
exactly what would false-alarm.**

**So it was measured first, before this bar was written** (throwaway instrument, unscored, run
`2026-08-02`):

| axis | measured |
|---|---|
| order-differing **coverage** | **188 of 188 records** — every sampled record genuinely crossed the boundary, across every bucket |
| axis 1 — determinism (phase C recorded vs fresh re-grade, same order) | **0 disagreements** |
| axis 2 — construction vs canonical (**the exact check-8 boundary**) | **0 disagreements** |
| axis 3 — canonical vs reversed (permutation stress) | **0 disagreements** |
| stored `r` vs phase C's recorded rung | **0 disagreements** |

⭐ **Full coverage is what makes it mean anything.** Had construction order coincided with
canonical order on the sample, grading both ways would have compared each puzzle with itself and
proven nothing — so coverage was counted and its absence was defined in advance as a *failure to
test*, never as a pass. It did not arise: 188 of 188.

⚠️ **A SAMPLE, NOT A PROOF.** 188 records licenses writing this bar; it does not establish
order-invariance in general.

**Falsified by:** any disagreement between re-derived `hardestRung` and stored `r`.

⛔ **RED RUN, NOT A RABBIT HOLE. PG4 REFUSES; IT DOES NOT DIAGNOSE.** A nonzero result is kicked
to a separate grader/T investigation as its own work with its own review. **It is NOT a
tier-calibration nuance to be explored inside PG4**, and this bar deliberately does not read
"explain any disagreement." The bar is zero, full stop.

⚠️ **COVERAGE DEPENDENCY, STATED BEFORE THE RUN:** phase C grades only rows phase B returned
`UniqueSolution`, so check 8's population **is** check 3's pass set. If fewer than 600 rows reach
phase C, **check 3 has already failed**, and check 8 is scored on the reduced population with
that stated — never silently scored against 600.

---

## Summary of the predicted outcome

| # | check | kind | predicted | band |
|---|---|---|---|---|
| 1 | well-formed + round-trip | structural | 0 failures / 84,581 | exactly 0 |
| 2 | solution consistency | structural | 0 failures / 84,581 | exactly 0 |
| 3 | **uniqueness (CP-SAT)** | **load-bearing** | 600/600 unique, 0 abandoned, 600/600 cells match | exactly 0 |
| 4 | drift tripwire (shard replay) | pipeline | byte-identical pack, 3 arms | exactly 0 |
| 5 | checked redundancies | structural | 0 failures / 84,581 | exactly 0 |
| 6 | global id uniqueness | structural | 0 collisions | exactly 0 |
| 7 | duplicate content | structural | 0 pairs | 0, tolerance 0–3 |
| 8 | **rung correctness** | **load-bearing** | 0 disagreements / 600 | exactly 0 |

**The honest overall prediction is a fully green run**, and the reason is stated rather than
assumed: the pool came out of a run with zero aborts, zero cap hits, zero contradictions and zero
id collisions, and most of these properties were asserted at write time by the tool that wrote
them. ⚠️ **A green PG4 is therefore CONFIRMATION, not discovery** — which is exactly what a
format validation should be, and why a *nonzero* result on checks 3, 4 or 8 would be a
disproportionately large finding.

---

## What each outcome BINDS (stated before the numbers, so the fork is not chosen post hoc)

| result | binds |
|---|---|
| **all eight green** | The pack format is validated on real shipped data. PG4 closes; step 7 is complete. **The next gate is T (tier calibration), which must settle BEFORE the pool is promoted to `app/` and shipped** — the fixed order is generate [DONE] → calibrate T → promote → ship. |
| **check 3 or check 1 red** | **A FORMAT DEFECT.** The shipped bytes are not the puzzles. Fix the codec, then **re-fill** — a measured ~2 h, not process-days. This is the outcome PG4 exists to catch. |
| **check 2 or 5 red** | A **writer** defect in phase D, not a codec one. The packs are wrong but the format is sound; scope the fix to phase D and re-pack. |
| **check 4 red** | The pipeline drifted. Bump `generatorVersion`, find the change, and treat every stored hash as suspect. |
| **check 8 red** | ⛔ **Red run. Kicked to a grader/T investigation as separate work.** PG4 does not diagnose it and does not continue past it. |
| **check 7 in the thousands** | The invariant-S signature — shard seeds adjacent rather than strided. Would invalidate the pool's stated size even though every count reports healthy. |
| **any zero-coverage report** | **Failed to test.** Not a pass, not a green, and not scoreable — the run is repeated with the population fixed. |

---

## What would falsify the thesis

The thesis is: *the built pool's shipped bytes decode to exactly the puzzles that were drawn,
verified and graded, and every field the format promises is internally consistent.* Falsified by
any of:

- **a decode failure or round-trip mismatch** (check 1) — the codec is not total on real data;
- **any non-unique or undecided CP-SAT verdict** (check 3) — the round trip does not preserve the
  puzzle;
- **a solution that does not satisfy its own cages, or disagrees with its givens** (check 2);
- **a replayed shard whose pack differs by even one record** (check 4) — the pipeline is not
  reproducible;
- **any `hardestRung` disagreement** (check 8) — the stored difficulty signal is not what our
  ladder derives from the shipped artifact;
- **any id collision** (check 6) — the LRS key's foundational requirement fails.

Each is a real possible outcome. Recording them here, before any validation code is written, is
what makes the result a **score** rather than a story — and what keeps a green run from being
read as more than it is.
