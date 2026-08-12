# STEP8_POOL_LOADER.md — the pool loader (phase 2 of the app build)

**The paper design for step 8, the loader that reads the shipped pool and decides which puzzle
to serve.** Written before any loader code, and what that code is grounded against. If the
implementation diverges from this doc, one of them is wrong — reconcile before committing.

Read alongside `CLAUDE.md` (the invariants, the pre-generation decision, the LRS serving
semantics — **and it wins on any conflict**), `docs/PG1_PACK_FORMAT.md` (the pack and manifest
format this reads), and `docs/TRANSFER_MANIFEST.md` (step 8's place in the build sequence).

⚠️ **STEP 8 SHRANK UNDER THE PRE-GENERATION DECISION.** The manifest's step 8 was
`puzzle_service.dart` — "pool/isolate wiring", orchestrating background generation. It does not
do that. **It loads an asset pack and tracks seen state.** Invariant #8's INTENT (never a
spinner on New Game) is satisfied by offline pre-generation, more completely than an isolate
would have.

---

## Scope — what phase 2 is, and what it is NOT

**Phase 2 builds the MECHANISM.** The serving POLICY is already fixed by CLAUDE.md and is not
reopened here: **next-unseen → server top-up → LRS → never reset.**

⛔ **NOT in phase 2**, each for its own reason:

- **No UI.** The loader is headless and testable without Flutter.
- **No wiring to the promoted pool.** Promotion of `pool/out/` into `app/` is phase 3 and is
  **gated on T (tier calibration)** — tier is baked into the coordinate id, so a
  `TierTable._byRung` recalibration renumbers puzzles across tiers and stales the client's
  `{puzzleId → lastServedAt}` record. The fixed order is **generate [DONE] → calibrate T →
  promote to `app/` → ship.**
- **No real persistence.** Phase 2 ships an in-memory `SeenStateStore`; the durable
  implementation drops in behind the same interface in phase 3 **with zero logic change**.
- **No server top-up.** It is an OPEN SEAM (see Component 2), positioned but not implemented.
- **No arrival-integrity checking.** See "Obligations and open questions".

---

## The measured numbers this design rests on

Taken from the real built manifest (`pool/out/manifest.json`, gitignored artifact) at the time
of writing. **Both confirm-before-build numbers came back favourable, and the largest-bucket one
changed the design** — see F4.

| bucket | listed packs | records | MB on disk |
|---|---|---|---|
| 9×9 easy | 11 | 5,450 | 2.46 |
| 9×9 medium | 20 | 4,140 | 1.89 |
| 9×9 hard | 48 | 4,011 | 1.82 |
| 6×6 easy | 19 | 4,151 | 1.09 |
| 6×6 medium | 8 | 4,150 | 1.09 |
| 6×6 hard | 81 | 4,038 | 1.05 |
| **TOTAL** | **187** | **25,940** | **9.39** |

- **Manifest size: 43,752 bytes** for 187 pack entries. Eager residency is trivially affordable.
- **Largest bucket: 9×9 easy, 5,450 records.** Under F4 below it is never decoded wholesale, so
  this stopped being the binding constraint the design was originally shaped around.
- The 9.39 MB total lands almost exactly on PG1's ~9.3 MB projection.
- ⚠️ **388 pack files exist on disk; the manifest lists 187.** The remainder is PG3 reserve.

---

## Four findings that shape the design

Each was checked against source or against the built pool. **F3 and F4 changed the design from
how it was first briefed** — they are recorded here because the rejected version is the one a
future reader would otherwise reinvent.

### F1 — the puzzle id is an OPAQUE STRING to this loader

`engine/lib/src/pack_format.dart` already fixes the contract, in its own header:

> ⚠️ NO PARSER LIVES HERE, DELIBERATELY. […] the pool loader keys seen-state on the id as an
> opaque string. A parser would be a SECOND definition of the id with nothing consuming it, and
> PG1's discipline on this format is one definition, one parser.

The id MEANS the coordinate `(gridSize, tier, genSeed, index)` — that is exactly what makes it
stable across top-up. **But this loader must never materialize that tuple.** `formatPuzzleId`
is the one definition; a decomposer would be a second one, free to drift from it.

⛔ **THE CONSEQUENCE IS STRUCTURAL, NOT STYLISTIC: the store cannot scope by tier**, because
scoping by tier would mean parsing the id. **Tier scoping therefore lives loader-side**, which
is where pack membership already had to live. See Component 1.

### F2 — the manifest contains NO puzzle ids

A manifest entry is `{packId, tier, boxRows, boxCols, count, file, fileHash}`. There is no
per-puzzle index anywhere in it.

"Index eager" therefore means **MANIFEST eager**. A tier's id list does not come with the
manifest and cannot; it is built on first use of that tier, from the pack files themselves.

### F3 — ⛔ THE LANDMINE: `count` IS NOT `maxIndex + 1`

**Ids are READ FROM RECORDS. They are NEVER synthesized.**

`count` is `puzzles.length`. The record's `i` is an identifier, and **PG1 states that gaps in it
are legal and expected** — any post-generation filter (a record dropped at PG4, a puzzle pulled
after ship, a dedupe pass) leaves a hole while the surrounding records keep their identities.

⚠️ **AND THE WRONG IMPLEMENTATION PASSES TODAY.** All 187 listed packs were checked: `i` is
contiguous `0..count-1` in **every one**, across all 25,940 records. So building a tier's id
list as `formatPuzzleId(packId, k) for k in 0..count-1` reproduces every real id **exactly, on
today's data** — and shifts every id past the first ever-filtered record, silently, forever
after. The client's LRS record then points at the wrong puzzles: it re-serves recently-seen ones
and starves ones it believes it just showed.

⭐ **This is the i-as-offset trap ONE LEVEL ABOVE where PG1 warns about it.** PG1 guards
array-position-within-a-pack, at the parser. This is enumeration-from-`count`, at the manifest —
a different site, the same corruption, and it looks like an optimisation that avoids opening
files. **The contiguity of the current pool is an accident of the initial build, not a
guarantee.**

### F4 — A TIER'S DECODED SET IS NEVER NEEDED

Serving needs exactly two things: the tier's **id list**, to decide WHICH puzzle, and **one
decoded puzzle**, the one being served. Nothing requires decoding the other 5,449.

This retires "a tier's decoded set is resident while in play" as the loading model. The decoded
footprint is never materialized at all, so the largest-bucket decode cost stops being a binding
constraint rather than merely being affordable.

---

## Component 1 — `SeenStateStore`

```dart
abstract class SeenStateStore {
  /// The moment this puzzle was last SERVED, or null if it has never been.
  DateTime? lastServedAt(String id);

  /// Records that this puzzle was served at [at].
  void stamp(String id, DateTime at);
}
```

**Two methods, and the count is load-bearing in both directions.**

- **Keyed on the coordinate id, as an OPAQUE STRING** (F1). ⛔ Never the content hash — `h` is a
  build-time drift tripwire and PG1 is explicit that neither hash is ever what the client keys
  seen-state on. Never pack position. Never `i` as an offset.
- **`stamp` is the ONLY mutator, and that is the whole design.** Solved, abandoned and skipped
  must stamp identically, because the event being recorded is that the player SAW it — which is
  the only thing "does this feel like a repeat" turns on. ⭐ **Uniformity here is the ABSENCE of
  any other method to call, not a convention a caller has to remember.** A second mutator
  (`markSolved`, `markAbandoned`) would make divergence expressible, and therefore eventual.
- **The store does not know about packs, tiers or geometry.** It is a `{String → DateTime}`
  record with a narrow surface. It cannot leak position into the id because it never sees one.
- **`null` means unseen**, and is the sole representation of unseen. There is no `bool isSeen`
  to disagree with the timestamp.

**Phase 2 ships the in-memory implementation** for fixture tests. Phase 3's durable store
implements the same two methods; no selection logic moves.

---

## Component 2 — selection: next-unseen, then LRS

Selection is **loader-side**, over the tier's id list (F1 forces this; F2 supplies the list).

```
serve(tier):
  ids = idsForTier(tier)                      // ascending, see ORDERING
  unseen = first id in ids with store.lastServedAt(id) == null
  if unseen != null:
      store.stamp(unseen, now); return decode(unseen)

  // ── top-up seam sits HERE, ahead of LRS (phase 3) ──

  lrs = id in ids minimising (lastServedAt, id)   // id breaks ties, see ORDERING
  store.stamp(lrs, now); return decode(lrs)
```

- **Normal path is next-unseen** — the first id in the tier absent from the store.
- **Exhaustion is LRS, never a reset and never a hard stop.** The puzzle shown longest ago comes
  back, so the gap before any repeat is maximal by construction and the tier reads as
  effectively infinite.
- ⚠️ **THE TOP-UP SEAM IS POSITIONED, NOT BUILT.** It sits **ahead of LRS**: a server top-up,
  when available, appends a pack and the tier has unseen puzzles again. Phase 2 logic is exactly
  *unseen-exists → serve unseen; else → LRS*, which is the same shape with the middle rung
  absent. Because a top-up is just another pack appended to the manifest — PG1's Model Y, where
  initial generation and top-up are the same operation — **wiring it later adds no branch to
  this function.**
- **LRS re-stamps on serve.** Without that the same puzzle is selected again immediately, since
  its timestamp would still be the minimum.

---

## ORDERING — one rule, used twice

**Ascending `String.compareTo` on the full puzzle id.**

It defines both *"first"* for next-unseen and the *same-timestamp tiebreak* for LRS. One rule,
stated once, used in two places.

- **Parser-free** — it operates on the opaque string, so it does not reintroduce what F1
  forbids.
- **Agrees with numeric index order within a pack**, because the index is zero-padded to exactly
  six digits. ⭐ **That padding is what makes lexicographic ordering correct here** — PG1 chose
  fixed width so ids round-trip, and this design depends on that choice a second way.
- **Total and deterministic**, independent of manifest order and of the order packs happen to be
  read in. Same-millisecond ties are real and must be reproducible against a fixture, so the
  tiebreak cannot be left to iteration order.

⚠️ **A POLICY OBSERVATION, DELIBERATELY NOT ACTED ON: this serves each tier in generation
order.** Whether the pool should instead feel shuffled is a PRODUCT decision (Rohan's), not a
mechanism change, and nothing here should be read as having settled it.

---

## Component 3 — loading: MANIFEST EAGER, PACKS LAZY PER TIER, DECODE ONE

Three residency levels, each holding strictly less than the level the design started from:

1. **Manifest — EAGER.** 43,752 bytes. Pack list only; no puzzle ids exist in it (F2).
   ⚠️ **EAGER MEANS MEMOISED ON THE FIRST TIER BUILD, NOT READ AT CONSTRUCTION — and the
   difference is forced, not a shortcut.** `PoolLoader`'s constructor is SYNCHRONOUS and
   `PackSource.readManifest()` returns a `Future` by necessity (the app reads the Flutter asset
   bundle), so there is no construction-time moment at which the manifest could be read. Making it
   literally construction-eager would require an async `init()` that every caller has to remember —
   a new obligation on the Phase 4 code that constructs the loader, in exchange for nothing. The
   residency this section specifies is **one parse per loader**, and `_packEntries` delivers exactly
   that. *(Recorded because the code shipped re-reading the manifest once per TIER — up to six times
   — while its own comment claimed otherwise; the code was fixed to match this section, and this
   line is the mechanism the section had skipped.)*
2. **A tier's id list — LAZY, built on first use of that tier.** Read that tier's listed packs,
   take each record's `id` **from the record** (F3), keep the ids plus a locator back to the
   record. ⛔ **KPZ1 bytes are NOT decoded at this stage.** For the largest tier this is ~5,450
   ids, roughly 165 KB of character data.
3. **One puzzle — DECODED ON SERVE.** `Kpz1().decode(bytes)` for the single selected record.

⛔ **THE MANIFEST IS THE POOL — NEVER DIRECTORY-SCAN.** 388 pack files sit beside 187 listed
ones; the unlisted remainder is PG3 reserve and **must never be served.** A directory scan would
silently inflate the pool with packs that were never validated or counted.

**Pack bytes arrive through an INJECTED SOURCE, not a file read.** `engine/lib` contains no
`dart:io` and must not gain any: the app reads packs from the Flutter asset bundle, and tests
supply an in-memory map. The loader therefore takes a source abstraction and never opens a file
itself. *(`dart:convert` for JSON is a core library, not a package dependency — it does not
touch PG1 F2's "`engine/` has zero runtime dependencies" claim, which is about `dependencies:`
in the pubspec.)*

---

## Verify by absence — what review checks is NOT there

The repo's standing idiom, applied to this component. Each line is greppable:

- **No id parsing.** The loader never splits, substrings, regexes or otherwise decomposes a
  puzzle id. `formatPuzzleId` stays the one definition (F1).
- **No id synthesis from `count` or from array position.** Every id served was read from a
  record's `id` field (F3).
- **No content hash in the seen-state path.** `h` and `fileHash` are build-time only; neither
  reaches the store.
- **No `dart:io` in `engine/lib`.**
- **No `package:crypto` in `engine/lib`** — PG1 decision D3 keeps it a dev dependency, and the
  loader needs no digest.
- **No directory scanning** — packs are reached only through manifest entries.
- **No second mutator on `SeenStateStore`.**

---

## The test plan — written BEFORE the implementation

⚠️ **The fixture is SYNTHETIC AND COMMITTED.** `pool/out/` is gitignored, so no test may read
the real pool. Records are built by encoding constructed `KillerPuzzle`s through
`Kpz1().encode()` — the same discipline `pack_dump_test.dart` states: a passing test then proves
the codec round-trips on data the codec itself produced.

| # | test | what it guards |
|---|---|---|
| 1 | next-unseen, empty store → lowest id | the normal path |
| 2 | next-unseen, partially seen → first absent id | seen puzzles are skipped |
| 3 | **gaps in `i`** — pack with `i = [0,1,3,7]`, `count = 4` | **F3.** Serves `0,1,3,7`; id `…-000002` is NEVER produced |
| 4 | LRS on exhaustion → oldest `lastServedAt` wins | the exhaustion path |
| 5 | LRS tiebreak → equal timestamps, lexicographically smallest id, stable across runs | ORDERING |
| 6 | LRS re-stamps → the same puzzle is not returned twice running | the re-stamp |
| 7 | unlisted pack present but not in manifest → never served | manifest-is-the-pool |
| 8 | verify-by-absence: no id is parsed | F1 |
| 9 | two tiers on one loader → **one** manifest read, both served correctly | the Component 3 memoisation |

⚠️ **ROW 9 WAS NOT WRITTEN BEFORE THE IMPLEMENTATION, AND SAYING SO IS THE POINT OF THIS
NOTE.** Rows 1–8 were; row 9 was added later, with the fix that made the manifest actually
held-once, because **no test among rows 1–8 could see the difference** — every one of them
serves a single `(config, tier)`, so exactly one tier index is ever built and re-reading the
manifest is indistinguishable from holding it. The header above stays true of rows 1–8; this row
is a retrofit and is labelled as one rather than quietly folded in.

⭐ **Test 3 ships EVEN THOUGH the live pool is contiguous — precisely BECAUSE it is
contiguous.** Every listed pack today satisfies `i == position`, so an implementation that
synthesizes ids from `count` passes **every other test in this table** and ships. Test 3 is the
only thing standing between that implementation and a silently corrupted LRS record.

### ⚠️ ONE OPEN QUESTION THE TESTS COMMIT MUST ANSWER: the `_puzzle` fixture helper

The intent was to reuse `pack_dump_test.dart`'s builder rather than invent a second one.
**Literal reuse is impossible: `_puzzle` is private**, and there is no shared-helper convention
in `engine/test/` (every file is `*_test.dart`).

**Seven `_puzzle` helpers already exist** across the suite with differing signatures — and
`pack_dump_test.dart` carries a comment recording that two of them DRIFTED, leaving
`pg4_validate_test.dart` asserting that an invalid solution passed. An eighth copy repeats
exactly the risk that comment documents.

**Resolution is the reviewer's**, and the options are: an eighth file-local copy using the
identical box-shifted Latin square and carrying the identical warning (consistent with the
repo's current convention, and the cheapest); or extracting a shared fixture helper, which
touches existing test files and is **its own commit with its own review**, never folded into
this work.

---

## Obligations and open questions

**Deferred to phase 3, recorded so they are not mistaken for gaps here:**

- **Durable persistence** behind `SeenStateStore` — the interface exists so this is a drop-in.
- **The server top-up rung**, at the seam Component 2 positions.
- **Promotion of the pool into `app/`**, gated on T.
- ✅ **Whether the id index is precomputed at build time — MEASURED, AND THE ANSWER IS NO.**
  6×6-hard spans **81 packs for 4,038 records** (~50 each), so building that tier's id list
  lazily means opening 81 asset files — and `docs/SELECTION_SCREEN_DESIGN.md` §1 timed exactly
  that on a physical iOS device (`--profile`, cold): **28.1 and 48.4 ms across 82 pack reads**
  (M3). §1.1's closure is that the whole serve is **under 50 ms**, which is not worth
  precomputing, so this standing instruction is discharged: **measured, do not optimise.**
  ⚠️ §1.3 bounds it — M5, the memoised second serve, is a 6×6-hard figure that **must not be
  restated as a flat zero**, and Android remains measured-owed.
- ⚠️ **Arrival-integrity checking is NOT built, and building it has a cost worth stating.**
  PG1's `fileHash` answers *"did this pack file reach us whole?"* — which matters for a
  downloaded top-up, not for a bundled asset that ships inside the binary. Verifying it on
  device would require a SHA-256 in `engine/lib`, **pulling `crypto` out of dev-dependencies and
  into the shipped app's dependency footprint** — reversing PG1 decision D3. That is a
  deliberate decision for whoever builds top-up, not an oversight here.

**Open, and genuinely open:**

- **Does the loader want the whole manifest in memory, or per-tier lazy pack loading?** PG1
  recorded this as a step-8 question rather than a format gap. ✅ **ANSWERED HERE: both.**
  Manifest eager (44 KB), packs lazy per tier, decode one. F4 is why the answer is not the more
  cautious one the question anticipated.
- **Does a top-up ever need to RETIRE a pack?** Nothing requires it today. Retiring one disturbs
  no surviving id — the appendable design paying off a second time.
