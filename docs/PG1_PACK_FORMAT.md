# PG1_PACK_FORMAT.md — the pre-generated pool pack format

**The paper design for PG1, the pack format the offline pool ships in.** Written before any
format code, and what that code is grounded against. If the implementation diverges from this
doc, one of them is wrong — reconcile before committing.

Read alongside `CLAUDE.md` (the invariants, the pre-generation decision, the pool scope, the
freeze — and **it wins on any conflict**), `docs/SOLVER_DESIGN.md` (the rung ladder and tier
table the records carry), and `docs/TRANSFER_MANIFEST.md` (step 8, the pool loader that reads
these packs).

**PG1 is the one expensive-to-change decision of the four PG steps**, which is why it goes
first and takes the hardest review. Everything downstream — PG2's budget retune, PG3's sharded
run, PG4's validation, and step 8's loader — hangs off what is written here.

---

## Status — what is SETTLED and what is REVISABLE

The distinction governs how each part of this document may be changed later, and it is not
cosmetic: the settled half is **irreversible after ship**, the revisable half costs a format
revision and a regeneration run (~70 minutes, projected).

### ⛔ SETTLED — irreversible after ship, NOT re-litigated by this document

1. **PER-PUZZLE ID = GENERATION COORDINATES.** The id is the tuple
   `(gridSize, tier, genSeed, index)`, where `index` is the per-`(gridSize, tier, genSeed)`
   ordinal — **NOT a global position-in-pack.** Position-in-pack was **rejected**: insert,
   dedupe or resort on top-up shifts positions and corrupts the client's
   `{puzzleId → lastServedAt}` LRS record. Coordinates are stable across top-up by
   construction. Alongside each puzzle a **CONTENT HASH** is stored as a **BUILD-TIME DRIFT
   TRIPWIRE ONLY** — never what the client keys seen-state on, which is always the coordinate
   id.

2. **SHARDING/APPEND = "MODEL Y" — one `genSeed` PER SHARD.** Each PG3 process gets its own
   `genSeed` and writes its own pack. A tier's pool is therefore MANY packs, tied together by
   a MANIFEST. Per-pack id = `(gridSize, tier, genSeed)`. **Initial generation and server
   top-up are the SAME operation** — a top-up is just another shard with another seed,
   appended to the manifest. *(Model X — one seed per tier split by index range, single file,
   merge step — was rejected: it needs a determinism-preserving merge and generator sub-stream
   seeking that invariant #6 does not guarantee, and it splits initial-generation and top-up
   into two code paths.)*

3. **SOLUTION STORAGE — STORE IT, packed tight, and EXCLUDE it from the hash.** Solve-on-load
   would reintroduce exactly the on-device compute pre-generation exists to eliminate
   (Medium/Hard are givens-free — the 4–22 s `countSolutions` population — so it is a spinner,
   violating invariant #8), and check-my-grid plus completion-detection want the solution
   present anyway. It is a stored field and is **derivable**, so the canonical bytes exclude
   it.

### 🔄 REVISABLE — normal review; a mistake costs a format rev and a regeneration

The four schema pieces this document specifies: the canonical byte layout (a), the per-puzzle
record (b), the pack file (c), and the manifest (d). Designed and reviewed **whole**, not
piecemeal, because they only make sense against each other.

---

## 0. Four findings that shape the design

**F1 — `Cage` already canonicalizes its cells, and the layout now DEPENDS on it.** `Cage`'s
factory sorts cells row-major before storing, so cell order within a cage is deterministic
regardless of construction order. **KPZ1's byte stability rests on that sort.** It is today an
internal nicety; this format promotes it to load-bearing, because relaxing it would silently
change every stored hash. See the format-dependency note under "Obligations this format
creates".

**F2 — `engine/` has ZERO RUNTIME dependencies** (`dependencies:` empty; `dev_dependencies:` are
`lints`, `test` and `crypto`), and there is no hashing in `engine/lib`. A SHA-256 needs a package
— resolved by decision **D3**, which keeps `engine/lib` dependency-free and keeps the shipped
app's dependency footprint unchanged.

✅ **REALISED BY THE PHASE-D COMMIT, NOT CONTRADICTED.** `crypto` arrived as a **dev**
dependency, so **`dependencies:` is still empty** and the runtime claim above stands untouched —
only the DEV list grew. `app/` depends on this package by path and does not inherit dev-deps; the
digest is computed tool-side; and `engine/lib/src/kpz1.dart` carries no `package:` import at all,
which is the greppable form of **D3**'s promise. ⚠️ Hashing now exists in `engine/tool/`, which is
why the clause above is scoped to `engine/lib` rather than to the package.

**F3 — the content hash becomes a de-facto lock on the FROZEN files.** `regenerate(id)` runs
`CagePartitioner` over a seeded stream, so lifting the freeze on
`engine/lib/src/cage_partitioner.dart` or `cage_size_profile.dart` would stale every hash in
the pool and fire the PG4 tripwire across the board. That is the tripwire **working** — and it
gives the freeze **a new reason to hold** beyond the before/after-instrument argument already
recorded. ⚠️ **This format needs nothing FROM the frozen files** — it names a draw profile as a
string for provenance and never imports, reads or modifies either file. **The additional
freeze reason is recorded in CLAUDE.md's freeze block as its own separate `docs(claude):`
touch, deliberately NOT folded into this document's commit** — it is a claim about a different
file.

**F4 — ONE PG3 SHARD PRODUCES UP TO THREE PACKS, NOT ONE.** This falls out of Model Y plus
step 7's inherited deliberate-limitation note (*"offline a wrong-tier puzzle is INVENTORY, not
waste; PG3 must NOT simply loop `generate(difficulty)`"*). Because the pack id carries the
tier, a shard that keeps its Easy/Medium/Hard byproducts writes **one pack per tier, all
sharing that shard's `genSeed`, each with its own `index` sequence starting at 0.** The
manifest therefore gains up to three entries per shard. Non-obvious, and it is restated at the
pack-id definition where a reader will actually need it.

---

## (a) CANONICAL BYTE LAYOUT — `KPZ1`

The exact, fixed, versioned serialization the content hash is taken over. **This is the most
careful of the four pieces, because the hash's whole value is that these bytes never move.**

All integers **big-endian**, unsigned. Big-endian is chosen because a canonical wire layout must
fix byte order explicitly and network order is the conventional, host-independent choice. No
alignment padding anywhere except the one nibble case stated below.

```
offset   size          field
──────   ────────────  ──────────────────────────────────────────────────────
0        4             magic          'K','P','Z','1'   (0x4B 0x50 0x5A 0x31)
4        1             layoutVersion  = 1
5        1             boxRows
6        1             boxCols
7        2             cageCount      (big-endian)
9        ...           cages[]        in CANONICAL CAGE ORDER (defined below):
                         2  sum        (big-endian)
                         1  cellCount
                         n  cellIndex[]  each = row * size + col,
                                         STRICTLY ASCENDING
...      ceil(N/2)     givenGrid      one nibble per cell, row-major:
                                      cell i occupies nibble i, HIGH nibble
                                      of each byte FIRST.
                                      0x0        = not a given
                                      0x1..size  = the given digit
                                      If N is odd, the final LOW nibble is
                                      PADDING and MUST be 0x0.
```

`size = boxRows * boxCols` and `N = size * size` are **DERIVED, never stored** — CLAUDE.md
invariant #4 expressed in the layout itself, not merely respected by it.

- **9×9** (`boxRows=3, boxCols=3`): `N = 81`, `givenGrid` is **41 bytes** with exactly one
  padding nibble at the very end.
- **6×6** (`boxRows=2, boxCols=3`): `N = 36`, `givenGrid` is **18 bytes**, no padding.

### Canonical cage order

**Cages are sorted ascending by their minimum cell index** (`row * size + col`).

Cages in a complete partition are disjoint, so their minimum cells are distinct and the order
is **total with no tie-break required.** It derives from the partition alone.

⚠️ **`KillerPuzzle.cages` order is NOT canonical** — it is construction order, which the
partitioner's growth sequence decides. **The encoder must sort; it must never trust the
incoming list order.** A hash taken over construction order would be stable only by accident.

### The given-mask is DERIVED, not encoded — and that is the answer, not a dodge

The mask is exactly `givenGrid[i] != 0`. There is **no separate mask field.**

Encoding a mask *and* values lets the two disagree — and **a hash over an inconsistent pair is
still a perfectly stable hash, so the tripwire cannot detect the one bug the redundancy would
introduce.** One canonical source. A given with no value, or a value with no mask bit, is
**unrepresentable** rather than merely invalid.

Medium and Hard packs are an all-zero `givenGrid`. Easy 9×9 carries exactly **12** non-zero
nibbles (the sweep-measured N=12; see CLAUDE.md's givens decision).

*(Considered and rejected: a bitmap plus popcount-ordered values. ~24 bytes smaller on 9×9,
but it introduces a second odd-popcount padding rule — a second footgun in the one artifact
whose entire value is byte-stability.)*

### What is deliberately NOT in the hash input

**Solution, tier, id, `genSeed`, `index`, rung, timestamps, pack metadata.** The hash covers
the puzzle's **mathematical content only**: geometry, partition, sums, givens.

⚠️ **The tier exclusion is load-bearing.** If tier were hashed, a `TierTable._byRung`
recalibration would invalidate every hash in the pool **without a single puzzle having
changed.** The tripwire still catches a genuine recalibration, because tier is an *input* to
`regenerate(id)`: regenerating at a changed tier produces a different puzzle at index *k*, and
the hashes diverge. Correct behaviour, with no false positives.

### The content hash — exact specification

**`sha256-128`: the LEADING 16 bytes (bytes 0..15) of the 32-byte SHA-256 digest of the KPZ1
byte string, base64url-encoded WITHOUT padding — 22 characters.**

⚠️ **"Truncated" without naming which end is itself a stability footgun**, which is why the
leading-16-bytes clause is stated as part of the algorithm name and not as prose around it.

**128 bits is deliberate and sufficient: this is a DRIFT TRIPWIRE, not a security control.**
There is no adversary; the question is only whether a deterministic pipeline still produces the
byte-identical puzzle it produced before. Across a pool of ~24,000 records the accidental
collision probability at 128 bits is negligible, and the shorter digest saves roughly a
megabyte across the shipped pool against hex-encoded SHA-256.

**The assertion it powers** (run at PG4 and at every top-up):

```
hash(canonicalBytes(regenerate(id))) == storedHash
    pass → determinism intact
    FAIL → the pipeline drifted: HALT LOUD, DO NOT SHIP
```

---

## (b) PER-PUZZLE RECORD

⭐ **The canonical bytes ARE the storage, not merely the hash input.** One definition, one
parser — and verification cannot drift from storage because there is nothing else to verify
against.

```jsonc
{
  "id": "9x9-hard-s20260729-000042",
  "i":  42,
  "p":  "<base64 canonical KPZ1 bytes>",
  "s":  "<base64 packed solution>",
  "h":  "<base64url sha256-128, 22 chars>",
  "r":  5
}
```

| field | what it is |
|---|---|
| `id` | The **LRS key** — what the client's `{puzzleId → lastServedAt}` record is keyed on. Stored in full so a record pasted into a bug report is self-identifying. |
| `i` | The **coordinate** index. **Stored explicitly. See the ⛔ below.** |
| `p` | Geometry + cages + sums + givens, as one inseparable KPZ1 blob. The hash input. |
| `s` | The packed solution: `ceil(N/2)` bytes, same nibble scheme as `givenGrid`, every cell `1..size` (no zeros), odd-`N` low nibble padding `0x0`. **NOT hashed** — settled decision 3. |
| `h` | The content hash. Build-time drift tripwire only. |
| `r` | `hardestRung` — the raw difficulty signal behind the tier (see D4). |

**Id serialization:** `{size}x{size}-{tier}-s{genSeed}-{index}`, where `tier` is the lowercase
`Difficulty` enum name and `index` is **zero-padded to exactly 6 digits**. An index ≥ 1,000,000
is a format error, asserted at PG4 — at 4,000 puzzles per pack it cannot arise, and defining it
as an error is cheaper than defining variable-width padding that would break round-tripping.

### ⛔⛔ THE LOUDEST WARNING IN THIS DOCUMENT — `i` IS AN IDENTIFIER, NOT AN OFFSET

**`i` MUST be stored, and MUST NEVER be inferred from a record's position in the `puzzles`
array.**

In a freshly written pack `i` happens to equal array position, **which is exactly what makes
this trap so easy to fall into** — the field looks redundant, and removing it looks like a
clean optimisation. It is not.

⛔ **GAPS IN `i` ARE LEGAL AND EXPECTED.** Any post-generation filter of a bad puzzle — a
record dropped at PG4, a puzzle pulled after ship, a dedupe pass — leaves a hole in the index
sequence while the surrounding records keep their identities. That is the format working as
designed.

⛔ **A READER THAT INFERS `i` FROM ARRAY POSITION SILENTLY REINTRODUCES THE EXACT
POSITION-IN-PACK CORRUPTION THE ENTIRE ID SCHEME EXISTS TO PREVENT.** Every id after the gap
shifts by one. The client's `{puzzleId → lastServedAt}` record then points at the wrong
puzzles: LRS re-serves recently-seen puzzles and starves ones it thinks it just showed. **It
fails silently** — nothing throws, nothing logs, the pool simply stops behaving like a pool.
Position-in-pack was rejected as the id scheme for precisely this failure, and a
position-inferring reader smuggles it back in through the parser after the id decision has
already been made correctly.

**Index is an identifier, not an offset. There is no valid reading of the array position.**

### `id` and `i` are a CHECKED redundancy

Load-time validation: `id == "${packId}-${i.toString().padLeft(6, '0')}"`. Deliberate
redundancy of the **checked** kind, the same belt-and-braces discipline the repo already
applies to the `SearchAbandoned` / `GeneratedPuzzle(` containment grep — two copies that are
asserted equal, never two copies left to drift.

### Invariant #5 gets STRONGER here, not weaker

`KillerPuzzle` makes a cageless save unexpressible **by the type system** (only `KillerPuzzle`
serializes; `Board` has no `toJson`). In this format, cages and cell values are **the same byte
blob**: a record without cages is not a degraded record, it is an **unparseable** one. The
format expresses invariant #5 at the byte level.

### Both grid sizes, one record

Nothing in the record is 9×9-specific. `boxRows`/`boxCols` inside `p` drive every derived
length — `N`, the `givenGrid` size, the solution size, the cell-index width. Invariant #4.

---

## (c) PACK FILE

One seed-run's puzzles for one tier, plus the metadata that identifies and reproduces them.

```jsonc
{
  "formatVersion": 1,
  "packId": "9x9-hard-s20260729",
  "boxRows": 3,
  "boxCols": 3,
  "tier": "hard",
  "genSeed": 20260729,
  "givens": 0,
  "drawProfile": "easy",
  "canonicalLayoutVersion": 1,
  "hashAlgorithm": "sha256-128",
  "generatorVersion": 1,
  "count": 4000,
  "puzzles": [ /* records, per (b) */ ]
}
```

**`packId` = `(gridSize, tier, genSeed)`, serialized `{size}x{size}-{tier}-s{genSeed}`.**

> ⚠️ **F4 RESTATED HERE, WHERE IT IS NEEDED: ONE PG3 SHARD WRITES UP TO THREE PACKS.** Because
> the pack id carries the tier, a shard that keeps its wrong-tier byproducts — which it must,
> since offline a wrong-tier puzzle is inventory rather than waste — writes **one pack per
> tier, all three sharing that shard's `genSeed`, each with its own `index` sequence starting
> at 0.** A reader must not assume one seed means one pack, and the manifest must not assume
> one entry per shard.

- **`boxRows` / `boxCols` are the AUTHORITATIVE geometry** (invariant #4). The `"9x9"` inside
  `packId` is a **label**, and must never be parsed for geometry.
- ⚠️ **`drawProfile: "easy"` on a `tier: "hard"` pack is CORRECT, NOT A TYPO.** The profile
  inversion is a standing production instruction: **to produce Hard 9×9, draw with the Easy
  profile.** Profile names describe the bias applied, not the tier produced, and at 9×9 they
  are anti-correlated. Stated at the field definition because otherwise the first reader will
  "fix" it. This field is also what makes `regenerate(id)` well-defined.
- **`givens`** — 12 for Easy 9×9, 0 for Medium and Hard. PG4 asserts every record's non-zero
  nibble count equals it. ⛔ **Medium and Hard get no givens and must not get any** — they are
  buildable givens-free via the Easy-profile draw.
- **`generatorVersion`** — an integer bumped deliberately when anything affecting the RNG
  stream or the partition changes. ⭐ **The hash ENFORCES; the version EXPLAINS.** This field
  never gates anything; it exists so that a tripwire failure is diagnosable rather than merely
  loud.
- **Geometry is duplicated** between pack level and every record's `p`. This is necessary, not
  sloppy: the canonical bytes must be **independently decodable**, since they are the hash
  input and must not depend on their container. PG4 asserts the two agree.

---

## (d) MANIFEST

The versioned, **APPENDABLE** top-level index of which packs make up each tier's shipped pool.

```jsonc
{
  "manifestFormatVersion": 1,
  "manifestRevision": 7,
  "minPackFormatVersion": 1,
  "maxPackFormatVersion": 1,
  "packs": [
    {
      "packId": "9x9-hard-s20260729",
      "tier": "hard",
      "boxRows": 3,
      "boxCols": 3,
      "count": 4000,
      "file": "packs/9x9-hard-s20260729.json",
      "fileHash": "<base64url sha256-128, 22 chars>"
    }
  ]
}
```

**A top-up APPENDS a `packs` entry and bumps `manifestRevision`. Existing entries are never
rewritten.** That is exactly what makes initial generation and server top-up the same
operation — the property Model Y was chosen for.

### Where the format-version lives — BOTH levels, versioning DIFFERENT THINGS

- **Pack-level `formatVersion` is AUTHORITATIVE for parsing that pack's records.** Under Model
  Y a tier's pool is many packs accumulated over time, so a top-up generated after a format
  revision carries a newer version than packs already sitting on the device. ⛔ **If the
  version lived only at the manifest, the manifest could not describe a mixed-version pool
  without lying** — and every format revision would force regenerating and re-shipping the
  entire pool, destroying appendability, which is Model Y's entire reason for existing.
- **`manifestFormatVersion` versions the MANIFEST'S OWN SHAPE** — how to read the pack list. It
  says nothing about record contents.
- **`minPackFormatVersion` / `maxPackFormatVersion` are a DERIVED summary**, so a client can
  fail fast before opening any pack file. Derived, therefore PG4 asserts they match the packs
  actually listed.

**Two versions, two jobs. Conflating them is precisely what breaks appendability.**

### `fileHash` and the record's `h` are TWO HASHES DOING TWO DIFFERENT JOBS

Stated here, at the definition, so a reader cannot collapse them:

- **`fileHash` (manifest, per pack) — ARRIVAL INTEGRITY.** *"Did this pack file reach us
  whole?"* It hashes the pack file's bytes and catches truncation and corruption in transit or
  at rest, particularly on a server top-up download.
- **`h` (record, per puzzle) — GENERATOR DRIFT.** *"Does regenerating this puzzle from its
  coordinates still produce the same puzzle?"* It hashes the KPZ1 content and catches a
  pipeline that has changed behaviour.

**A pack can arrive perfectly intact and still be full of drifted puzzles; a pack of
correctly-generated puzzles can arrive truncated.** Neither hash substitutes for the other, and
both are build-time — **neither is ever what the client keys seen-state on.**

---

## Three independent version numbers — never conflate them

| version | versions what | current |
|---|---|---|
| `KillerPuzzle.schemaVersion` | the **device save** format (`toJson`/`fromJson`, a game in progress) | 1 |
| `canonicalLayoutVersion` (and KPZ1's `layoutVersion` byte) | the **canonical byte layout** the hash is taken over | 1 |
| pack `formatVersion` | the **pack file / record** schema | 1 |

They are independent and will diverge. All three reading `1` today is a coincidence of timing,
not a relationship — **do not derive one from another, and do not bump them together out of
tidiness.**

---

## PG4 VALIDATION GUARD

*(A validation requirement the format ENABLES — not schema itself. It runs on the ~100/tier PG4
sample before the multi-day PG3 run, and its id checks re-run at every top-up.)*

⚠️ **TWO CORRECTIONS TO THE SENTENCE ABOVE, and the second is the one that matters.**
**(a)** *"the multi-day PG3 run"* is superseded: the full fill took **~2 hours, MEASURED**, at
`--concurrency 8` with shard-size 5,000 — not process-days.
⛔ **(b) THE ORDERING HAS INVERTED. PG3 HAS ALREADY RUN.** PG4 no longer runs *before* the fill and
no longer gates it; it validates a ~100/tier sample drawn **FROM THE BUILT PACKS**. The cost of a
format defect found now is a measured ~2 h re-fill, not the process-days the original ordering was
written to protect against. **The checks below are unchanged** — only when they run, and against
what, has moved.

**Seven checks, per record unless stated:**

1. **Well-formed.** `p` decodes; `KillerPuzzle` constructs — its existing constructors already
   validate cage overlap, cell bounds, cage size against the digit count, and sum plausibility
   against `Cage.minSumFor`/`maxSumFor`; and `isCompletePartition` is true (covers every cell,
   sums total `size * regionSum`).
2. **Solution consistency, ELEMENT-WISE.** Expand `s` to a `Board` and assert it is complete;
   satisfies classic row/column/box (`Board.isSolved`); satisfies **every cage — no repeated
   digit within the cage AND digits totalling exactly `cage.sum`**; and **agrees element-wise
   with `p`'s givens at every given cell.** ⭐ This is what stops a generation bug shipping a
   puzzle paired with the wrong solution.
3. **Uniqueness.** The stored solution is *the* solution — the adjudicated verdict is unique,
   and the solution found equals the stored one element-wise. ⛔ **An abandoned/undecided
   verdict is a HARD FAIL, never a pass** — an unproven verdict cannot license shipping
   (invariant #1). ⚠️ **See the adjudicator constraint below; this check must NOT use the Dart
   search.**
4. **Drift tripwire.** `hash(canonicalBytes(regenerate(id))) == h`. Fail → halt loud, do not
   ship.
5. **Checked redundancies.** `id == format(packId, i)`; the record's non-zero nibble count ==
   `pack.givens`; `TierTable.tierFor(r, config) == pack.tier`; record geometry == pack
   geometry; `pack.count == puzzles.length`; manifest `min`/`maxPackFormatVersion` match the
   listed packs.
6. **GLOBAL ID UNIQUENESS ACROSS THE WHOLE MANIFEST.** No two records anywhere share an `id`.
   ⚠️ **This is the LRS key's foundational requirement and the easiest item here to forget** —
   it is the only check that is not per-record and therefore the only one a per-record loop
   will silently skip. **Assert at PG4 AND at every top-up.**
7. **Duplicate-content report.** Two records sharing `h` are either a genuinely duplicate
   puzzle or a hash collision. **Report rather than necessarily fail** — more plausible on 6×6,
   whose puzzle space is far smaller, than on 9×9.

### ⚠️ CHECK 3 MUST USE THE CP-SAT ADJUDICATOR, NEVER THE DART SEARCH

Medium and Hard are **givens-free** — the 4–22 s `countSolutions` population. At 100 per tier
across both grid sizes and three tiers, roughly 600 uniqueness calls through
`KillerSolver.countSolutions` would run for hours and some would abandon under
`SolverBudget.standard`, which sits below the real 9×9 median.

**Use the offline CP-SAT adjudicator** (`spike/cpsat/`, already built and validated at 12,000+
adjudications with zero cap hits across the Hard-yield run and the givens sweep) — exactly as
HY and the givens sweep did. ⚠️ **A PG4 that naively loops the Dart search will look hung and
may fail for reasons that have nothing to do with the format.**

⚠️ **CP-SAT is a BUILD-TIME TOOL and is NEVER SHIPPED.** `engine/` stays pure Dart; the app's
dependency footprint does not change. And CP-SAT never supplies tier — difficulty is the
hardest technique REQUIRED, measured by our own rung ladder (invariant #3).

---

## ⛔ HARD SEQUENCING GATE — T MUST BE SETTLED BEFORE THE POOL SHIPS

**This is a gate on PG3's real run, of the same class as the Amit tier→volume confirmation
gate — not a footnote.**

**Tier is baked into the id.** A post-ship `TierTable._byRung` recalibration is therefore an
**ID-CHANGING EVENT**: a puzzle moving Medium → Easy gets a new id, the client's LRS entry
under the old id goes stale, that puzzle reads as unseen, and it may be served once more.

**T (tier calibration) is a LIVE OWED item.** Its boundaries are an uncalibrated first cut from
`SOLVER_DESIGN.md` §2 — rung 4 (Medium vs Hard) is explicitly the fuzziest — and calibrating
them is exactly what a generated pool exists to enable. **A recalibration is therefore not
hypothetical; it is anticipated work.**

⛔ **THEREFORE: T MUST BE SETTLED BEFORE THE POOL SHIPS**, or the one-time re-serve must be
explicitly accepted as a known cost.

⚠️ **STORING `hardestRung` (D4) DOES NOT REMOVE THIS GATE, AND MUST NOT BE READ AS DOING SO.**
What `r` buys is that a future re-tier can be **evaluated and applied without regenerating the
pool** — the rung is the raw signal, and `TierTable.tierFor(r, config)` re-derives the tier from
stored data. **It makes re-tiering CHEAPER. It does not make the id STABLE**, because the id
carries the tier and a re-tiered puzzle's id changes regardless of how cheaply the new tier was
computed. **Cheap re-tier, unstable id — both true, and the gate stands on the second.**

*(The id scheme itself is settled and is NOT reopened by this. The alternative — position-in-
pack — is strictly worse, and this consequence is recorded so it is not discovered after ship.)*

---

## Obligations this format creates

**On PG3 — `regenerate(id)` must exist and be DETERMINISTIC.** The drift tripwire is meaningless
without it. Reproducing `(gridSize, tier, genSeed, index)` exactly means reproducing the whole
draw: the solved grid, the partition under the recorded `drawProfile`, **and — for Easy — the
digger's own RNG consumption**, since `GivensDigger` shuffles per pass and its stream position
decides which locally-minimal given set the dig lands in. **Invariant #6 is what makes this
possible; PG3 is what must actually deliver it.** Named here so PG3 inherits the obligation
rather than discovering it.

✅ **On the canonical-bytes builder — the `Cage` cell-sort PINNING TEST — DISCHARGED.** KPZ1's byte
stability depends on `Cage`'s factory sorting cells row-major before storing (finding F1). The
obligation was that it *"lands WITH the builder code, as its own test in the same commit"* — and it
did: **the pinning test landed in the KPZ1 codec commit `15227e0`, alongside the builder, exactly as
required.** The hash was never taken over an unpinned assumption. *(Original wording kept above in
substance so the obligation and its discharge are both on the record.)*

✅ **On the freeze — the F3 amendment is DISCHARGED.** This document recorded that the content
hash gives the freeze on `cage_partitioner.dart` / `cage_size_profile.dart` **a new reason to
hold**, and routed the substance to *"CLAUDE.md's freeze block as its own separate `docs(claude):`
touch."* **That touch is the commit carrying this edit:** CLAUDE.md's freeze block now records the
de-facto lock — `regenerate(id)` runs `CagePartitioner` over a seeded stream, so lifting the freeze
would stale every hash in the built pool and fire the PG4 tripwire across 84,581 records — and
states the freeze as standing on two enumerated reasons.

✅ **On the engine package — `crypto` as a `dev_dependency` (decision D3) — LANDED with phase D.**
⚠️ A pubspec change; CLAUDE.md's *"a pubspec change is not complete until an iOS build has run"*
rule is about `app/pubspec.yaml` and `Podfile.lock` and does not bind a pure-Dart package with no
plugins — **and that callout WAS made explicitly at that commit**, so both halves of this
obligation are discharged: the dependency is a dev one, and the reason the iOS rule does not
reach it was stated rather than passed over. **Kept rather than deleted** — it is the record of
why, and a future reader meeting `crypto` in the pubspec needs it.

**On the freeze — one line, the substance lives elsewhere.** The content hash gives the freeze
on `cage_partitioner.dart` and `cage_size_profile.dart` **a new reason to hold** (finding F3).
**Recorded in CLAUDE.md's freeze block as its own separate commit** — this document only points
at it.

---

## Five decisions, recorded with their reasoning

| # | decision | resolution |
|---|---|---|
| **D1** | Container encoding | **COMPACT** — `p`/`s` as base64 KPZ1 bytes. Verbose JSON cages would reuse `KillerPuzzle.toJson`'s readable shape but cost ~38 MB across ~24,000 puzzles against **~9.3 MB** compact, and would need a second parser that can drift from the hash input. Opacity is mitigated by PG4 and by a `tool/pack_dump.dart` debug printer (**noted, not built**). |
| **D2** | Hash algorithm and width | **`sha256-128`** — the **leading 16 bytes** of the SHA-256 digest, base64url unpadded, 22 chars. A drift tripwire, not a security control; 128 bits is overwhelming at pool scale and saves ~1 MB against hex-256. |
| **D3** | `crypto` dependency | **`dev_dependency` of `killer_engine`, not a dependency.** Tools under `engine/tool/` resolve it when run from inside the package; `app/`, depending on the engine by path, does **not** inherit dev-deps — so the shipped app never gains it and `engine/lib` stays dependency-free. The canonical-bytes builder itself lives in `engine/lib/src/` (pure, unit-testable, no dependency); only the digest is computed tool-side. |
| **D4** | Store `hardestRung` per record | **YES.** T is a live OWED item; with `r` stored, a re-tier is metadata work rather than regeneration, and PG4 turns it into a checked redundancy (`tierFor(r) == pack.tier`). Costs ~2 bytes per record. ⚠️ **Does not remove the T sequencing gate — see above.** |
| **D5** | `fileHash` in the manifest | **YES.** Cheap, and it gives top-up downloads an arrival-integrity check the content hash structurally cannot provide. Its distinctness from `h` is stated at its own definition so the two cannot be collapsed. |

---

## Size estimate (informational, not a bar)

Per 9×9 record: KPZ1 ≈ 218 bytes → base64 ≈ 292; solution 41 → 56; id 26; hash 22; JSON
overhead ≈ 40 → **≈ 480 bytes**. Per 6×6 record ≈ 290 bytes.

At the shipped pool scope — **Easy/Medium/Hard × {6×6, 9×9} at 4,000 each, Expert omitted** —
that is roughly **5.8 MB (9×9) + 3.5 MB (6×6) ≈ 9.3 MB uncompressed**, and appreciably less as
a compressed app asset. Recorded as a sanity check on D1, not as a constraint anything is
gated on.

---

## Open questions (revisit when the format is built)

- **Does step 8's loader want the whole manifest in memory, or per-tier lazy pack loading?** The
  format supports both — packs are separate files listed by a manifest — and the answer is a
  step-8 memory question, not a format one. Recorded so it is not mistaken for a format gap.
- **Does a top-up ever need to RETIRE a pack** (remove an entry rather than append one)?
  Nothing requires it today. If it ever does, note that retiring a pack does not disturb any
  surviving id — which is the appendable design paying off a second time.
- **Is `drawProfile` ever anything but `easy` at 9×9?** Not under the profile inversion as
  measured. The field exists because provenance must be recorded, not because variation is
  expected.
