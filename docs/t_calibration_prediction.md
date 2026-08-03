# t_calibration_prediction.md — the tier calibration, predicted then scored

**T is the promotion gate between a built pool and a promoted one.** It is the last of the
step-7-adjacent gates: `generate [done] → validate/PG4 [done] → calibrate T → promote to app/ →
ship`. Tier is baked into the coordinate id `(gridSize, tier, genSeed, index)`, so a
`TierTable._byRung` recalibration renumbers puzzles across tiers and is an id-changing event —
which is why T must settle **before** anything is promoted, and why it is written under the
house `predict → measure → score` discipline rather than done by eye.

Read alongside `CLAUDE.md` (the invariants, the pre-generation decision — **it wins on any
conflict**), `docs/SOLVER_DESIGN.md` §2/§5 (the rung ladder and the tier table this gate
calibrates), and `docs/PG1_PACK_FORMAT.md` (why tier-in-the-id makes a recalibration expensive).

⚠️ **THIS DOCUMENT IS UNUSUAL AMONG THE PROJECT'S PREDICTIONS: THE MEASUREMENT IT SCORES
AGAINST ALREADY EXISTS.** PG1, HY, the sweep, and PG4 all committed a prediction *blind* — before
the number existed — because their outcomes were genuinely uncertain. T is different in kind: the
pool is already built, every record already carries a stored `r`, and a read-only histogram of
that `r` per bucket has already been taken. This document therefore does **not** predict an unknown
distribution. It fixes the bars a scored run must clear, states plainly what the histogram read
already showed, and — if the scored run confirms it — **locks the current table as the shipping
calibration.** The honesty this buys: the bars below are still falsifiable by a full scored run
that touches the whole listed pool, but there is no pretence of suspense the data does not support.
Where a bar is near-trivially green because of what the pool contains, it says so, exactly as PG4
labelled its five structural checks weak evidence in advance.

---

## What T calibrates, and the one thing it can change

**The tunable is `TierTable._byRung` + `_capFor` (the 6×6 clamp) + the fallback, in
`engine/lib/src/tier_table.dart`, and nothing else.** Tier is purely a function of
hardest-rung-required — `Grader.grade → r → tierFor(r) → tier` (invariant #3) — so the only
degree of freedom T has is *where the rung→tier cut points sit*. There is no player-feel knob and
no Splendid-parity knob in the engine; any argument about feel can only act by moving a cut point.

**Moving a cut point is a pure relabel, and it is id-changing.** A recalibration re-derives every
record's tier from its already-stored `r` with **zero regeneration** — nothing is re-solved and no
puzzle bytes change (the hash implications are spelled out in the cost section below). But the tier
segment is part of the coordinate id via `formatPackId`/`formatPuzzleId`, so a boundary move
rewrites ids — and ⚠️ **the churn is nearly total and wider than just the crossers.** `index` is
the position within a tier's accumulator at write time (`pg3_pack.dart`: `formatPuzzleId(packId,
i)` over a per-tier keeper list), so when the rung-4 mass leaves the medium accumulator the list
closes ranks and only survivors *before the first crosser in row order* keep their index. Measured
against the real listed pool for a hypothetical rung-4 medium→hard move: **19 of 3,418 listed
medium survivors keep their ids — ~99.4% renumber, not 100%.**

⚠️ **THAT FIGURE IS THE MEDIUM SIDE ONLY, AND THE HARD SIDE IS NOT COMPUTABLE FROM SHIPPED
BYTES.** The Hard accumulator also renumbers — the arriving rung-4 records interleave among the
rung-5 keepers in the shard's original grades row order, and every rung-5 record at or after the
first arrival shifts. **That interleave position is unrecoverable:** KPZ1 stores canonical order
only, so the row order the accumulator was built in is not in the artifact. This is the same
limit `pg4_check8` names for order-differing coverage, hit from the other direction. **A future
session will try to reproduce the hard-side number and cannot** — it needs the original grades
files, not the packs. Stated so the attempt is not made twice.

Three further elements widen the blast radius rather than narrow it:

- **A pack can vanish entirely.** One listed 9×9-medium pack is 100% rung-4; with its rung-4
  records reassigned to Hard its medium accumulator is empty, and an empty accumulator writes no
  pack — that `packId` leaves the manifest altogether.
- **The emission cap can re-bite.** The per-accumulator cap means folding rung-4 mass into the Hard
  accumulator can push records past the cap into surplus that were previously written — a *drop*,
  not a renumber.
- **It is not one shard.** The churn hits every shard that emitted a medium or hard pack — 68
  listed 9×9 + 89 listed 6×6 med/hard packs, plus reserve.

⚠️ Worth naming that `i == array position` is a **write-time coincidence, not a format guarantee** —
`i` is an identifier and gaps are legal (PG1); it merely happens to equal array position in a
freshly written pack, which is exactly what would make removing it *look* like a clean
optimisation. A stale `{puzzleId → lastServedAt}` entry under an old id is the LRS-corruption path,
and this whole radius is why T is a gate.

**What T is NOT allowed to touch: the ladder.** `Grader.defaultLadder` — the rung definitions
themselves — is a separate, far more expensive lever that changes `r` itself and would invalidate
every stored rung in the pool. T calibrates the *mapping from `r` to tier*, never `r`. A future
session tempted to "fix difficulty" by editing the ladder is out of T's scope and back in
re-derivation territory.

**Nothing is currently frozen.** There is no freeze marker on `tier_table.dart` (the freeze rule
names only `cage_partitioner.dart` and `cage_size_profile.dart`). Every doc reference anticipates
movement — SOLVER_DESIGN §5 calls the boundaries "a first cut that will be recalibrated against
real generated puzzles," and names **rung 4 (Medium vs Hard) as the fuzziest cut.** So the
calibration is genuinely open going in; T is not rubber-stamping a lock that already exists, it is
deciding whether one should.

---

## The current table, as read from source (the thing under test)

The mapping being scored, transcribed from `tier_table.dart`:

- rung 0–1 → Beginner
- rung 2 → Easy
- rung 3 → Medium
- rung 4 → Medium
- rung 5 → Hard
- rung 6 → Expert
- 6×6 clamp (`_capFor`): rungs 5–6 → Hard (no Expert at 6×6)
- fallback: `tierFor` is **total** — `_byRung[hardestRung] ?? Difficulty.hard`, so any rung not
  in the table (e.g. a future rung 7) resolves to Hard rather than throwing. `rungsFor` enumerates
  the table's keys only and therefore does **not** invert this total function; the two are not
  mutual inverses, and a recalibration touches `_byRung` while `rungsFor`'s enumeration follows.

Beginner and Expert are **out of the shipping pool by construction** — Beginner is unreachable
givens-free / givens-don't-reach-it (a settled finding), and Expert requires rung 6, which the
ladder does not yet produce. Neither is a T concern for v1; they are named here only so the table's
full shape is on the record.

---

## The three bars

Following the PG4 pattern, the bars are split by kind so a clean sweep does not flatter itself:
one **tripwire**, one **weak/structural** floor, one **load-bearing**. Each is scored against the
full listed pool in the scored run (25,940 records across the six shipping buckets).

### Bar D — DRIFT (the tripwire). Bar: ZERO disagreements, exactly 0.

For every listed record, the tier the pool already baked in must equal `tierFor(record.r)` under
the current table, three independent ways: (1) each pack's declared tier vs `tierFor(r)` computed
from every record's stored `r`; (2) each record id's tier segment vs its pack's tier; (3) each
pack's header (`packId`/`tier`/`boxRows`/`boxCols`/`count`) vs its manifest entry.

⚠️ **The second sub-check parses the id's tier segment, and that parse is MEASUREMENT-ONLY.**
`pack_format.dart` is explicit that the id has no parser by design and must never be decomposed in
production (a decomposer is a second definition that drifts). Scoring D may read the tier segment
out of the id as a one-off cross-check, but this must **never** harden into a shipped parser — the
loader keys seen-state on the id as an opaque string, and that stays true.

**What a green means:** the pool's baked labels already agree with the current table — nothing has
drifted between build time and now, and the current table *is* the one the pool was built under. A
green here is the signal that T is confirm-in-place. **What a red means:** the build-time table and
the current table disagree — a stop-and-investigate, **not** a T score. A nonzero drift is not
"the calibration needs tuning"; it is "something edited the table under a built pool," and it halts
T until the cause is found. ⚠️ **This bar is scored on the whole listed pool, not a sample** — drift
is cheap to check exhaustively and a sampled drift check could miss a single corrupted pack.

### Bar A — DISTRIBUTION HEALTH (the weak/structural floor). Bar: all six listed buckets non-empty and none degenerate.

Each of the six shipping buckets `(gridSize × {easy, medium, hard})` is present in the manifest
and populated at its target order (~4,000+ listed records), with no tier collapsed to near-zero.

⚠️ **THIS IS A WEAK BAR, AND IS LABELLED SO IN ADVANCE — exactly as PG4's five structural checks
were.** PG3 already finalized all six buckets at their targets; a green here largely re-asserts a
property the build already established. It cannot fail without something having gone wrong upstream
of T, and it says nothing about whether any boundary is in the *right* place — **only that each
shipping bucket has records in it.** A's floor is bucket non-emptiness and nothing more; every
claim about whether a *cut* separates anything belongs to Bar B and is made only there. It earns
its place as a floor, not as evidence the calibration is good.

### Bar B — CUT-POINT SEPARATION (the load-bearing bar). Bar: for every cut point in the shipping table, the rung immediately BELOW it and the rung immediately ABOVE it are BOTH populated in the pool.

⛔ **WHY THIS IS *NOT* "RUNG SEPARATION".** An earlier draft of this bar asked whether any rung
"straddles a tier boundary." That bar is a **tautology and cannot fail** — `TierTable.tierFor`
maps one rung to exactly one tier, so no rung can straddle a boundary under *any* pool, any
geometry, any top-up. A bar that no scored run could falsify is a lock dressed as a gate, and it is
not what T needs. It has been replaced with the bar above, which the pool genuinely could
contradict.

⛔ **AND WHY IT IS SCORED AT ADJACENT-RUNG GRANULARITY RATHER THAN BAND GRANULARITY.** The weaker,
band-level reading — *"each tier's band contains at least one populated rung"* — is **entailed by
Bar A**: if all six shipping buckets are non-empty, then every shipping tier's band holds a
populated rung by definition, so both sides of every cut are populated automatically and B could
only go red in a run where A had already gone red. **A bar that fires only when another bar fires
carries no independent load**, which is the same defect as the tautology in a milder form. B is
therefore scored on the **specific rungs adjacent to each cut** — a property Bar A structurally
cannot see.

**The real, falsifiable question:** a cut point earns its place only if the pool puts mass
immediately on *both* sides of it. A boundary with an empty rung against it is doing no work — the
tier label there is carried by a distinction the pool never actually exercises. That is a property
of the data, not of the mapping, and a different pool would fail it.

Scored across the six buckets, on the listed pool:

| cut point | rung immediately below | rung immediately above | both populated? |
|---|---|---|---|
| **2/3** — Easy \| Medium | r2 — 9,601 records | r3 — 3,418 records | ✅ |
| **4/5** — Medium \| Hard | r4 — 4,872 records | r5 — 8,049 records | ✅ |

⭐ **THE FALSIFICATION IS CONCRETE, NOT FALSIFIABLE-IN-PRINCIPLE.** 9×9-Medium is 12.3% rung 3. Had
it been **0%** — an entirely plausible pool, since the rung-3/rung-4 split inverts by geometry and
6×6-Medium runs the other way at 70.1% rung 3 — then the Medium-adjacent side of the 2/3 cut would
be **empty**, while the Medium bucket stayed full at 4,140 records and **Bar A stayed green**. That
is precisely the contingent failure B can see and A cannot, and it is why B carries T's load.

**What a green means:** every cut point in the shipping table separates populated rungs, so every
boundary the pool ships is earned by the data rather than merely declared by the table. **What a
red means:** some cut has an empty rung against it — the boundary is vacuous for this pool — which
sends T to reconsider whether that boundary should exist at all for v1. ⚠️ **This is the bar that
carries T's load, precisely because it can fail** — the drift tripwire (D) only checks the pool
agrees with itself, and the health floor (A) only checks the buckets have records in them; B is the
only one of the three that asks whether the *boundaries* are earned.

#### 🔍 DIAGNOSTIC (⚠️ NOT A BAR) — band occupancy

⚠️ **THIS IS REPORTED BECAUSE IT WAS MEASURED, AND FOR NO OTHER REASON.** An earlier draft carried
band occupancy — *"every rung a tier's band claims is populated"* — as a clause of Bar B, with a
written-in exemption for the one case that fails it. **That is the tuned-to-pass pattern**: a bar
shaped around its own known counterexample, in a document whose measurement already exists. PG4's
rule is that a bar cannot be moved *or added* after the numbers are seen, and the honest way to
honour it is to carry this as a diagnostic with no bar to bend.

- **6×6-Hard's band is {5,6}; only rung 5 is populated.** The `_capFor` clamp folds rung 6 into
  Hard at 6×6 (`rungsFor(hard, six) == {5,6}`), so the band nominally spans two rungs — but rung 6
  is empty pool-wide, because the ladder tops out at 5. Half of 6×6-Hard's declared band is
  therefore unfilled.
- **9×9-Medium's {3,4} band is populated on both rungs, lopsided at 12.3% / 87.7%.** Recorded
  because the lopsidedness is the mechanism behind the cross-geometry finding below.

⛔ **NEITHER OBSERVATION SCORES ANYTHING, AND NEITHER BLOCKS THE LOCK.** The 6×6-Hard gap is a
consequence of two settled facts — Expert unreachable, rung 6 unbuilt — and, as the cost section
records, **closing it is not an available edit anyway.**

⭐ **THE GENUINELY LOAD-BEARING OBSERVATION IS THE CROSS-GEOMETRY ONE (see the named finding
below), not this diagnostic.** The single most substantive thing the histogram surfaced is that a
9×9 Medium and a 6×6 Medium carry the same label at different internal difficulty. That is a real,
falsifiable property of the pool, and shipping as-is is a **choice made against it**, recorded as
such rather than buried.

---

## What the histogram already showed (stated plainly, since it exists)

The read that motivates locking rather than tuning. Read-only over `pool/out`, stored `r` via the
`PackRecord.toJson` `r` field, **no regrade** — the grader was never invoked; `tierFor` was
transcribed and evaluated in the reader, no Dart executed.

| bucket | listed records | rung histogram (listed) | modal rung | drift |
|---|---|---|---|---|
| 9×9-easy | 5,450 | r2: 100.0% | 2 | 0 |
| 9×9-medium | 4,140 | r3: 12.3% · r4: 87.7% | 4 | 0 |
| 9×9-hard | 4,011 | r5: 100.0% | 5 | 0 |
| 6×6-easy | 4,151 | r2: 100.0% | 2 | 0 |
| 6×6-medium | 4,150 | r3: 70.1% · r4: 29.9% | 3 | 0 |
| 6×6-hard | 4,038 | r5: 100.0% | 5 | 0 |

**Only four rung values exist pool-wide: {2, 3, 4, 5}.** No r=6 (the ladder tops out at 5, as
expected — Expert is unreachable and correctly absent). No r=0 or r=1 (Beginner correctly absent).
**Four of the six buckets are single-rung.** Medium is the only bucket with internal rung
structure: easy=2, medium={3,4}, hard=5. (Note this is not evidence of anything — every rung maps
to exactly one tier *by definition*, whatever the pool contains; see Bar B on why "clean
separation" is a property of the mapping's type, not of the data. What the histogram *does* show is
occupancy: which rungs the pool fills, and how the Medium band splits.)

**Drift: zero across all 25,940 listed records, three independent ways.** The pool's baked labels
already agree with the current table exhaustively.

⚠️ **Listed ≠ built, and the reserve was scored out.** These figures cover the 187 *listed* packs —
what ships. The pool also holds 201 reserve packs / 58,641 records, excluded here because they do
not ship in the initial manifest. The reserve is not out of scope forever: it ships under the *same
table* on a top-up (Model Y append), so a locked table binds it too. Its rung mix differs slightly
from listed (e.g. 9×9-medium built is 12.7% / 87.3% vs listed 12.3% / 87.7%; 6×6-medium built is
68.3% / 31.7% vs listed 70.1% / 29.9%) — immaterial to any bar here, but stated so a future top-up
does not assume the listed histogram is the whole population.

---

## The one real finding — a named asymmetry, deliberately accepted

Not drift, not a bar failure, but the one substantive thing the histogram surfaced that the
calibration should have a recorded position on:

⚠️ **The rung-3/rung-4 split inverts between grid sizes.** 9×9-medium is 87.7% rung-4 — the harder
half of the Medium band; 6×6-medium is 70.1% rung-3 — the easier half. **Same "medium" label,
different internal difficulty by geometry:** by the rungs, a 9×9 Medium is meaningfully harder than
a 6×6 Medium. Both are correctly Medium under the table — this is not a mis-grade — but the label
does not mean the same thing across sizes.

✅ **DECISION: SHIP AS-IS, NO ACTION.** The tier label is per-`(gridSize, tier)`, and a player
selects a grid size *before* a difficulty, so cross-size difficulty parity was never something the
label promised — no player experiences a 9×9 Medium and a 6×6 Medium side by side as "the same."
This document records the asymmetry as an **observed, deliberately accepted property of the pool**,
so that a future session sees it was noticed and decided rather than missed. It is a named finding,
not a bar, and it triggers no recalibration.

---

## What each scored-run outcome binds (stated before the run, so the fork is not chosen post hoc)

| result | binds |
|---|---|
| **D green, A green, B green** (the expected outcome, given the histogram) | **The current `_byRung` table IS the shipping calibration. T LOCKS it. No boundary moves, no id churn, no re-derivation. T closes; the pool is cleared to promote to `app/`.** The band-occupancy **diagnostic** (6×6-Hard {5,6}→{5}, rung 6 unbuilt) is reported alongside and does not enter the score — it is not a bar, and closing that gap is not an available edit. |
| **D red** (any drift) | **STOP — not a T score.** Build-time table ≠ current table; something edited the calibration under a built pool. Find the cause before any binding. T does not proceed. |
| **A red** (a bucket empty/degenerate) | Upstream build problem, not a calibration problem — the pool is not what PG3 finalized. Investigate the pool, not the table. |
| **B red** (a cut point with an empty rung against it — a boundary the pool never exercises) | The genuine recalibration case: a boundary is doing no work for the shipped pool and should be reconsidered for v1. If a cut moves it is an id-changing event, forcing the value-pinning test edits below and a re-derivation of affected ids **before** promote. This is the long path; the histogram says both shipping cuts have populated rungs on either side, so B is not expected to force a move — but unlike the tautology it replaced, and unlike the band-level reading Bar A already entails, it *could*, which is why it carries the load. |

---

## What a recalibration would cost, if B ever fired (recorded so it is not re-derived)

Named here so a future session that does hit a boundary move recognises the full blast radius
rather than discovering it mid-edit:

- **Code edit + TEST edit, together.** `tier_table_test.dart`'s header claims it pins only
  structure (monotonicity, the 6×6 cap, the round-trip inverse), but several tests pin specific
  boundaries — rung 3 → medium, rung 5 → hard, and the `rungsFor` worked cases. A boundary move
  edits those. Separately, `pg3_pack_test.dart` pins `tierFor(3/4/5, nine)` inside a fixture whose
  whole point is that both rungs land in one pack — a rung-4 move changes what that fixture tests,
  not just its expected value. And a **third, subtler site**: `pg3_pack_test.dart`'s W3-negative
  test is built on rung 5 re-deriving to Hard and *not* Medium — its own comment says the fixture
  "genuinely diverges, so this bites rather than asserting a tautology." A 4/5 boundary move could
  turn that deliberately-divergent fixture into the tautology it was written to avoid, silently
  gutting the test. All three edits land together with the code change.
- **Id re-derivation across every affected shard**, not just the crossing puzzles (the `index`
  churn above). This is the LRS-corruption surface and the reason the whole gate exists.
- ⛔ **AND ONE EDIT THAT IS NOT AVAILABLE AT ALL: narrowing 6×6-Hard's {5,6} band to {5}.** The
  band-occupancy diagnostic above records that rung 6 sits in 6×6-Hard's band unpopulated, and the
  obvious response — tighten the band — **is not expressible.** `_capFor` sets a cap *tier*, not a
  band, so no edit to it produces `rungsFor(hard, six) == {5}`. The only way to get rung 6 out of
  that band is dropping key 6 from `_byRung` entirely — which makes `tierFor(6, ·)` fall through to
  `?? Difficulty.hard`, so **a future 9×9 rung-6 puzzle would silently grade Hard instead of
  Expert**, collapsing the deferred-Expert slot `SOLVER_DESIGN.md` §2 reserves and dismantling the
  generator's fail-fast mechanism (`rungsFor(expert, nine)` ∩ `implementedRungs` = ∅ is what raises
  `UnsatisfiableDifficulty` today). Meanwhile the clamp as it stands is **forward-correct**: it
  already routes a future 6×6 rung-6 puzzle to Hard with no edit. **So the gap costs nothing — rung
  6 is unreachable, no puzzle is mis-routed — and closing it costs the Expert slot. Leaving it is
  the only expressible choice, not merely the preferred one.**
- **The record content hash `h` stays valid throughout** — PG1's tier exclusion holds, so a
  recalibration does not invalidate stored record hashes. ⚠️ **But the manifest's per-pack
  `fileHash` is a different hash doing a different job and DOES change:** it is taken over the pack
  file's bytes (`pg3_manifest.dart`), and those bytes contain the ids, which a recalibration
  rewrites. The source itself flags these as a confusable pair (record `h` = generator-drift
  tripwire; manifest `fileHash` = arrival integrity); the cost line must not conflate them. So the
  cost is in the ids, the manifest fileHashes, and the tests — not the record hashes.

---

## What this binds

**If the scored run returns D green / A green / B green — the expected outcome — the current
`TierTable._byRung` is confirmed as the shipping calibration and LOCKED. T closes. The pool is
cleared for promotion.**

The fixed order from here: `generate [done] → validate/PG4 [done] → calibrate T [this gate] →
promote to app/ → ship`. A green T is confirmation, not discovery — the discovery already happened
in PG0, HY, the sweep, and PG3; T's job is to prove the tier labels the pool ships with are the
ones the current table assigns, and to lock that table so the ids the client will key seen-state on
cannot move underneath a promoted pool.
