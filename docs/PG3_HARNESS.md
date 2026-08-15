# PG3_HARNESS.md — the offline pool-generation harness

**The paper design for PG3, the sharded offline run that builds the shipped pool.** Written
before any harness code, and what that code is grounded against. If the implementation diverges
from this doc, one of them is wrong — reconcile before committing.

Read alongside `CLAUDE.md` (the invariants, the pre-generation decision, the pool scope, the
freeze — and **it wins on any conflict**), `docs/PG1_PACK_FORMAT.md` (the KPZ1 format PG3 emits
and the PG4 guard it must satisfy), and `docs/PG2_SOLVER_BUDGET.md` (the budget rules PG3 runs
under, in particular the `--dig-node-budget` requirement and the three triggers that reopen the
budget).

**PG3 is ASSEMBLY, not new algorithms.** Every measurement it depends on has already been taken:
the Hard-yield run, the givens sweep, and the 6×6-Easy confirm. What PG3 adds is the harness that
turns those measured pipelines into a pool.

---

## Status — what is SETTLED and what is REVISABLE

The distinction governs how each part of this document may be changed later. It is not cosmetic:
a mistake in the settled half is a decision to re-litigate, and a mistake in the revisable half
costs a re-run.

### ⛔ SETTLED — NOT re-litigated by this document

1. **Pack format = KPZ1**, authoritative in `docs/PG1_PACK_FORMAT.md`. PG3 emits it.
2. **Sharding = Model Y** — one `genSeed` per shard, process per seed, no shared state, no merge
   of puzzle streams. Initial generation and server top-up are the same operation.
3. **CP-SAT is the offline build-time uniqueness authority.** It never ships, and it never
   supplies tier (invariant #3).
4. **`SolverBudget.standard` stays 100,000**, and **`--dig-node-budget` stays REQUIRED with no
   default** (PG2).
5. **Pool scope** — Easy/Medium/Hard × {6×6, 9×9}, 4,000 each, no Beginner, no Expert. **9×9 Easy
   digs to N=12; everything else is givens-free; there is no 6×6 dig.**
6. **The four surplus levers** (below). ⛔ **Nothing graded is ever discarded.**
7. **No provenance sidecar.** `regenerate(id)` is the authoritative path; a second de-facto index
   is exactly the drift PG1's one-definition-one-parser discipline rejects.

### 🔄 REVISABLE — normal review; a mistake costs a re-run

`STRIDE`'s **value** (not whether striding happens — see invariant S), shard size, concurrency,
per-arm candidate budgets, the emission-cap value, the wave-loop tally mechanism, and the `pool/`
file layout.

---

## 0. Five findings that shape the design

**G1 — PG3 NEEDS NO NEW DRAW CODE.** Three of the pipeline's phases already exist, are committed,
and produced the runs this plan is sized from. Everything PG3 adds sits **downstream of grading**,
where no randomness is in scope. This is the strongest available answer to "assembly, not new
algorithms": the drawn population is *literally* the measured population.

**G2 — THE DRAW TOOLS SEED PER CANDIDATE, NOT ONCE PER RUN.** Each candidate comes from
`Random(genSeed + gridIndex)`, threaded grid → partition → dig within that candidate and nothing
else. `hard_yield_draw.dart`'s header states the intent: *"any single candidate is reproducible IN
ISOLATION with nothing drawn before it."* ⭐ **This is STRONGER than one long stream for
`regenerate(id)`** — a single stream would make candidate *n* depend on every draw before it — and
it is the direct cause of **invariant S**.

**G3 — CP-SAT IS NOT INTERNALLY MULTI-THREADED.** `model.py`'s `solve_uniqueness` sets
`solver.parameters.num_workers = 1` and `random_seed = 0`, with the reason in its own comment:
enumeration is only supported single-threaded, and one worker is what makes the run reproducible.
**Shard concurrency is therefore the only parallelism available**, and the tuning question is this
machine's core asymmetry (4 performance + 6 efficiency), not solver threads.

**G4 — SHARD SIZE AND SHARD CONCURRENCY ARE DIFFERENT PARAMETERS WITH DIFFERENT BOUNDS.**
`candidates_io.load_candidates` builds the whole candidate population in memory before adjudicating
any of it, and a 9×9 phase-A row measures ~2.2 KB on disk. **Concurrency** is bounded by cores;
**shard size** is bounded by phase B's peak memory × concurrency. Conflating them is how a run
that sizes fine on paper thrashes in practice.

**G5 — THE FULL POOL IS ROUGHLY 90 MINUTES SINGLE-THREADED, NOT MULTI-DAY.**

⚠️ **A PROJECTION FROM MEASURED PER-CANDIDATE COSTS, NOT A MEASURED RUN.** It is the sum of three
arms at their recorded costs (§3): ~160,000 × ~26 ms + ~333,000 × ~2.8 ms + ~4,000 × ~25 ms. **No
run at that scale has been taken; the calibration stage and then PG3 itself are what confirm it.**

⚠️ **This supersedes the "unattended multi-day run" framing that predates CP-SAT.** The stale sites
were CLAUDE.md's PG4 row and **`PG1_PACK_FORMAT.md`'s "PG4 VALIDATION GUARD"** section, both of
which describe PG4 as running *"before the multi-day run"*. ✅ **THE CLAUDE.md INSTANCE IS GONE** —
the CLAUDE.md compaction rewrote that row and the phrase went with it; `PG1_PACK_FORMAT.md`
annotates its own instance as superseded in place, at correction (a). *(The `PG2:106` use and
**CLAUDE.md's `SolverBudget.standard` bullet** in its engine implementation notes — the budget net
stopping a pathological pair from hanging an unattended multi-day run — have an intact argument
with a stale adjective, and are the reviewer's call. The `engine_history.md` uses are PG0-era record and
correctly frozen.)*

---

## 1. THE TWO CORRECTNESS INVARIANTS

Neither exists in any other committed file. Both are the reason this document precedes any harness
code, and both are stated with their mechanism and the failure they prevent — because **a reader
who sees only the rule and not the failure will simplify it back into the broken form.**

### ⛔ INVARIANT S — SHARD SEEDS ARE STRIDED, NOT ADJACENT

**`genSeed(k) = armBase + k × STRIDE`, where `STRIDE` is strictly greater than the maximum
`gridIndex` any single shard can consume.**

**The mechanism.** Both phase-A draw tools seed **per candidate**, not per run: a candidate is
drawn from `Random(genSeed + gridIndex)`, and `gridIndex` increments once per solved grid —
*including* grids whose partition the partitioner rejects. A shard drawing `T` candidates therefore
consumes the seed **interval** `[genSeed, genSeed + G]`, where `G` is its final `gridIndex`,
bounded by `--max-attempts` (default `target × 40`) rather than by `T`.

⚠️ **A SHARD DOES NOT CONSUME A SEED. IT CONSUMES AN INTERVAL OF SEEDS.** That is the whole of it,
and it is invisible to anyone reading `genSeed` as a run label rather than as an interval origin.

**The failure it prevents.** Under `genSeed(k) = armBase + k`, shards *k* and *k+1* consume
intervals that overlap in all but one seed. They build **the same solved grids**, and — the
partition being drawn from the same `Random` in the same order — the **same partitions**. Every
shard past the first is very nearly a duplicate of its predecessor. What that produces, in the
order it would be noticed:

- **Cross-shard duplicate content** — one puzzle, two ids, two packs.
- **PG4 check 7 fires across the whole pool.** Reporting duplicate `h` is check 7 working
  correctly — but it exists to surface *a rare coincidence at 6×6*, whose puzzle space is small. A
  report of thousands is a report nobody can triage.
- **The pool is a fraction of its stated size.** 24,000 records, far fewer distinct puzzles.
  Nothing throws, every manifest count is right, and the player meets the same puzzle under a
  different id — which **LRS, keying on the id, has no way to detect.**

⛔ **THIS IS AN INVARIANT, NOT A TUNING KNOB.** `STRIDE` has a value to choose; *whether seeds are
strided* does not. A launcher assigning `base + k` is not "using a small stride" — it is generating
a pool of duplicates that every downstream count reports as healthy.

**The value:** `STRIDE = 10,000,000`, against a worst-case per-shard `gridIndex` of ~200,000 (shard
size 5,000 × the 40× attempt cap). Roughly 50× headroom, free, in a 64-bit seed space.

⭐ **AND IT IS GUARDED, NOT MERELY DOCUMENTED.** The relation is executable —
**`shardSize × 40 < STRIDE`**, where 40 is `kDefaultAttemptsPerTarget`, read off both draw tools
rather than assumed — checked by **`pg3_assert_stride_safe`** at **every** launch of `run_pool.sh`
and `tune_shards.sh`, and pinned in `pool/lib_test.sh` from **both** sides: it clears at 249,999
and **refuses at 250,000**. A guard that never rejects is not a guard.

**Distinct `armBase` per arm as well.** The 9×9 Medium/Hard arm and the 9×9 Easy arm both draw the
**Easy profile at 9×9**, so overlapping intervals across arms would have the dig arm digging the
very grids the givens-free arm already shipped as Medium and Hard. Not a correctness failure — the
puzzles differ — but the pool would carry structure it does not advertise, and separating the arms
costs nothing. ⭐ **And the separation is GUARDED, not merely asserted to cost nothing:**
`pg3_assert_arms_disjoint` requires each arm's whole reach — `armBase + maxShards × STRIDE` — to
fall **strictly below** the next base, checked at every launch and pinned in `pool/lib_test.sh`
including the rejection of a pair spaced **exactly** the reach.

### ⛔ INVARIANT A — A CP-SAT CAP HIT ABORTS THE SHARD. IT NEVER DROPS THE ROW.

⭐ **THIS IS THE WRITE-SIDE TWIN OF PG1's LOUDEST WARNING.** PG1 forbids the **READER** from
inferring `i` from a record's array position. This forbids the **WRITER** from creating the gap
that would make position and `i` disagree in the first place. **From opposite ends, both smuggle
back the position-in-pack id scheme that was rejected outright.**

**The mechanism.** Phase B adjudicates under a wall-clock ceiling (`--time-limit`, 60 s in every
run to date). A candidate exceeding it returns `CpSatAbandoned` — undecided, neither unique nor
multiple. Because the ceiling is **wall clock**, the verdict for a candidate near it **is not a
function of the candidate**: it depends on machine load and thermal state. The same shard replayed
can decide it one time and abandon it the next.

**The failure it prevents.** Suppose an abandoned row is dropped and the shard continues. Phase D
assigns `index` by arrival order, so on the first run a candidate decides unique, grades Hard, and
becomes `9x9-hard-s<seed>-000317`; on the replay it abandons, is dropped, and **every subsequent
Hard keeper in that shard shifts down by one** — `000318` becomes `000317`, to the end of the pack.

⛔ **NOTHING THROWS, AND EVERY COUNT STILL AGREES.** `pack.count == puzzles.length` holds.
`id == format(packId, i)` holds — the ids were *rewritten consistently*. **PG4 check 5 passes.**
What fails is **check 4, the drift tripwire**, and it fails on nearly every record in the pack
simultaneously, reporting "the pipeline drifted" with nothing pointing at one undecided row 317
places earlier.

In the case that never reaches PG4 — a top-up shard appended after ship — the client's
`{puzzleId → lastServedAt}` record now refers to different puzzles than it did. **That is precisely
the LRS corruption the coordinate id scheme was chosen to prevent, arriving through the generator
instead of through the parser.**

**The rule, stated so it cannot be softened:**

⛔ **ABORT MEANS ZERO WRITTEN AND THE SEED RETIRED.**

- **Zero written.** No pack, no *partial* pack, no manifest entry, no `DONE` marker. The shard
  directory is kept for diagnosis and contributes nothing to the pool. ⚠️ **A partial pack is the
  worst outcome available** — it is the gap, made durable.
- **The seed is SPENT.** The re-run launches the **next strided seed, never the same one.**
  Re-running the same `genSeed` redraws the identical population up to the cap-hit candidate — same
  work, same undecided row, most likely the same abort — and would collide with any output that
  survived.
- **Loud, not logged-and-continued.** Reported by seed and by candidate id in the run report.

**The bar costs nothing, measured.** Cap hits stand at **0 across 12,000+ adjudications** (the
Hard-yield run and the givens sweep) plus **0 across 500** more at 6×6. It has never fired. It
exists because the failure it prevents is silent, durable, and diagnosed far from its cause.

**Two consequences of the same reasoning — NOT further invariants:**

1. **PG3 never passes `--max-wall-minutes`.** The soft wall stop writes a trailer and stops
   mid-population, making the drawn candidate set a function of the clock — the same
   nondeterminism as a dropped cap-hit row, one phase earlier.
2. **A phase-A trailer reading `complete:false` aborts the shard before phase B**, under the same
   zero-written / seed-retired terms.

### ⭐ The two invariants compose, and the composition is the guarantee

Striding says no two shards ever draw from the same seed interval. Seed-retirement-on-abort says
**no interval is ever drawn from twice.** Together: **every shard in the pool's entire history
occupies a disjoint seed interval, used exactly once.** Neither gives that alone — striding without
retirement lets a re-run reuse an interval; retirement without striding retires an interval that
overlaps its neighbours anyway.

---

## 2. The pipeline — A → B → C → D → E

**A shard is a sequential FOUR-phase pipeline in its own directory — A→D.** Phase E is pool-level.

⚠️ **THREE DIFFERENT COUNTS LIVE IN THIS SECTION AND THEY ARE DIFFERENT NUMBERS ON PURPOSE.**
Stated as a list because the previous version of this paragraph collapsed them and was wrong for
it, and because a bare "three of four" invites a reader to recount from the table and get a fourth
answer:

- **6 TABLE ROWS** — A, A′, B, C, D, E.
- **5 PIPELINE PHASES** — A(/A′), B, C, D, E. **A′ is an ALTERNATIVE IMPLEMENTATION of phase A, not
  a phase of its own**: a shard runs one or the other, never both.
- **4 SHARD PHASES** — A(/A′), B, C, D. **Phase E is not among them.**

⚠️ **The unchanged count splits on the same distinction.** **FOUR ROWS are marked UNCHANGED** (A,
A′, B, C), but **a shard runs THREE unchanged phases** — its one draw tool, then B, then C. Only
**D** is new to the shard; **E** is the pipeline's other new tool and runs once for the whole pool.
*(Counted by hand: `rows` and `phases` are not in the counted-phrase sweep's noun list, so the
sweep cannot see any of these claims.)*

⛔ **PHASE E IS NOT A SHARD PHASE — a correction to this document's original A→E framing, made
against the built harness (`24ca37e`).** `pg3_manifest.dart` scans every pack on disk, checks id
uniqueness across the whole pool, and **aborts when an in-scope bucket is short of target, with no
escape flag.** On shard 1 of ~100 every bucket is short, so a per-shard phase E would abort every
shard until the last one — and **that abort would be indistinguishable from a real failure**, which
is the worst property an unattended run can have. It would also put ~100 shards in contention over
one `manifest.json`.

**The rest of this document already assumed the pool-level reading**, which is why the A→E framing
was the outlier rather than the rule: `DONE` is written after **phase D** (§4), the wave loop calls
`--tally` *between* waves (§4), and §7 calls phase E *"the one process that sees every pack."*

| phase | tool | what it does | status |
|---|---|---|---|
| **A** | `engine/tool/hard_yield_draw.dart` | givens-free draw; `--grid-size`, `--profile`, `--seed`, `--target` | **UNCHANGED** |
| **A′** | `engine/tool/givens_sweep_draw.dart` | draw + dig; `--givens`, `--dig-node-budget` REQUIRED | **UNCHANGED** |
| **B** | `spike/cpsat/run_hard_yield.py` + `model.py` | CP-SAT uniqueness adjudication | **UNCHANGED** |
| **C** | `engine/tool/hard_yield_grade.dart` | grades the uniques; emits `tier` and `hardestRung` | **UNCHANGED** |
| **D** | `engine/tool/pg3_pack.dart` | routes graded keepers to per-tier packs; KPZ1 + hash | **NEW** |
| **E** | `engine/tool/pg3_manifest.dart` | selection, `fileHash`, id uniqueness, duplicate-`h` report | **NEW — POOL-LEVEL, run ONCE** |

**Why the process split is kept rather than fused into one program.** Each phase is separately
timed, separately killable, and separately resumable; phase B stays unchanged for a third
consecutive run; and the correctness ordering the generator enforces — **uniqueness strictly before
grading** — survives the split, because phase C grades only rows phase B returned `UniqueSolution`.

**⛔ PG3 does not loop `KillerGenerator.generate`, and that is verifiable by absence.** Neither draw
tool constructs a `KillerGenerator`; phase C imports the barrel but never names it; and
`pg3_pack.dart` / `pg3_manifest.dart` import neither `killer_generator.dart`, `killer_solver.dart`,
nor `solved_grid_builder.dart`. **The only Dart uniqueness call anywhere in the pipeline remains
`GivensDigger`'s per-removal gate**, reached through `--dig-node-budget`. PG2's trigger 1 does not
fire, and `SolverBudget.standard` is read by no path here.

**The frozen pair is untouched.** Nothing in this design imports, names, or can reach
`cage_partitioner.dart` or `cage_size_profile.dart`; the driver consumes the partition they
produce through the barrel-exported public API. The standing check must still print nothing:

```
git diff --stat de61f3b -- engine/lib/src/cage_partitioner.dart \
                           engine/lib/src/cage_size_profile.dart
```

---

## 3. The arms and the draw split

The mode is chosen by one rule:

> **Dig iff `gridSize == 9 && arm == easy`. Everything else draws givens-free.**

| arm | phase A | profile | givens | tiers packed | measured candidates per keeper |
|---|---|---|---|---|---|
| `9x9-mh` | `hard_yield_draw --grid-size 9` | `easy` | 0 | medium, hard | Hard **~40** (±10%), Medium **~20** (±7%) |
| `9x9-easy` | `givens_sweep_draw --givens 12` | `easy` | 12 | easy | **~1.0** rows per keeper |
| `6x6-all` | `hard_yield_draw --grid-size 6` | `easy` | 0 | easy, medium, hard | Easy **21.7** (±21%), Medium **10.6** (±15%), Hard **83.3** (±41%) |

Sources: `spike/results/hard_yield.md`, `spike/results/givens_sweep.md`,
`spike/results/six_by_six_easy.md`.

Three properties, each load-bearing:

- **Every arm draws with the `easy` profile.** At 9×9 that is the **profile inversion** — draw Easy
  to get Hard — which is a standing production instruction and **9×9-only**. At 6×6 the Easy
  profile simply yields a healthy spread across all three tiers, and the inversion **does not
  transfer**. `drawProfile: "easy"` on a `tier: "hard"` pack is correct, not a typo.
- **`--warmup 0` on every PG3 invocation.** Warmup exists to keep JIT noise out of *timing
  statistics*, which PG3 does not care about; a warmup row is a perfectly good puzzle, and
  discarding it would waste inventory. Both tools accept `0`.
- **The 6×6 dig is impossible by construction, not by convention.** `givens_sweep_draw.dart`
  hardcodes `GridConfig.classic9()` and has no `--grid-size`, so `GivensDigger` is unreachable from
  any 6×6 path without a code change.

### Projected candidate budgets

| arm | bound by | candidates | over-delivers | projected wall (1 thread) |
|---|---|---|---|---|
| `9x9-mh` | Hard | **~160,000** (band ~142k–174k) | Medium ~8,000 | ~69 min |
| `9x9-easy` | Easy | **~4,000-odd** | — | ~2 min |
| `6x6-all` | Hard | **~333,000** (band ~196k–470k) | Easy ~15,000, Medium ~31,000 | ~16 min |

⚠️ **THE 6×6 HARD RATE RESTS ON n = 6** — six Hard keepers in 500 candidates, ±41%, and the results
doc itself declines to state it as firm. **Every other rate rests on n ≥ 101.** It drives the
largest candidate budget in the run, which is exactly why the calibration stage exists (§8) and why
the wave loop (§4) does not depend on the projection being right.

---

## 4. The sharded driver (Model Y)

**A shard is one `run_shard.sh` invocation:** phases **A→D**, one `genSeed`, one directory, nothing
shared. `run_pool.sh` launches shards in **waves of `--concurrency`**, and invokes **phase E once,
at pool level**, after the loop converges (§2).

| parameter | purpose |
|---|---|
| `--arm` | `9x9-mh` \| `9x9-easy` \| `6x6-all`; selects draw mode, profile, givens, targets |
| `--arm-base-seed` | the arm's `armBase` |
| `--seed-stride` | default 10,000,000 — **invariant S**, and the value is what is tunable |
| `--shard-size` | candidates per shard; bounded by phase B memory (G4) |
| `--concurrency` | shards running at once; bounded by cores, measured (§8) |
| `--bucket-target` | per-**BUCKET** target, default 4,000 — the pool target the wave loop compares the tally against. ⛔ **Six buckets `(gridSize, tier)`, never six tiers.** *(Renamed from `--per-tier-target`, described here as a "per-shard tier target" — a quantity NO tool accepts: phase D takes only `--emission-cap`, and the only per-shard bound is `--shard-size`.)* |
| `--run-label` | shard-directory prefix, default = `--arm`. Keeps a tuning run's directories outside the production glob — `9x9-mh-s*` does not match `9x9-mh-tune-s*` — so a tuning seed is never inverted against the production `armBase`, where it would be off-grid and refused |
| `--emission-cap` | the should-never-bind net (§5) |
| `--cpsat-time-limit` | passed to phase B; 60 s, the value every run to date used |
| `--dig-node-budget` | **`9x9-easy` only, REQUIRED there, no default** (PG2) |
| `--out-root` | default `pool/out` |
| `--force` | the only way past the no-overwrite guard |

**No collisions, by construction:**

1. **Strided `genSeed` per shard** (invariant S) — disjoint drawn populations.
2. **Distinct out-dir per shard** — `pool/out/runs/<arm>-s<genSeed>/`. Phase B writes beside its
   input and phase C beside that, so every path is inside the shard's own directory.
3. **No-overwrite guard.** ⚠️ Phase A *warns and proceeds* when a file of the same parameters
   exists — acceptable for a measurement run, dangerous for an unattended production one. The guard
   lives in the orchestrator: **refuse to launch into a directory holding a `DONE` marker or a
   trailer-bearing phase-A file, unless `--force`.**
4. **`DONE` written only after phase D succeeds**, which makes resume trivial: re-launch, and
   completed shards skip.

   ⛔ **CORRECTION — this bullet read *"incomplete shard directories are removed and their seeds
   retired."* THAT WAS WRONG, and it is corrected here rather than reworded.** It is not a phrasing
   preference: **removing the directory destroys the retirement it claims to perform.**

   **The shard directory's EXISTENCE is what retires the seed.** `pg3_next_shard_index` scans
   `runs/<label>-s*`, inverts each name to `k = (genSeed − armBase) / STRIDE`, and returns
   `max(k) + 1`. Delete a directory and **`k` REGRESSES** — the next resume re-issues a spent seed,
   redraws the identical population, and writes it under a second `packId`. That is duplicate
   content produced by the recovery path: **the invariant-S failure arriving through resume instead
   of through the launcher, and invisible to every count that would report on it.**

   **Nothing else on disk can serve as the ledger**, and each was checked against the tools rather
   than assumed:

   - **`packs/`** records only *successful* seeds — an aborted shard writes zero packs by
     construction, since `writePacks` is `runPhaseD`'s last statement. The seed that must not be
     re-issued is exactly the one absent. It under-records successes too: a shard whose keepers all
     stalled writes **no pack at all and still exits 0**.
   - **`manifest.json`** is a *selection*, not an inventory — `buildManifest` lists
     `selection.listed` only, so reserve packs are deliberately absent — and it does not exist
     until finalization.
   - **A counter file** would be a second source of truth able to drift from the directories, and a
     `kill -9` would leave it unwritten. Same reasoning that declined the provenance sidecar
     (**D4**).

   ⚠️ **The `DONE` / `ABORTED` marker is for DIAGNOSIS and for the launch guard — NOT for
   durability.** An orphan directory carrying no marker at all still retires its seed correctly;
   `run_pool.sh` stamps it `ABORTED` on the next run only so it is diagnosable. **Therefore: mark,
   never delete.**

**The wave loop.** After each wave, `pg3_manifest.dart --tally` scans `pool/out/packs/` and prints
plain `<grid> <tier> <count>` lines — one per pool bucket, zeros included; the orchestrator sums
them and launches another wave only while a wanted **bucket** is short. ⭐ **The arm's shard count
is therefore not fixed in advance — it self-corrects against the measured yield**, so a mis-sized
projection costs one extra wave rather than a re-run. JSON parsing stays in the one process that
already owns it; the shell does integer arithmetic and nothing else.

⚠️ **THREE FIELDS, NOT TWO — THIS DOCUMENT SPECIFIED TWO, AND TWO WAS WRONG.** The pool is six
buckets, so a tier alone does not name one: an orchestrator reading `hard <count>` sums 6×6 and 9×9
Hard together and would stop the `6x6-all` arm on inventory the `9x9-mh` arm produced. Each arm
draws ONE geometry, so the loop must filter the tally by the arm's geometry before comparing against
target — and the grid field is what lets a shell do that with `read` alone. Zeros are printed so the
shell never has to handle a missing key. **The tally mechanism is listed REVISABLE in the Status
section; this is that latitude being used, not a decision being reopened.**

---

## 5. Surplus — the four levers

⛔ **NOTHING GRADED IS EVER DISCARDED.** A keeper has already paid the expensive part — it is
CP-SAT-adjudicated and graded — so over-target keepers are **inventory**, which is the whole of F4
and the whole point of Model Y making initial generation and top-up the same operation. The
over-delivery problem is solved by **stopping the draw**, never by throwing work away.

**Lever 1 — EMISSION CAP (per shard, per tier): a net, not a policy.** Phase D writes every keeper
into its tier accumulator up to a generous ceiling; anything beyond is **counted and logged by
tier**, never silently dropped. **It should never bind, and that is the point** — shard size
already bounds a shard's keeper count, so the cap exists only so one pathological shard cannot
write an unbounded pack into an unattended run. Same job and same justification as
`SolverBudget.standard` under PG2: it converts an unbounded surprise into a bounded, reported one.

**Lever 2 — DRAW STOP (per arm, orchestrator): where over-delivery is actually solved.** The wave
loop stops launching once every wanted bucket has reached target — which, Hard being scarcest
everywhere, means "stop when Hard is satisfied."

**Lever 3 — MANIFEST SELECTION (phase E): what SHIPS, decided separately from what EXISTS.** ⭐ PG1
defines the manifest as *"which packs make up each tier's shipped pool"* — **a selection, not an
inventory.** Phase E lists packs per **BUCKET** in deterministic `packId` order until that bucket's
target is met. Selection overshoots to the nearest pack boundary, because a pack is the granule;
packs are never trimmed, since trimming would mint `i` gaps for a cosmetic reason.

⛔ **THE SELECTION KEY IS THE BUCKET `(gridSize, tier)`, NEVER THE TIER ALONE — AND PG1's PHRASING,
QUOTED ABOVE, IS WHAT MAKES THE MISTAKE EASY.** The pool is **six buckets at 4,000**, so `9x9-hard`
and `6x6-hard` carry separate targets. A tier-keyed selection holding 4,000 9×9 Hard packs and no
6×6 Hard packs reads *"hard: 4,000"*, satisfies its target, and writes a manifest in which **6×6
Hard is simply absent** — nothing throws, every count it prints agrees, and the app ships a tier
with no puzzles in it. It is the same defect CLAUDE.md flags on `kPoolTargets` (*tier-keyed, and
correct only because all six buckets carry the same number*). **Phase E is where the second key
stops being anticipated and becomes required, because phase E is the process that decides ABSENCE.**

⛔ **AN IN-SCOPE BUCKET THAT CANNOT REACH TARGET ABORTS, WITH NOTHING WRITTEN.** No escape flag. A
manifest listing a three-quarters-full Hard bucket is the partial-pack failure one level up: it
ships, and every count agrees. `--tally` is the tool for looking at a pool mid-build, and PG4's
small pool passes `--target 100` rather than asking for a softer bar.

⛔ **A PACK OUTSIDE THE SIX BUCKETS IS RESERVE, REPORTED, NEVER A FAILURE.** A `beginner` or
`expert` pack has no target and therefore cannot be short. A stray pack must not be able to fail a
run that is otherwise complete.

| 6×6 Medium, worst case | |
|---|---|
| drawn, adjudicated, graded, **written to packs** | ~31,000 |
| **listed in the v1 shipped manifest** | ~4,000, to the nearest pack boundary |
| **held as reserve, zero work to activate** | ~27,000 |

**Lever 4 — RESERVE IS NEGATIVE SPACE.** There is **no machine-readable reserve file.** The reserve
is defined as *packs on disk the manifest does not list*. Phase E **prints** it; the run report
records it. One index, one parser — the same reasoning that declined the provenance sidecar.

Activating reserve stock later is **literally the top-up operation**: append a `packs` entry, bump
`manifestRevision`, leave existing entries untouched. Model Y paying off on the first run rather
than hypothetically.

---

## 6. The determinism obligation

**PG1 names it and PG3 must deliver it:** reproducing `(gridSize, tier, genSeed, index)` means
reproducing the whole draw — the solved grid, the partition under the recorded `drawProfile`, and
for Easy the digger's own RNG consumption.

**The RNG stream.** Per-candidate seeding (G2): `Random(genSeed + gridIndex)`, threaded grid →
partition → dig within a candidate and nothing else. `(genSeed, gridIndex)` fully determines the
puzzle. No change to either draw tool is needed — this is already delivered.

**The routing layer consumes no randomness, structurally.** `pg3_pack.dart` and
`pg3_manifest.dart` **import no `dart:math` at all**, inheriting the precedent
`hard_yield_grade.dart` already set — it hand-rolls `_sqrt` by Newton's method specifically so
`Random` never enters scope, and says so. There is no `Random` to construct, which makes the claim
compiler-checkable rather than reviewed.

**`regenerate(id)` = SHARD REPLAY, and that is the authoritative path.** The record carries
`{id, i, p, s, h, r}` and no `gridIndex`, so a single puzzle cannot be regenerated from its id in
isolation. Replaying the shard with its recorded parameters reproduces the identical output, which
is **stronger** than per-record regeneration: it verifies the whole shard at once. This is what
powers PG4 check 4.

⚠️ **Replay is exact only because of invariant A.** A pipeline that dropped undecided rows would
produce a different keeper set on replay, and `regenerate(id)` would be meaningless — the tripwire
would fire on drift that was really nondeterminism.

---

## 7. What PG3 emits, against PG4's seven checks

PG1 defines **seven** checks. Each row below separates two different things that are easy to
conflate: **what PG3 EMITS** so the check is possible, and **where the check RUNS**. PG3 does not
run PG4.

| # | PG1 check | what PG3 EMITS to make it checkable | where it RUNS |
|---|---|---|---|
| **1** | Well-formed | KPZ1 `p` encoded from a live `KillerPuzzle`; phase A already throws on a partition that does not tile the grid | PG4 |
| **2** | Solution consistency, element-wise | `s` = the phase-A solved grid the cage sums came from, preserved through the dig and phase B's payload carry-forward; phase C's cross-solver gate has already asserted the Grader's board equals it | phase C (gate) **and** PG4 |
| **3** | Uniqueness — CP-SAT, never the Dart search | only rows phase B returned `UniqueSolution` reach the pack; invariant A makes that set deterministic | phase B (build) **and** PG4 re-adjudicates its sample |
| **4** | Drift tripwire | `h` = `sha256-128` over the canonical bytes, computed tool-side; shard replay is the `regenerate` path | PG4 and every top-up |
| **5** | Checked redundancies | `id == format(packId, i)` and nibble-count `== pack.givens` asserted **at write time**; `tierFor(r, config) == pack.tier` holds by construction since routing *is* `tierFor`; geometry duplicated into `p`; `count == puzzles.length` | phase D (write) **and** PG4 re-derives independently |
| **6** | Global id uniqueness across the whole manifest | strided seeds × per-pack `index` from 0 make it structural; phase E is the one process that sees every pack | phase E **and** PG4 **and** every top-up |
| **7** | Duplicate-content report | `h` present on every record; phase E reports duplicates across packs, distinguishing a **duplicate puzzle** (same `h`, same `p`) from a **hash collision** (same `h`, different `p`) | phase E (report) **and** PG4 |

**Check 5's `tierFor` row is a checked redundancy, not a tautology.** Phase D routes *by* our
grader's tier, so the equality holds when the writer is correct — and PG4 re-derives it from the
stored `r` against `TierTable`, which is what catches a writer that was not.

**⭐ Phase E strengthens check 6 beyond PG1's bar.** PG1 requires id uniqueness *across the
manifest*. Phase E additionally checks it across **every pack on disk, listed or not** — because a
collision sitting in reserve is latent and would otherwise fire only at a future top-up, far from
the context needed to diagnose it. Loud at build time, same logic as the content-hash tripwire.

### ⚠️ A PG4 seam, named here so PG4 does not meet it cold

**Check 3 must re-adjudicate with CP-SAT, but CP-SAT reads `KillerPuzzle.toJson` via
`corpus_io.parse_puzzle` — not KPZ1.** The resolution is a Dart `tool/pack_dump.dart` decoding a
pack into a phase-A-shaped JSONL, so `candidates_io` and `run_hard_yield.py` run unchanged again.
PG1 already notes `pack_dump.dart` as *"noted, not built."* ⛔ **The alternative — a Python KPZ1
decoder — is a second parser, exactly what `corpus_io`'s own docstring warns is how an `[r,c]`
transpose bug gets reintroduced.** **Scoped to PG4, not PG3**, including its known wrinkle: a
dumped pack has no `gridSeed` or timing fields, so the dump must synthesize what `candidates_io`
requires.

---

## 8. Measurement — two runs, never collapsed into one

They measure **different quantities** and are reported separately.

**The calibration run — per-keeper YIELD.** One small shard per arm, full pipeline. It replaces the
n = 6 6×6 Hard rate with something sized at PG3 scale, and it sizes wave 1 and the ETA.

⛔ **It is gated on the `kPoolTargets` fix (`c257126`), which landed first** — phase C's projection
block reads that constant, and calibrating against the stale `easy: 1500` would have produced a
number wrong by 2.7× in the one tier whose buildability was longest in question.

⚠️ **Calibration is NOT correctness-critical.** The wave loop self-corrects against actual yield, so
calibration sizes the first wave and the estimate and nothing else. That is the right relationship:
a measurement the run improves on rather than depends on.

**The shard-count run — THROUGHPUT.** Fixed total work (8 shards × 1,000 candidates on the
`9x9-mh` arm), executed at concurrency **2, 4 and 8**; report total wall clock, candidates/second,
speedup versus concurrency 2, and **per-shard wall so the P/E core skew is visible rather than
averaged away.**

**Measured, not guessed — but not for the reason first assumed.** CP-SAT's internal threading is
ruled out by reading `model.py` (G3). What remains unpredictable is this machine's 4P/6E split —
shards landing on efficiency cores run materially slower, and wall clock is `max(shard)`, not
`total / N` — plus the Dart/Python phase mix within each shard. Whatever it says, **`--concurrency`
stays a parameter**; the tuned value is recorded in the run report and `pool/README.md`, never
baked in.

---

## 9. Scope — what PG3 does NOT build

- **Seen-state, `lastServedAt`, LRS, serving order, next-unseen selection** — step 8, app layer,
  per player. PG3 emits ids and stores no timestamps. ⛔ **Pack order and `index` order are not
  serve order.**
- **The step-8 pool loader** — lazy-versus-eager pack loading, memory strategy, top-up download.
  PG1 already records that as a step-8 question.
- **Promotion into `app/assets/` and `app/pubspec.yaml`** — a ship step, its own reviewed act, and
  one that trips CLAUDE.md's iOS-build / `Podfile.lock` rule. PG3 writes to a gitignored
  `pool/out/`; nothing lands in `app/`.
- **The soft milestone acknowledgement on genuine exhaustion** — a deferred product call, not built
  toward.
- **T (tier calibration).** ⛔ **PG1's hard sequencing gate stands unweakened: tier is baked into
  the id, so a post-ship `TierTable._byRung` recalibration is an id-changing event. T must be
  settled before the pool ships, or the one-time re-serve accepted as a known cost.** PG3 does not
  settle it and must not be read as doing so.

**One boundary worth naming:** the KPZ1 codec lives in `engine/lib/src/` and is exported from the
barrel, because the app must eventually **decode** packs. That is shared substrate PG4 also needs
for check 1 — not step 8's loader — and it is the one PG3 artifact that ships inside the app.

---

## Six decisions, recorded with their reasoning

| # | decision | resolution |
|---|---|---|
| **D1** | Fuse the pipeline into one process, or keep the phase split? | **KEEP THE SPLIT.** Separately timed, killable and resumable; phase B stays unchanged; and the uniqueness-before-grading correctness ordering survives the split because phase C grades only `UniqueSolution` rows. |
| **D2** | Write fresh draw/grade tools, or reuse the measured ones? | **REUSE, UNCHANGED.** Phases A, A′, B and C are the exact tools that produced the Hard-yield run, the givens sweep and the 6×6 confirm — so PG3's population *is* the measured population, with no re-derivation risk. |
| **D3** | Over-target keepers: discard, or keep? | **KEEP, up to the emission cap.** A keeper has already paid CP-SAT and grading. Over-delivery is bounded by **stopping the draw**, not by discarding graded work. |
| **D4** | A provenance sidecar mapping `id → gridIndex`? | **NO.** Non-authoritative, therefore a second reader that can drift from the canonical source. `regenerate(id)` is the authoritative path and the run envelopes already carry the seed for debugging. |
| **D5** | Manifest lists everything drawn, or a selection? | **A SELECTION**, with reserve as negative space. It is what PG1 defines the manifest to be, it bounds the shipped asset without discarding work, and it makes reserve stock a one-line append later. |
| **D6** | Where the harness lives | **`pool/`, a new top level.** `spike/` is labelled throwaway measurement scaffolding at multiple sites; PG3 produces the shipped asset. `pool/out/` is gitignored. |

---

## Obligations this design creates

**On the KPZ1 commit — the `Cage` cell-sort pinning test lands in the SAME commit as the builder.**
PG1 names it REQUIRED, and KPZ1's byte stability rests on it (PG1 finding F1). A builder committed
without it is a hash taken over an unpinned assumption. ⛔ **And `engine/lib/src/kpz1.dart` must
contain no `import 'package:` line at all** — intra-package imports are relative, so that single
greppable bar is what keeps `crypto` a `dev_dependency` used only by tools and keeps D3's promise
that the shipped app's dependency footprint does not change.

**On PG4 — `tool/pack_dump.dart`**, per §7's seam. PG4's problem, named here so it is inherited
rather than discovered.

**On the freeze — nothing.** This design needs nothing from `cage_partitioner.dart` or
`cage_size_profile.dart`, imports neither, and reaches neither. The freeze stands untouched, and
the standing diff check must still print nothing.

**On the archive-reconciliation bundle — three routed items, flagged and not fixed here:**
CLAUDE.md's PG4 row and `PG1_PACK_FORMAT.md`'s "PG4 VALIDATION GUARD" (the "multi-day run" framing,
per G5 — ✅ **the CLAUDE.md half is since GONE, removed by the CLAUDE.md compaction**), and
`engine_history.md`'s pool-scope bullet (the *"verify it before PG3's run"* volume caveat, discharged by
`abedb4e` — the same defect as the bundle's existing `hard_yield.md` §7 item, at a site the bundle
does not yet list).
