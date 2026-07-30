# pool/ — the PG3 offline pool-generation harness

**The sharded offline run that builds the shipped pool.** Four shell scripts and a
test, wrapping five phase tools that already exist and are unchanged.

**PG3 is ASSEMBLY, not new algorithms.** Every measurement it depends on has been
taken — the Hard-yield run, the givens sweep, the 6×6-Easy confirm — and every phase
tool it calls is the one that produced them. What this directory adds is the harness.

Read alongside `docs/PG3_HARNESS.md` (the paper design), `docs/PG1_PACK_FORMAT.md`
(the KPZ1 format phases D/E emit) and `docs/PG2_SOLVER_BUDGET.md` (why
`--dig-node-budget` is required). **`CLAUDE.md` wins on any conflict.**

---

## The two invariants

Both are stated with the failure they prevent, because **a reader who sees only the
rule will simplify it back into the broken form.** Both failures are silent: nothing
throws, every count agrees, and a uniqueness check calls every affected puzzle
correct — because every affected puzzle *is* correct. Only the pool is wrong.

### ⛔ INVARIANT S — shard seeds are STRIDED, not adjacent

`genSeed(k) = armBase + k × STRIDE`, `STRIDE = 10,000,000`.

**A shard does not consume a seed. It consumes an INTERVAL of seeds.** Both draw
tools seed *per candidate* — `Random(genSeed + gridIndex)` — and `gridIndex`
increments once per solved grid built, *including* grids whose partition the
partitioner rejects. A shard therefore occupies `[genSeed, genSeed + G]`, where `G`
is bounded by `--max-attempts` (default `target × 40`) rather than by the shard size.

At the production shard size:

```
worst interval  = 5,000 × 40 = 200,000 seeds
STRIDE          =             10,000,000
headroom        =                     50×
```

`pg3_assert_stride_safe` refuses to launch unless `shardSize × 40 < STRIDE`.

**Under `armBase + k`** shards *k* and *k+1* would build the same solved grids and,
the partition being drawn from the same stream in the same order, the same
partitions. Every shard past the first would be very nearly a duplicate of its
predecessor: one puzzle under two ids, a pool a fraction of its stated size, and
**PG4 check 7 firing on thousands of records** in a check built to surface a rare
coincidence at 6×6.

**Distinct `armBase` per arm**, because `9x9-mh` and `9x9-easy` both draw the Easy
profile at 9×9 — a shared base would have the dig arm digging the very grids the
givens-free arm already shipped.

| arm | `armBase` | reach at 10,000 shards |
|---|---|---|
| `9x9-mh` | `1,000,000,000,000` | `1.1e12` |
| `9x9-easy` | `2,000,000,000,000` | `2.1e12` |
| `6x6-all` | `3,000,000,000,000` | `3.1e12` |
| *tuning* | `9,000,000,000,000` | `9.1e12` |

`4/5/6 × 10¹²` are **reserved for the first server top-up epoch**, so top-up seeds
are disjoint from the v1 run's by construction. `pg3_assert_arms_disjoint` checks
the bound, strictly, at every launch.

### ⛔ INVARIANT A — an abort writes ZERO and SPENDS the seed

A phase failure, a phase-A trailer reading `complete:false`, or **any CP-SAT cap
hit** aborts the shard: no pack, no partial pack, no manifest entry, no `DONE`.

**A partial pack is the worst outcome available** — it is a gap in the `index`
sequence, made durable. Phase D assigns `index` by arrival order, so one dropped row
shifts every later id in the pack down by one. Nothing throws, `count ==
puzzles.length` still holds, `id == format(packId, i)` still holds, **PG4 check 5
still passes** — and check 4, the drift tripwire, fires on nearly every record at
once with nothing pointing at the undecided row 300 places earlier. After ship, in a
top-up, the same shift silently corrupts the client's `{puzzleId → lastServedAt}`
record: **the LRS corruption the coordinate id scheme exists to prevent, arriving
through the generator instead of through the parser.**

⚠️ **The cap-hit check is not redundant with phase B's exit code.** Paraphrasing
`run_hard_yield.py`'s own header: verdict counts, timings and cap hits are only
*observed and printed*, and its non-zero exits are the correctness gate and the
start/end probe's verdict check. **A cap hit is neither, so the process returns 0.**
A shard whose rows hit the cap exits clean. `pg3_cap_hit_count` is what stands
between that and a durable gap.

### ⭐ The two compose, and the composition is the guarantee

Striding says no two shards draw from the same interval. Retirement says no interval
is drawn from twice. Together: **every shard in the pool's entire history — initial
build, tuning, and every future top-up — occupies a disjoint seed interval, used
exactly once.**

---

## ⛔ NEVER DELETE A SHARD DIRECTORY

**The directory's existence is what retires the seed.** `pg3_next_shard_index` scans
`runs/<label>-s*`, inverts each name to `k`, and returns `max(k) + 1`. Delete one and
`k` regresses — the next resume re-issues a spent seed and redraws that population
under a second pack id.

Nothing else on disk can serve as the ledger, and each was checked rather than
assumed:

- **`packs/`** records only *successful* seeds — an aborted shard writes zero packs
  by construction. It under-records successes too: a shard whose keepers all stalled
  writes **no pack at all and still exits 0**.
- **`manifest.json`** is a *selection*, not an inventory (reserve packs are
  deliberately unlisted), and does not exist until finalization.
- **A counter file** would be a second source of truth that can drift from the
  directories, and a `kill -9` would leave it unwritten — the same reasoning that
  declined PG1's provenance sidecar.

**`DONE` / `ABORTED` are for diagnosis and for the launch guard, not for
durability.** An orphan directory with no marker at all still retires its seed
correctly; `run_pool.sh` stamps it `ABORTED` on the next run only so it is
diagnosable.

---

## Layout

```
pool/
  lib.sh          pure helpers — no side effects, no tool invocation
  lib_test.sh     assertions over lib.sh          → bash pool/lib_test.sh
  run_shard.sh    ONE shard: phases A → B → C → D
  run_pool.sh     waves of shards + the tally loop + phase E once
  tune_shards.sh  the throughput run
  out/            GITIGNORED
    runs/<label>-s<genSeed>/   candidates / verdicts / grades / DONE|ABORTED
    packs/<packId>.json        phase D output, shared across shards
    logs/                      per-shard logs from run_pool.sh
    tune/                      throughput report
    manifest.json              phase E output
```

---

## The arms

Mode is chosen by **one rule: dig iff `gridSize == 9 && arm == easy`.** Everything
else draws givens-free.

| arm | phase A | givens | packs | measured candidates per keeper |
|---|---|---|---|---|
| `9x9-mh` | `hard_yield_draw --grid-size 9` | 0 | medium, hard | Hard **~40** (±10%), Medium **~20** (±7%) |
| `9x9-easy` | `givens_sweep_draw --givens 12` | 12 | easy | **~1.0** rows per keeper |
| `6x6-all` | `hard_yield_draw --grid-size 6` | 0 | easy, medium, hard | Easy **21.7** (±21%), Medium **10.6** (±15%), Hard **83.3** (±41%) |

Sources: `spike/results/hard_yield.md`, `spike/results/givens_sweep.md`,
`spike/results/six_by_six_easy.md`.

⚠️ **`--profile easy` on an arm that packs HARD is CORRECT, not a typo.** At 9×9 the
**profile inversion** is a standing production instruction — *to produce Hard 9×9,
draw with the Easy profile* — because sparser cages leave a partition
**underdetermined, not difficult**, and it dies at the uniqueness gate. At 6×6 the
Easy profile simply yields a healthy spread across all three tiers, and **the
inversion does not transfer.** Profile names describe the *bias applied*, not the
*tier produced*.

⚠️ **THE 6×6 HARD RATE RESTS ON n = 6.** Every other rate rests on n ≥ 101. It drives
the largest candidate budget in the run — which is why the wave loop self-corrects
against actual yield rather than trusting the projection.

⛔ **Medium and Hard get no givens at either size. 6×6 Easy ships givens-free.** N=12
is a **9×9 Easy** number.

---

## Running it

Rohan runs these; nothing here is run from a Claude session.

```bash
# See everything without executing anything — start here.
bash pool/run_pool.sh --arm 9x9-mh --shard-size 5000 --concurrency 8 \
     --out-root pool/out --dry-run

# One arm.
bash pool/run_pool.sh --arm 9x9-mh   --shard-size 5000 --concurrency 8 --out-root pool/out
bash pool/run_pool.sh --arm 6x6-all  --shard-size 5000 --concurrency 8 --out-root pool/out
bash pool/run_pool.sh --arm 9x9-easy --shard-size 5000 --concurrency 8 --out-root pool/out \
     --dig-node-budget 100000

# Then, once every arm is built, the manifest — ONCE, at pool level.
bash pool/run_pool.sh --arm 9x9-mh --shard-size 5000 --concurrency 8 \
     --out-root pool/out --max-waves 0 --finalize
```

**Resume is just re-running the same command.** Completed shards are skipped, orphans
are swept, and `k` continues from the directories.

⚠️ **Phase E decides the WHOLE pool and aborts while any in-scope bucket is short —
including buckets belonging to arms not built yet.** Run every arm before
`--finalize`.

⛔ **There is no escape flag for phase E's short-bucket abort, and none is ever
passed.** A manifest listing a three-quarters-full bucket ships, and every count it
prints agrees. If a bucket is short, the answer is more waves. Use
`pg3_manifest --tally` to look at a pool mid-build.

---

## Parameters

| parameter | notes |
|---|---|
| `--shard-size` | Bounded by phase B's **peak memory × concurrency**. `candidates_io.load_candidates` does `read_text` on the whole file, then builds a parsed `dict` for every row, before adjudicating any of it — the population is materialized twice over. It cannot stream: the trailer-is-last-line and count-matches-`candidatesWritten` checks structurally need the whole file first. |
| `--concurrency` | Bounded by **cores**. CP-SAT sets `num_workers = 1` (enumeration is single-threaded only), so this is the **only** parallelism available. |
| `--bucket-target` | Default 4,000. **Six buckets — `(gridSize, tier)` — never six tiers.** |
| `--seed-stride` | Default 10,000,000. The *value* is tunable; *whether seeds are strided* is not. |
| `--dig-node-budget` | **REQUIRED on `9x9-easy`, no default.** Stating it is what puts it in the run trailer, and that recorded value is the only thing that makes the headroom finding checkable. |
| `--max-waves` | 0 = unbounded; the other three stop conditions still apply. |
| `--emission-cap` | Phase D's per-tier net. Should never bind — that is the point. |

⚠️ **`--shard-size` and `--concurrency` are DIFFERENT parameters with DIFFERENT
bounds.** Conflating them is how a run that sizes fine on paper thrashes.

### Tuned `--concurrency`

> ⭐ **TUNED VALUE: `--concurrency 8`** — measured **2026-07-30** by the
> shard-count run (`pool/tune_shards.sh`) on the **`9x9-mh`** arm, at fixed total
> work per level.
>
> | concurrency | total wall | speedup vs c=2 | per-shard wall |
> |---|---|---|---|
> | 2 | **127 s** | 1.00 (baseline) | ~31 s |
> | 4 | **72 s** | **1.76×** | ~35 s |
> | 8 | **52 s** | **2.44×** | ~51 s |
>
> ⭐ **Per-shard wall ROSE as concurrency climbed — 31 → 35 → 51 s — and total
> throughput rose anyway.** Shards landing on efficiency cores are individually
> slower but add net throughput, so **the curve did NOT plateau at the 4
> performance cores.** That was the open question this run existed to answer,
> and the answer was not the obvious one.
>
> ⚠️ **Sub-linear speedup is the expected shape, not a defect:** 4× the
> concurrency buys 2.44× the throughput *because* per-shard wall rises. Wall
> clock is `max(shard)`, never `total / N`.
>
> **The three rows are internally consistent with batching** — worth one line as
> a check on the measurement rather than a restatement of it. At c=2 the 8
> shards run as 4 batches (4 × 31 = 124 s against 127 measured), at c=4 as 2
> batches (2 × 35 = 70 against 72), at c=8 as a single batch (51 against 52).
> All three agree within ~3 s of orchestration overhead.
>
> **Why 8 and not higher:** it leaves 2 of the 10 cores for the OS on an active
> machine. ⚠️ **The knee above 8 was NOT measured** — c=10 might be marginally
> faster, and this record does not claim otherwise.
>
> ⛔ **`--concurrency` stays a `run_pool.sh` PARAMETER. Recorded here, never
> baked into a script** — a tuned constant in `lib.sh` would silently follow this
> repo onto a machine with a different core layout.

---

## The wave loop's four stop conditions

Each is reported **by name**, so an unattended run's tail says why it ended.

1. **Every wanted bucket has reached target.**
2. **`--max-waves` reached**, with the outstanding shortfall printed.
3. **A wave added nothing to a still-short bucket.** It will keep adding nothing, and
   an unattended loop would burn a night proving it.
4. **Every shard in a wave aborted** — something is wrong beyond one bad seed.

⛔ **The tally runs ONLY between waves, after `wait` has reaped every shard, and that
is a correctness requirement rather than scheduling taste.** `pg3_manifest`'s
`loadPacks` parses every file in `packs/`, and phase D writes a pack with a single
`writeAsStringSync` — so a tally overlapping a running shard can read a half-written
pack and exit 1 in the middle of an otherwise healthy multi-hour run.

⛔ **And it asserts the filtered line count before any shortfall is trusted.**
`pg3_tally_shortfall` reads empty input as *"nothing is short"*, so a filter that
silently matched nothing would stop the loop with a bucket at zero.

---

## Reviewing it

```bash
shellcheck -x pool/*.sh     # the analyzer-equivalent gate; must be 0
bash -n pool/<file>.sh      # syntax
bash pool/lib_test.sh       # 74 assertions over the pure layer
bash pool/run_shard.sh ... --dry-run [--simulate-fail A|B|C|D]
```

`--simulate-fail` forces the invariant-A abort path, which has **never executed in
production** — cap hits stand at 0 across 12,500+ adjudications — and would otherwise
ship entirely unexercised. It is dry-run-gated; it is a review aid, not a kill switch.

**What none of this covers, stated rather than papered over:** `run_pool.sh`'s wave
loop — the waves, the between-wave tally, the four stop conditions — which has still
never run; phase B's real memory ceiling; and how the tools behave under sustained
load. Those are the dry-run-then-one-real-shard path, not a test.

⭐ **Concurrency itself has come OFF that list.** The shard-count run drove 8
concurrent shards live (see the tuned value above), and that is the same
launch-and-`wait` shape `run_pool.sh` uses — **but `run_pool.sh`'s own loop around
it remains unexercised**, which is why the wave loop stays listed and concurrency
no longer is.

⚠️ **These scripts target bash 3.2** (the macOS system bash — no associative arrays,
no `mapfile`, no `EPOCHREALTIME`), and regexes are built into variables because 3.2
treats a quoted fragment inside `=~` as a literal.

---

## What this harness does NOT do

- **Seen-state, `lastServedAt`, LRS, serve order** — step 8, app layer, per player.
  ⛔ **Pack order and `index` order are not serve order.**
- **The step-8 pool loader** — lazy-versus-eager loading, top-up download.
- **Promotion into `app/assets/`** — a ship step, its own reviewed act, and one that
  trips CLAUDE.md's iOS-build / `Podfile.lock` rule. **Nothing here writes into
  `app/`.**
- **PG4 validation** — including the `tool/pack_dump.dart` seam PG4 inherits.
- **T (tier calibration).** ⛔ Tier is baked into the id, so a post-ship
  `TierTable._byRung` recalibration is an **id-changing event**. T must be settled
  before the pool ships, or the one-time re-serve accepted as a known cost. **This
  harness does not settle it and must not be read as doing so.**
