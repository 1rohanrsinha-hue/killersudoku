# pg4_result.md — the scored run

**The companion to `docs/pg4_prediction.md` (locked blind at `f9a9c5f`).** That document fixed
eight bars before any number existed; this one scores against them.

⭐ **ALL EIGHT PASSED. NO BAR WAS MOVED, WIDENED, OR ADDED.** The prediction is the authority on
what each bar says; where this document restates one, the locked text wins.

Read alongside `CLAUDE.md` (the invariants and the pre-generation decision), `docs/
PG1_PACK_FORMAT.md` (the format under validation), and `docs/PG3_HARNESS.md` (the run that
built the pool).

---

## Scoreboard

| # | check | bar (`f9a9c5f`) | measured | |
|---|---|---|---|---|
| 1 | well-formed + round-trip | 0 failures of 84,581, band exactly 0 | **0 failures / 84,581** | ✅ PASS |
| 2 | solution consistency | 0 failures of 84,581, band exactly 0 | **0 failures / 84,581** | ✅ PASS |
| 3 | ⭐ uniqueness (CP-SAT) | 600/600 `UniqueSolution`, 0 abandoned, 600/600 cells match | **600/600 unique, 0 abandoned, 600/600 cells match** | ✅ PASS |
| 4 | ⚙️ drift tripwire | byte-identical packs, all three arms, 0 differing records | **0 differing records; 3 arms; 7 packs byte-identical** | ✅ PASS |
| 5 | checked redundancies | 0 failures of 84,581, band exactly 0 | **0 failures / 84,581** | ✅ PASS |
| 6 | global id uniqueness | 0 collisions, exactly 0 | **0 collisions across 84,581 ids, all 388 packs** | ✅ PASS |
| 7 | duplicate content | 0 pairs, tolerance 0–3 | **0 pairs** | ✅ PASS |
| 8 | ⭐ rung correctness | 0 disagreements of 600, band exactly 0 | **0 disagreements / 600** | ✅ PASS |
| — | `h` hash self-consistency | ⚠️ **not a bar** | 0 | 🔍 DIAGNOSTIC |

⚠️ **`h` IS NOT A NINTH CHECK.** It is a fourth `pg4_validate` output, labelled *"NOT check 4"*
in the tool itself. It is reported here because it ran, and for no other reason.

### What a green means, by kind — the prediction's own classification, kept

The prediction distinguished three kinds of bar precisely so a clean sweep would not flatter
itself, and that distinction survives the result:

- **FIVE STRUCTURAL RE-DERIVATIONS — checks 1, 2, 5, 6, 7.** Properties phase D or phase E
  already asserted at write time, so they can only fail if the *reader* disagrees with the
  *writer*. ⚠️ **A green structural check is weak evidence, and was labelled so before the
  numbers existed.**
- **TWO LOAD-BEARING — checks 3 and 8.** They push shipped bytes back through an external
  adjudicator and through our own rung ladder. **These are the run's real content.**
- **ONE WITH THE PIPELINE AS ITS SUBJECT — check 4.** Alone among the eight it asks whether the
  generator still produces the artifact, rather than asking anything about the artifact itself.

---

## Run mechanics

**STEP 0 — CP-SAT phase B confirmed runnable on demand, before anything was planned around it.**
`spike/.venv` (Python 3.13.5), OR-Tools **9.15.6755**, `model` / `candidates_io` / `corpus_io` /
`run_hard_yield` all importing, and a real adjudication executed end to end. **Verified, not
assumed** — the alternative was planning a whole tier around a tool that might not run.

**TIER 1 — read-only, whole pool.** `pg4_validate` over all 84,581 records: checks 1, 2, 5 plus
the `h` diagnostic.

**TIER 2 — SIX PARALLEL PER-BUCKET CHAINS, not one.** `pack_dump` writes **one JSONL per bucket**
(`dump_<bucket>.jsonl`), so the chain is `dump_b → verdicts_b → grades_b → check8_b`, six times.
⛔ **The six streams were NOT concatenated.** `pg4_check8` validates envelope-first / trailer-last,
and feeding it a concatenation would have meant defeating a tool's own validation in order to
feed it. Each bucket was scored on its own population with N stated, and summed: **zero is
additive — six buckets at 0 sum to 0, and any bucket nonzero would have failed the whole check.**

**Check 3 scored off phase B; check 8 off the phase C that consumed that same phase-B output.**
One dump, one adjudication, one grading. Check 8's population *is* check 3's pass set, so check
3's row was read before check 8's N was quoted — per bucket, not just in aggregate.

**CHECKS 6/7 — against a SCRATCH ROOT, never `pool/out`.** A 388-pack copy of `packs/` with **no
`manifest.json`** and **no `--force`**. `runPhaseE`'s existing-manifest guard sits above
`loadPacks`: without `--force` it aborts and the checks never run; with `--force` they run and it
then rewrites `manifest.json` — **mutating the artifact under validation.** An absent manifest in
scratch means the guard never fires, both checks run over all 388 packs, and the manifest written
lands in scratch with the shipped one untouched.

---

## ⛔ The one real finding: check 4's selection rule was wrong, and PG4 caught it

**`--plan` aborted on the `9x9-easy` arm** rather than replaying a shard its selection rule had
not chosen:

> *"shard directory `9x9-mh-s1000030000000` holds genSeed 1000030000000 but its arm prefix
> disagrees with the expected arm `9x9-easy`."*

**The abort was the guard working. The defect was upstream.** The rule resolved a shard by
BUCKET alone, assuming a pack in bucket `9x9-easy` was produced by the `9x9-easy` arm. **PG1
finding F4 says otherwise:** one PG3 shard writes up to three packs — one per tier byproduct —
all sharing that shard's `genSeed`. **A packId carries the TIER but NOT the ARM, so a bucket
spans arms.**

Measured against the real manifest: **9 of the 11 listed `9x9-easy` packs were produced by the
`9x9-mh` arm**, and `9x9-easy-s1000030000000` sorts first because `'1' < '2'`. A further **14
listed `9x9-hard` packs came from the `9x9-mh-tune` arm.**

**The fix (`14e2beb`, its own reviewed commit, tests S6–S11 written first):**
`selectArmMatchedPackId` filters bucket candidates to those whose **originating arm** matches —
resolved from the shard's own `SHARD` file, never inferred from the bucket — then takes the first
in `packId` order. `findShardDir` now compares arms by **exact equality**, closing a latent
collision where `'9x9-mh-tune'.startsWith('9x9-mh')` would have accepted a tuning shard as an
`9x9-mh` one. Both `runPlan` and `runCompare` select identically, since divergence there would
have made `--compare` read a different pack than `--plan` replayed — **a silent mis-comparison,
strictly worse than an abort.**

⭐ **The rule was corrected to its pre-committed intent — *"the shard behind that arm's first
bucket"* — not loosened until a shard worked.** The subsequent clean `9x9-easy` replay is what
retroactively confirms the fix: the arm that could not be resolved before now replays
byte-identical.

⚠️ **This is what PG4 is FOR.** A validation pass that finds nothing has told you less than one
that finds something and refuses to proceed.

---

## The two locked scoring rules — honored, not rediscovered

1. **The regenerated-vs-shipped manifest diff is a DIAGNOSTIC, never a ninth bar.** Checks 6/7
   write a manifest into scratch; it differs from the shipped one. That is an observation. **A
   bar cannot be added after the numbers are seen any more than it can be moved.**
2. **A reduced check-8 population is scored on what reached phase C, with N stated — never
   silently against 600.** ✅ **It did not arise: the full 600 graded.** The rule is recorded as
   honored rather than untested, because the tool enforces it in its own report and would have
   said so.

**Check 4's pre-committed non-failure also stands, unexercised:** a cap-hit-on-replay that
aborted a shard would have been *"check 4 did not run on this arm"*, **never "passed."** No arm
hit it.

---

## ⚠️ Honest scope — what a green PG4 does NOT say

- **Check 4 certifies SAMPLED SHARDS, not every pack.** One shard per arm, three arms, seven
  packs. It says the pipeline still reproduces *those* byte-for-byte; it does not re-derive the
  other 381.
- **Checks 3 and 8 are a 600-record sample**, 100 per bucket, drawn deterministically from the
  **187 listed** packs. Checks 1/2/5/6/7 cover the whole pool.
- **Five of the eight are structural re-derivations**, and were called weak evidence in advance.
- **Check 8 cannot measure order-differing coverage at all** — construction order is not
  recoverable from shipped bytes, since KPZ1 stores canonical order only. **The zero bar rests on
  the order probe's 188/188, not on this run**, and `pg4_order_probe.dart` measured an axis the
  standing check can never re-measure.

⭐ **A GREEN PG4 IS CONFIRMATION, NOT DISCOVERY — which is exactly what a format validation
should be.** The discovery already happened: PG0, the Hard-yield run, the givens sweep, the 6×6
confirm. PG4's job was to prove the artifact those produced is what it claims to be, on real
shipped data. It is.

---

## What this binds

**Per `f9a9c5f`, all eight green means the pack format is VALIDATED ON REAL SHIPPED DATA. PG4
CLOSES. Step 7 is complete.**

⛔ **THE NEXT GATE IS T (TIER CALIBRATION), AND IT IS A PROMOTION GATE.** Tier is baked into the
coordinate id `(gridSize, tier, genSeed, index)`, so a `TierTable._byRung` recalibration
**renumbers puzzles across tiers**: a puzzle moving Medium → Easy gets a new id, the client's
`{puzzleId → lastServedAt}` entry under the old id goes stale, and that is the LRS-corruption
path. **T must settle BEFORE the pool is promoted to `app/`.**

⚠️ **ID-CHANGING VIA THE COORDINATE, NOT VIA THE CONTENT HASH.** PG1 excludes tier from the hash
input on purpose, so a recalibration does not invalidate stored hashes. **Do not write "baked
into every id"** — that re-couples the tier/hash distinction PG1 deliberately decoupled.

**The fixed order is: generate [DONE] → validate [DONE, this document] → calibrate T → promote to
`app/` → ship.**
