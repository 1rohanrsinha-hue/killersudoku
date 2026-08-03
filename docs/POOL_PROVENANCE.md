# POOL_PROVENANCE.md — the parameters that produced the shipped pool

**The regeneration key for the pool promoted into `app/assets/pool/`.** Phase 3 Decision 2
(`docs/phase3_promote.md`): the packs and the shard envelopes under `pool/out/` are **both
gitignored**, so before promotion neither the pool nor the means to reproduce it existed in git.
Promotion commits the artifact; this file commits the parameters.

Read alongside `CLAUDE.md` (state and invariants — **it wins on any conflict**),
`docs/PG3_HARNESS.md` (the harness that ran), `docs/PG1_PACK_FORMAT.md` (the pack and manifest
format), and `docs/phase3_promote.md` (the promotion design this file discharges).

⚠️ **EVERY VALUE HERE WAS READ FROM THE RUN, NOT RECONSTRUCTED FROM MEMORY.** The sources, so a
future reader can re-derive any line rather than trusting it:

- **`pool/out/runs/<runLabel>-s<genSeed>/SHARD`** — the per-shard envelope: `arm`, `runLabel`,
  `genSeed`, `shardSize`, `gridSize`, `dig`, `digNodeBudget`, `cpsatTimeLimit`, `startedAt`.
  149 envelopes, one per shard.
- **`pool/out/logs/wave*.log`** — the verbatim phase A–D command lines, one log per shard.
- **The pack headers themselves** — `givens`, `drawProfile`, `generatorVersion`, `formatVersion`,
  `canonicalLayoutVersion`, `hashAlgorithm`. Read across all 388 packs, not sampled.
- **`pool/lib.sh` (TRACKED IN GIT)** — the arm bases and the seed stride. ⛔ **CITED, NOT COPIED.**
  A second copy of a constant is free to drift from the one the harness actually reads, which is the
  defect class this project watches for. If you need the numbers, read them there.

---

## The four arms, as executed

`genSeed(k) = armBase + k * STRIDE`, computed in `pool/run_pool.sh` (its invariant S). `STRIDE` is
`PG3_STRIDE_DEFAULT` and the four bases are `PG3_ARM_BASE_9X9_MH`, `PG3_ARM_BASE_9X9_EASY`,
`PG3_ARM_BASE_6X6_ALL` and `PG3_ARM_BASE_TUNING` — **all five in `pool/lib.sh`.** Every k-range
below is **contiguous from 0**, verified against the envelopes.

| runLabel | arm | k-range | shards | shardSize(s) | dig | digNodeBudget |
|---|---|---|---|---|---|---|
| `6x6-all` | `6x6-all` | 0..80 | 81 | 5000 (×80), 3000 (×1) | no | n/a |
| `9x9-mh` | `9x9-mh` | 0..33 | 34 | 5000 (×32), 600 (×1), 50 (×1) | no | n/a |
| `9x9-mh-tune` | `9x9-mh` | 0..31 | 32 | 1000 (×32) | no | n/a |
| `9x9-easy` | `9x9-easy` | 0..1 | 2 | 5000 (×1), 500 (×1) | **YES** | **100000** |

⚠️ **`arm` AND `runLabel` DIFFER FOR THE TUNING RUN, AND THE DISTINCTION IS LOAD-BEARING.** Its
`arm` is `9x9-mh`; its `runLabel` is `9x9-mh-tune`; its base is `PG3_ARM_BASE_TUNING`. Its keepers
were correctly kept as inventory — **14 listed `9x9-hard` packs came from it** (CLAUDE.md's PG4
finding 3). A reader grouping by `arm` alone will merge two seed families that were deliberately
kept disjoint.

⛔ **AND THE PRODUCING ARM IS NOT RECOVERABLE FROM A PACK.** PG1 finding F4: one shard writes up to
three packs, one per tier byproduct, all sharing that shard's `genSeed` — so a `packId` carries the
**tier** but not the **arm**. The arm is recoverable only from the run-directory name
(`<runLabel>-s<genSeed>`) or the shard's own `SHARD` file, **both of which are gitignored.** That is
precisely why this table exists.

- **CP-SAT time limit: 60 s on every shard of every arm.** Zero cap hits across the whole build
  (PG4, `docs/pg4_result.md`).
- **Run window: 2026-07-30T16:25:27Z .. 2026-07-30T18:10:56Z**, from the envelopes' `startedAt`
  across all four arms.
- ⚠️ **Wall clock ~2 h at `--concurrency 8` is from CLAUDE.md, NOT from the envelopes.** The
  per-shard logs do not record concurrency; it is a run-level fact and is flagged as such rather
  than presented as read from disk.

---

## The commands, verbatim from the wave logs

Non-dig arms (`6x6-all`, `9x9-mh`, `9x9-mh-tune`) — **phase A**:

```
dart run --enable-asserts tool/hard_yield_draw.dart \
  --grid-size {6|9} --profile easy --seed <genSeed> \
  --target <shardSize> --warmup 0 --out-dir <runDir>
```

Dig arm (`9x9-easy`) — **phase A**, a different tool:

```
dart run --enable-asserts tool/givens_sweep_draw.dart \
  --givens 12 --profile easy --seed <genSeed> \
  --target <shardSize> --dig-node-budget 100000 --warmup 0 --out-dir <runDir>
```

Phases B–D, identical across every arm:

```
B:  spike/cpsat/run_hard_yield.py <candidates> --time-limit 60 --out <verdicts>
C:  dart run --enable-asserts tool/hard_yield_grade.dart <verdicts> <grades>
D:  dart run --enable-asserts tool/pg3_pack.dart --grades <grades> --out-dir pool/out/packs
```

⛔ **`--dig-node-budget 100000` IS PASSED EXPLICITLY AND IS NOT A DEFAULT.** `docs/PG2_SOLVER_BUDGET.md`
turns on exactly this: the dig's uniqueness gate reads a **stated CLI value**, not
`SolverBudget.standard`. Wiring `GivensDigger` into `KillerGenerator.generate` would make the gate
start reading the constant instead, and PG2's recoverability argument is lost with it — that is
PG2's trigger 3. **Read it before wiring.**

⚠️ **`--profile easy` ON EVERY ARM, INCLUDING THE ONES THAT PRODUCE HARD, IS CORRECT.** The profile
inversion is a standing production instruction: to produce Hard 9×9, draw with the Easy profile.
Profile names describe the **bias applied**, not the **tier produced**, and at 9×9 they are
anti-correlated. Do not "fix" it.

---

## Pack header parameters

**Identical across all 388 packs**, read from every one rather than sampled: `formatVersion` **1**,
`canonicalLayoutVersion` **1**, `hashAlgorithm` **`sha256-128`**, `generatorVersion` **1**,
`drawProfile` **`easy`**.

### ⛔ `givens` IS A PROPERTY OF THE ARM, NOT THE BUCKET

**"Easy = 12, everything else 0" is FALSE for this pool**, and the exception is in a shipped bucket.
Two buckets carry both values, because a shard files its wrong-tier byproducts under their own tier
while keeping the arm's `givens` setting.

| bucket | givens | listed packs | listed records |
|---|---|---|---|
| `9x9-easy` | **12** | 2 | **5,440** |
| `9x9-easy` | **0** | 9 | **10** |
| `9x9-medium` | 0 | 20 | 4,140 |
| `9x9-hard` | 0 | 48 | 4,011 |
| `6x6-easy` | 0 | 19 | 4,151 |
| `6x6-medium` | 0 | 8 | 4,150 |
| `6x6-hard` | 0 | 81 | 4,038 |

**The listed 9×9-Easy bucket is 5,440 + 10 = 5,450**, which is exactly what the manifest reports for
that bucket. The ten givens-free records are the `9x9-mh` arm's Easy byproducts — the packs
CLAUDE.md's PG4 finding 3 identified when it recorded that 9 of the 11 listed `9x9-easy` packs came
from the `9x9-mh` arm.

⚠️ **THE CONSEQUENCE FOR THE APP: roughly 0.18% of 9×9 Easy serves are a GIVENS-FREE board.** They
grade **rung 2** — legitimately Easy by the technique ladder, so this is not a correctness problem
and nothing needs filtering. It is recorded because **no other document states it**, and a reader
who assumes "9×9 Easy always shows 12 givens" would treat a correct puzzle as a bug.

*(A further 2 unlisted `9x9-medium` packs carry `givens=12` — 57 records, the dig arm's Medium
byproducts. They are reserve and are not served today.)*

---

## The bundle carries 388 packs; the manifest lists 187

⛔ **THE MISMATCH IS DELIBERATE AND IS THE ON-DEVICE TOP-UP MECHANISM — DO NOT "FIX" IT BY TRIMMING
THE BUNDLE.**

**388 pack files ship (25,775,466 bytes). The manifest lists 187 of them (9,393,535 bytes); the
other 201 (16,381,931 bytes) are PG3 reserve and ride along dormant.** The loader serves only what
the manifest lists — *"the manifest is the pool"* (PG1) — so the reserve is inert until a future
manifest revision starts listing it.

That is what makes a top-up a **manifest revision** rather than an app release: under PG1's Model Y,
initial generation and server top-up are the same operation, and the packs are already on the
device. Trimming the bundle to 187 re-couples top-up to a store release and discards what the
appendable format was built for. The reserve is also the buffer against a tier draining faster than
the uniform 4,000-per-bucket v1 default predicts — and there is no play data yet, so that risk is
real.

Cost of carrying it: **~15.6 MB of dormant packs**, against a 24.62 MB promoted total. See
`docs/phase3_promote.md` Decision 1 for the full reasoning and the listed-only fallback.

---

## What was promoted, exactly

| source | destination | files | bytes |
|---|---|---|---|
| `pool/out/manifest.json` | `app/assets/pool/manifest.json` | 1 | 43,752 |
| `pool/out/packs/*.json` | `app/assets/pool/packs/*.json` | 388 | 25,775,466 |
| **total** | | **389** | **25,819,218 (24.62 MB)** |

- **The `packs/` subdirectory is PRESERVED, not flattened.** Manifest entries carry
  `"file": "packs/<packId>.json"`, so the real `PackSource` rebases with a literal
  `'assets/pool/' + file`. Flattening would force the source to parse and rewrite paths.
- **Verified at copy time:** all 388 files byte-identical to source (compared whole, not by size);
  all **187** manifest-listed files resolve under the destination layout; `app/assets/pool/`
  contains `manifest.json` and `packs/` and nothing else.
- **Both `assets:` entries are required** in `app/pubspec.yaml` — Flutter's directory-form entry is
  non-recursive, so `assets/pool/` alone ships the manifest and none of the packs. The comment at
  the declaration says so.

---

## What is NOT committed

`pool/out/runs/` (149 shard directories of `candidates_*.jsonl`, `verdicts_*.jsonl`,
`grades_*.jsonl`, `exhausted_*.jsonl`, `phase_d.log`, `SHARD`, `DONE`), `pool/out/logs/` and
`pool/out/tune/` — **~2.6 GB of disposable intermediates.** They stay gitignored.

**This file plus the tracked harness (`pool/lib.sh`, `run_pool.sh`, `run_shard.sh`,
`tune_shards.sh`, `README.md`) is the recoverability key.** The intermediates are reproducible from
the parameters above; the parameters were not reproducible from anything, which is why they are here.

---

## Regenerating or extending the pool

The reason to keep these parameters at all: a generator fix, a format bump, a tier recut, or a
top-up all need to reproduce or continue this draw.

- **To extend an arm**, continue its k sequence past the ranges in the table above — `run_pool.sh`
  derives the next index from the run directories, and the arm bases are disjoint at the stride by
  an asserted invariant (`pg3_assert_arms_disjoint`).
- **To reproduce a specific pack**, take its `packId`'s `genSeed`, find the arm in the table, and
  re-run that arm's phase-A command at that seed with that shardSize.
- ⛔ **A REGENERATION MUST NOT LIFT THE FREEZE ON `cage_partitioner.dart` / `cage_size_profile.dart`.**
  `regenerate(id)` runs `CagePartitioner` over a seeded stream, so lifting the freeze would stale
  **every content hash in the built pool** and fire the PG4 drift tripwire across all 84,581 records
  at once. That is the tripwire working correctly, and it is the second of the two enumerated
  reasons the freeze stands (CLAUDE.md's freeze block).
