# AVAILABLE_BUCKETS_DESIGN.md — the pool's bucket inventory

**The paper design for `PoolLoader.availableBuckets()`: the engine API that answers "which
(geometry, tier) pairs can this pool serve?"** Written before any code, and what that code is
grounded against. If the implementation diverges from this doc, one of them is wrong — reconcile
before committing.

Read alongside `CLAUDE.md` (the invariants and the discipline — **it wins on any conflict**),
`docs/STEP8_POOL_LOADER.md` (the loader this extends, and F1 in particular),
`docs/PG1_PACK_FORMAT.md` (the manifest shape it reads), and `docs/GAME_SCREEN_DESIGN.md` §5.2
(which hands the availability guard to the selection screen).

⚠️ **THIS IS A DESIGN DOC, NOT A SCORED PREDICTION.** It specifies build work, not a
measurement. What it inherits from the scored gates is the predict-then-build order.

---

## 0 — Why this exists

`PoolLoader.serve` throws `StateError` for a `(geometry, tier)` the manifest lists no pack for,
and `Difficulty` still carries `beginner` and `expert` that the pool cannot serve. `CLAUDE.md`
records the consequence: **the selection screen's difficulty list is the only guard between the
UI and that `StateError`.**

Splendid could afford a loose static list — its generator would attempt anything. Killer cannot.
The recon found the guard has three possible shapes, and this doc builds the third:

1. **A static list in the selection screen.** Cheapest, no new API — and a second definition of
   what the pool holds, free to drift from the pool.
2. **The app parses the manifest itself** via the public `AssetPackSource.readManifest()`.
   Manifest-derived and honest, but it puts a **second manifest parser in `app/`** beside
   `PoolLoader._manifestEntries`, and re-reads a manifest the loader already holds.
3. ⭐ **A derived API on `PoolLoader`.** One parser, one definition, no second read. **Chosen.**

⛔ **THE GUARD MUST BE DERIVED, NOT DECLARED.** A hand-maintained tier list is correct only until
the pool changes; a derived one cannot be wrong about the pool because it *is* the pool.

---

## 1 — The signature

```dart
/// Which `(geometry, tier)` pairs the manifest lists packs for.
Future<Map<GridConfig, Set<Difficulty>>> availableBuckets() async
```

### 1.1 Why a `Map`, and not the `Set<(GridConfig, Difficulty)>` first proposed

**The recon revised this shape twice, and the reason is the screen's actual query.** The screen
asks two different things, and only one of them is a membership test:

| the screen's question | with the Map | with a flat Set |
|---|---|---|
| **(a)** may I serve `(config, tier)`? | `b[config]?.contains(tier) ?? false` | `b.contains((config, tier))` |
| **(b)** which difficulty chips do I render for this grid size? | `b[config] ?? const {}` | a `.where` + `.map` over every pair |

⭐ **(b) IS THE ONE THAT MATTERS, because (b) is what replaces the static list.** Splendid's
`_availableDifficulties` getter returns a list per grid size; that getter is the thing being made
derived. A flat set answers (a) more prettily and makes (b) — the real job — a fold. The Map
answers both, and (a) collapses to one line either way.

### 1.2 Why `GridConfig` and not `({int boxRows, int boxCols})`

⭐ **`GridConfig` has value equality on `(boxRows, boxCols)`** (`operator ==` and `hashCode`,
both in `grid_config.dart`), so it is a legal `Map` key with no wrapper. Its heavy region lists
are `late final` and take no part in equality, so the handful of configs this builds are free.

⛔ **Returning raw ints would push geometry arithmetic into the UI**, which invariant #4 exists to
prevent: the screen would have to either reconstruct a `GridConfig` at every call site or compare
`boxRows == 3 && boxCols == 3` in widget code. The screen already holds `GridConfig` objects —
it must, to call `serve` — so returning the same type means **no translation at the call site at
all.**

### 1.3 Ordering is the CALLER'S, deliberately

`Set<Difficulty>` is unordered, and that is honest: the manifest's entry order is a build
artifact, not a difficulty ranking. **The chip list wants easiest → hardest, which the caller
derives by sorting on `Difficulty.index`** — an ordinal `tier_table.dart` documents as meaningful
("Ordered easiest → hardest"). ⛔ **Do not return a `List` to fake an order the manifest does not
carry**; that would make an arbitrary order look authoritative.

---

## 2 — Where the translation lives: IN THE ENGINE

**`GridConfig(boxRows, boxCols)` is constructed inside `availableBuckets()`, from the manifest's
own integer fields.** Decided, with the reason:

- Geometry construction is engine business (invariant #4). The screen's job is to pick a config,
  not to build one out of loose ints it read from a pack manifest.
- The alternative — returning ints and letting the screen construct — creates a site where the UI
  can get the box shape wrong, silently, for exactly one grid size.
- It costs nothing: the `late final` region lists are never touched by this path.

---

## 3 — F1: DERIVED FROM `_packEntries`, NEVER FROM AN ID

⛔ **THE HARD CONSTRAINT, AND IT IS THE REASON THIS API BELONGS IN THE ENGINE AT ALL.**
`docs/STEP8_POOL_LOADER.md` F1 fixes the id as an **opaque string**: `formatPuzzleId` /
`formatPackId` are the one definition, and a decomposer anywhere would be a second one, free to
drift. A packId *looks* like it carries `9x9-easy-s…`, which is precisely the trap — `_buildIndex`
already carries the warning that **"the `9x9` inside a packId is a label and must never be parsed
for geometry."**

**`availableBuckets()` reads exactly three fields off each entry — `tier`, `boxRows`, `boxCols` —
and never touches `packId` or `file`.** This is the same projection `_buildIndex` performs; the
only difference is that it is unfiltered.

✅ **The constraint is satisfiable by construction, not by discipline**: the manifest carries tier
and box shape as first-class fields, so there is no motive to parse an id even under time
pressure.

---

## 4 — The tier string → `Difficulty` direction, and what an unknown name does

⚠️ **THIS IS THE ONE GENUINELY NEW OPERATION, AND THE RECON FOUND NO PRECEDENT FOR IT.** Every
existing tier comparison in the engine runs enum → string (`tier.name`), because `serve` is
*handed* a `Difficulty`. Enumeration must run the other way, and that direction can meet a
well-formed name the enum does not have.

### 4.1 The behaviour — skip, and the line that bounds it

⭐ **DECIDED: a well-formed but UNRECOGNISED tier name is SKIPPED, not thrown.**

The manifest is versioned and appendable (PG1's Model Y — top-up is just another pack). A future
pack could carry a tier this client's `Difficulty` cannot name. **A tier the client cannot name
is a tier it cannot serve** — `serve` takes a `Difficulty`, and there is no value to pass — **so
excluding it from "what can I serve?" is the CORRECT answer, not an error.** Throwing would let
one unknown pack make an older client unable to list *any* bucket, turning a forward-compatible
format into a hard failure.

⛔ **AND THIS MUST NOT BE "MADE CONSISTENT" WITH THE REST OF THE LOADER.** `_decode` and
`_buildIndex` throw `FormatException` freely, and they are right to: they are asked to serve one
specific thing and cannot. **This method is asked to ENUMERATE, and can answer honestly about the
subset it understands.** The distinction is the method's contract, not an inconsistency.

⛔ **THE LINE IS "UNRECOGNISED", NOT "MALFORMED".** A structurally wrong entry still throws
`FormatException`, exactly as `_buildIndex` would: `tier` not a string, `boxRows` or `boxCols` not
an int. Only a well-formed string that is not a `Difficulty` name is skipped. **Skipping a
malformed entry would hide a corrupt manifest behind a shorter list.**

⚠️ **AND THE OBVIOUS WORRY IS NARROWER THAN IT LOOKS: `Difficulty` ALREADY CARRIES `beginner` AND
`expert`.** A top-up shipping 9×9 Expert packs would be **recognised and included**, and the chip
would appear with no code change — the derived guard doing exactly its job. The skip bites only on
a tier name that does not exist in the enum at all, i.e. one added to the format after this client
shipped.

### 4.2 The skip is SILENT AT RUNTIME — decided, not defaulted

⭐ **DECIDED: no runtime signal. No `debugPrint`, no logger, no `assert`.** Three reasons, each
independently sufficient:

1. **It is not an error.** §4.1's whole argument is that excluding an unnameable tier is the
   correct answer. A warning on correct behaviour trains readers to ignore warnings.
2. ⛔ **An `assert` would CRASH ON DATA THIS DESIGN CALLS LEGAL** — and it would contradict a
   stated rule: `pool_loader.dart`'s header records that **every failure on this path is a
   `FormatException` and NONE is an assert.** An assert here would be the first, on the one input
   that is not a failure.
3. **`engine/lib` has no logging seam, and inventing one for this is a bigger decision than the
   API.** It is pure Dart with no `dart:io` and no Flutter — deliberately, so the app can supply
   the asset bundle. There is nowhere for a message to go.

⛔ **BUT SILENT AT RUNTIME IS NOT THE SAME AS UNDETECTED, AND DEFAULTING TO "SILENT, GOOD LUCK"
WAS THE THING TO AVOID.** A dropped bucket that looks identical to a bucket that never existed is
the invisible-drift class this project hunts. §4.3 is where it becomes visible.

### 4.3 Where the drift DOES surface — the test suite, not the device

⛔ **THE MOTIVATING GAP: §7's T9 CANNOT SEE A SILENT SKIP.** T9 asserts the shipped manifest
yields exactly the six buckets. **An unnameable seventh is dropped BEFORE that comparison, so the
set is still six and T9 PASSES.** The test written to pin the artifact is blind to the one failure
mode the skip introduces.

⭐ **THEREFORE: `T11 — every `tier` string in the shipped manifest is a recognised `Difficulty`
name.`** A real-bundle test that reads the manifest's tier values directly and asserts each one
maps to an enum value. It is the breadcrumb, and it is placed where a breadcrumb can be acted on:
**a pool carrying a tier this client cannot name fails the suite at build time**, in front of the
person who can fix it, rather than shrinking a chip list in a shipped app in front of a player who
cannot.

⚠️ **T11 IS NOT A DUPLICATE OF T9, AND THE DIFFERENCE IS THE POINT.** T9 asks *"is the derived
result what we expect?"* — a question about the method's output. T11 asks *"did anything get
dropped on the way?"* — a question about its input, which the output cannot answer.

### 4.4 The real long-term mechanism, named because it is NOT built

⚠️ **AN UNNAMEABLE TIER IS A SYMPTOM; THE DISEASE IS A POOL NEWER THAN ITS CLIENT — AND THE
MANIFEST ALREADY CARRIES THE FIELDS THAT WOULD DETECT IT.** Its header holds
`manifestFormatVersion`, `minPackFormatVersion` and `maxPackFormatVersion`. ⛔ **`PoolLoader`
reads NONE of them today** — `_manifestEntries` takes `packs` and nothing else.

**A version check is the correct home for "this pool is newer than this app", and this design does
not build it**: it belongs with the top-up rung (`docs/STEP8_POOL_LOADER.md` Component 2), which is
the only thing that can deliver a newer pool, and it would want a product answer about what the app
does when it finds one. **Recorded here so the next author knows the skip is a deliberately narrow
local decision, not the whole story** — see §10 item 3.

---

## 5 — One parse, and no second memo

**`availableBuckets()` calls the existing `_manifestEntries()` and nothing else.** It must not
call `_source.readManifest()` directly — that would reintroduce the once-per-tier re-read the
manifest-held-once fix removed.

⛔ **THE DERIVED RESULT IS NOT MEMOISED, AND THAT IS A DECISION.** The expensive half — the read
and the `jsonDecode` — is already held by `_packEntries`; what remains is a sweep of 187 entries
doing three map lookups each. A second memo field would add a second thing to invalidate if
top-up ever appends to the manifest, in exchange for nothing anyone has measured.
`docs/STEP8_POOL_LOADER.md`'s standing rule on this loader is **"measure before optimising"**, and
it is still unmeasured.

⭐ **AND IT OPENS ZERO PACK FILES — the property that makes the guard cheap.** The tier index
reads up to 81 asset files for 6×6-hard; `availableBuckets()` reads the manifest and stops.
**Probing availability by calling `serve` and catching `StateError` would build a full tier index
per probe**; this is why the guard is an API and not a `try`/`catch`.

---

## 6 — Verify by absence

The repo's standing idiom. Each line is greppable against the new method:

- **No `packId`, no `file`, no `fileHash`** — only `tier`, `boxRows`, `boxCols`.
- **No `split`, `substring`, `RegExp`, or `formatPackId`** — nothing decomposes an id (F1, §3).
- **No `_source.readManifest()`** — the manifest is reached only through `_manifestEntries()`.
- **No `readPack`** — this method opens no pack file (§5).
- **No `dart:io`**, unchanged.
- **No second memo field** beyond `_packEntries` (§5).

---

## 7 — Test plan (described here; WRITTEN FIRST in the build, against a throwing skeleton)

`docs/STEP8_POOL_LOADER.md`'s rows 1–8 were written before the loader existed, and the loader was
written to satisfy them. **Same discipline here.** Engine tests run
`dart run --enable-asserts test/<file>.dart` — ⛔ never `dart test` (`CLAUDE.md`'s testing rule).

**Engine, synthetic fixture** (`engine/test/pool_loader_test.dart`) — T1–T8 cover: empty manifest
→ empty map; a single bucket → one key, one tier; multiple tiers under one geometry → one key,
tier set; multiple geometries → multiple keys; an unrecognised-but-well-formed tier → skipped, not
thrown (§4.1); a malformed entry (`tier` not a string, box dims not ints) → `FormatException`
(§4.1); no pack file opened (§5); one manifest read only (§5).

✅ **`MapPackSource` NEEDS NO CHANGE — it already carries both counters these cases assert on.**
`reads` is a `List<String>` of every `readPack` call, and its own doc says it exists "so a test can
assert which packs were opened, and which were NOT" — so *no pack opened* is
`expect(source.reads, isEmpty)`, the negative-containment idiom group 7 already uses. `manifestReads`
is the counter group 9 added, so *one manifest read* copies group 9's assertion directly.
⛔ **Do not add a throwing `readPack` fake for this**; the existing idiom covers it.

⛔ **BUT `manifestJson` CANNOT EXPRESS TWO OF THE EIGHT, AND THE BUILD MUST EXTEND IT FIRST.** Its
signature is `manifestJson(List<(String, String, int)> entries, {GridConfig? config})` — **one
geometry applied to EVERY entry**, with `tier`, `boxRows` and `boxCols` written at fixed types. So
**multiple geometries** needs per-entry geometry, and **the malformed entry** needs a type-override
knob. ⚠️ **The multi-geometry case is the one that matters most** — `availableBuckets()` returns a
Map *keyed by geometry*, so the fixture cannot build its central case today. ⚠️ **And no
malformed-manifest test exists anywhere in this suite**, so that case has no precedent to copy.

⭐ **THE FIXTURE'S OWN RULE GOVERNS HOW TO EXTEND IT.** `packJson`'s header states it outright —
**"AN OPTIONAL PARAMETER, NOT A FORKED BUILDER"** — and `pack_fixture.dart`'s header carries the
reason: **"TWO OF THEM ALREADY DRIFTED: one was written as a plain cyclic Latin square, which left
pg4_validate_test's "clean control" asserting that an INVALID solution PASSED."** That is why
`packJson`'s own corrupt cases are knobs (`solutionOverride`, `omitSolution`) on the one builder
every group uses. **A second `manifestJson` would be that defect one level up.**

**App, real bundle** (`app/test/pool/`, the `pool_loader_bundle_test.dart` idiom under
`TestWidgetsFlutterBinding.ensureInitialized()`):

| # | test | what it guards |
|---|---|---|
| T9 | over the SHIPPED manifest, `availableBuckets()` returns **exactly** the six buckets — `{6×6, 9×9} × {easy, medium, hard}` | the artifact matches the design |
| T10 | ⭐ `beginner` and `expert` are absent for **both** geometries | the two tiers `Difficulty` carries and the pool cannot serve |
| T11 | ⭐ **every `tier` string in the shipped manifest maps to a `Difficulty` name** — read from the manifest DIRECTLY, before the enum conversion | the only test that can see a silent skip (§4.3); T9 cannot |

⚠️ **T9 asserts EXACT SET EQUALITY, not `containsAll`.** A superset assertion would pass if a
seventh bucket appeared, and a seventh bucket is exactly the event the selection screen needs to
know about. ⚠️ **But T9 is blind to a bucket dropped by the skip (§4.3) — that is T11's job**, and
the two are not redundant.

⛔ **T9/T10/T11 pin the shipped artifact and will fail if the pool is ever re-generated with
different coverage — that is correct, not brittle.** A guard whose test does not notice the pool
changing is not a guard.

---

## 8 — How the selection screen consumes it (enough to confirm the API fits; NOT the screen's design)

The screen resolves `availableBuckets()` once and holds the Map. Then:

- **Grid-size options** — both `GridConfig.six()` and `.classic9()` are keys, so both render.
  ⚠️ The screen should read this from the Map rather than hardcoding two options, or it has
  re-declared half of what it just derived.
- **Difficulty chips** — `buckets[config] ?? const <Difficulty>{}`, sorted on `Difficulty.index`.
  ⭐ **This is the line that replaces Splendid's `_difficulties9x9` / `_difficulties6x6`.**
- ⭐ **AND IT RETIRES SPLENDID'S 6×6-EXPERT FIXUP FOR FREE.** `_onGridSizeChanged` demotes a
  selected Expert to Hard when the player switches to 6×6 — a second expression of the same rule.
  Under a derived list Expert is never offered on either geometry, so the fixup has nothing to
  correct. ⛔ **Do not port it.** What the screen DOES still need is to re-validate the current
  selection when the grid size changes, in case a tier available on one geometry is not on the
  other — a real case this API makes visible, even though today's six buckets are symmetric.
- **Play** — enabled only when the current pair is in the Map. Belt-and-braces behind the chip
  list, and cheap.

⛔ **WHAT THIS API DOES NOT DO — stated so the screen does not over-trust it:**

- **It does not make `serve`'s `StateError` unreachable.** Nothing stops a caller passing an
  unlisted pair; the guard is the screen's discipline, not a type-level guarantee. `serve` keeps
  its throw.
- **"Available" means LISTED, not READABLE.** It reflects the manifest. A listed pack whose file
  is missing from the bundle still reports its bucket as available, and fails later at `readPack`
  with `PackNotFoundException`. **Checking readability would mean opening every pack, which is the
  cost §5 exists to avoid.**
- ⚠️ **It is a `Future`, and the screen must decide what it shows before it resolves.** That is
  the screen's design question, not this one — but it is real, and `main_g3_debug.dart` is no
  guide, because it resolves everything before `runApp` and a tap handler cannot. **This API
  de-risks CHOOSING a bucket; it does nothing for the async serve→mount seam, which is the
  screen's hard half.**

---

## 9 — Build steps this design licenses

⛔ **AND NOTHING ELSE.** Its own reviewed commit, gated on `dart analyze` 0 and a green suite.

0. ⭐ **EXTEND `manifestJson` FIRST — per-entry geometry, and a type-override knob** — as OPTIONAL
   PARAMETERS on the existing builder (§7), its own reviewed change ahead of the tests. ⛔ **Without
   it T1–T8 cannot express multiple geometries — the CENTRAL case for a Map keyed by geometry — or
   a malformed entry at all**, so a build that starts at step 1 walks into the wall §7 found.
1. **Tests first**, T1–T8 against a throwing skeleton (the `PoolLoader` idiom).
2. **`PoolLoader.availableBuckets()`** to satisfy them.
3. **T9/T10/T11** in `app/test/pool/`, against the real bundle.

⛔ **NOT licensed:** the selection screen, any change to `serve`, any change to `_buildIndex`, a
string→`Difficulty` helper exported for general use (§4's mapping is private to this method until
a second caller exists), any memoisation of the result (§5), reporting counts (§10 item 1), and
**a second manifest builder** — step 0 extends the one that exists (§7).

---

## 10 — Open

1. ⏸ **Whether `availableBuckets()` should also report COUNTS** (`{bucket → records}`) — the
   manifest's `count` field makes it nearly free. **Nothing needs it today**; a "3,981 puzzles
   left" surface would. Deliberately out, so the return type stays the smallest thing that answers
   the guard's question.
2. ⏸ **Where the loader lives, and therefore who calls this** — `GAME_SCREEN_DESIGN.md` §10 item
   2, still open and still unmeasured. **This design does not settle it**, and does not need to:
   the API is correct whether the loader is per-tap or long-lived.
3. ⏸ **The manifest's format-version fields are unread.** `manifestFormatVersion` /
   `minPackFormatVersion` / `maxPackFormatVersion` exist and `PoolLoader` ignores them. A
   "this pool is newer than this app" check belongs with the top-up rung
   (`docs/STEP8_POOL_LOADER.md` Component 2) and needs a product answer for what a too-new pool
   should do. §4.4 — the tier skip is the narrow local decision; this is the general mechanism,
   deliberately not built here.
