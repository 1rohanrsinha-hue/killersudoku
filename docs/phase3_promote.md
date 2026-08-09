# phase3_promote.md — promoting the pool into the app

**Phase 3 wires the built, validated pool into the shipping app.** It is the last gate before the
UI (Phase 4): `generate [done] → validate/PG4 [done] → calibrate T [done] → promote to app/ [this
phase] → ship`. The engine and pool are finished; nothing about their correctness is reopened here.
Phase 3 is assembly against seams the loader was deliberately built to expose — plus three
decisions that are design, not wiring, recorded below so they are settled before code.

Read alongside `CLAUDE.md` (state, invariants, discipline — **it wins on any conflict**),
`docs/STEP8_POOL_LOADER.md` (the loader + SeenStateStore this phase wires up), and
`docs/PG1_PACK_FORMAT.md` (the id scheme and manifest/pack format the loader consumes).

⚠️ **This is a design doc, not a scored prediction.** Unlike PG4 and T, Phase 3 has no
measured/locked bars — it is build work, not measurement. It follows the recon-then-design
discipline (a read-only recon preceded it, same as T and PG1), but its deliverable is a settled
plan Code builds against, not a falsifiable score.

---

## What Phase 3 delivers

Five pieces, in rough dependency order:

1. **Promote the pool into `app/assets/`** — the packs and manifest become bundled, committed
   assets.
2. **Write the first real `PackSource`** — an asset-bundle-backed implementation of the loader's
   injection seam (today the only implementation anywhere is the test's `MapPackSource`; there is
   **no stub** to swap).
3. **Stand up a durable `SeenStateStore`** — replacing the in-memory implementation with one that
   persists locally (cloud sync is Phase 4 — see "The sequencing decision").
4. **Reserve-pack storage + the top-up seam** — the bundled reserve packs and how a future top-up
   promotes them.
5. **One doc/code reconciliation** — the manifest is described as held eagerly but re-read per
   tier; fix in passing.

None of these touch the engine's correctness or the pool's contents. The pool is frozen; Phase 3
is about *reaching* it from the app.

---

## Decision 1 — bundle scope: ALL 388 packs, manifest lists 187

**Ship all 388 packs (~24 MB) in `app/assets/`, but keep the manifest listing only the 187 that
serve.** The 201 reserve packs ride along on-device, dormant.

**Why all 388, not listed-only.** The Model Y appendable format (PG1) was built so a top-up does
not require regenerating. Bundling listed-only quietly re-couples top-up to an app release — to add
reserve packs later you would ship a new build, discarding half of what the format bought. Bundling
all 388 means a top-up is a **manifest revision**: the reserve packs are already on the device, and
"topping up" is listing more of what is already there. The reserve is also the buffer against a
tier draining faster than the uniform 4,000-per-bucket v1 default predicts — and there is no play
data yet, so that risk is real. The cost is ~15 MB of dormant packs; 24 MB total is an ordinary app
size.

⚠️ **THE BUNDLE AND THE MANIFEST DELIBERATELY DISAGREE, AND THAT IS THE TOP-UP MECHANISM — DO NOT
"FIX" IT.** 388 files present in the bundle; 187 listed in the manifest. The loader serves only what
the manifest lists (`unlisted = reserve`, "the manifest is the pool" — PG1). So the reserve packs
sit inert until a future manifest revision starts listing them. A future reader who trims the bundle
to match the manifest would destroy the on-device top-up path. The mismatch is intentional and must
be documented at the asset declaration itself.

*(If app size ever becomes a hard constraint — install friction, a size-sensitive market — the
fallback is listed-only, accepting that early top-ups ride app releases. Absent that constraint,
all 388.)*

---

## Decision 2 — provenance: commit the packs AND the regeneration params

**Promotion commits two things: the ~24 MB of pack assets, and a small tracked provenance file
recording the parameters that produced this pool.**

**Why this matters.** The recon found provenance is worse than "backed up to SSD": the packs *and*
the shard envelopes that would regenerate them (the `SHARD` files under `pool/out/runs/`) are
**both gitignored**, so from a fresh clone neither the pool nor the means to reproduce it exists.
The working tree plus the SSD are the only copies.

- **Committing the packs** fixes recoverability of the pool *as shipped* — the artifact is now in
  git. The `.gitignore` already anticipates this: it names the promotion as "its own reviewed act."
- **Committing the params** fixes reproducibility — the ability to regenerate or extend the pool
  (a generator fix, a tier recut, a format bump). The params are tiny (arm bases, k-ranges, STRIDE,
  attempts, givens N, and `--dig-node-budget=100000`) — a few KB of metadata, **not** the 2.6 GB of
  shard intermediates, which stay gitignored. This closes the provenance gap CLAUDE.md has carried
  as "skipped" — it fits the project's standing discipline of keeping the reasoning recoverable.

⚠️ **What is NOT committed:** the `pool/out/runs/` shard intermediates (2.6 GB of
`candidates_*.jsonl` / `verdicts_*.jsonl` / `grades_*.jsonl`, logs, tune data). Only the packs, the
manifest, and the params metadata. The params file is the recoverability key; the intermediates are
disposable.

---

## Decision 3 — the durable SeenStateStore's forced shape

The `SeenStateStore` interface is **synchronous** (`DateTime? lastServedAt(String id)` /
`void stamp(String id, DateTime at)`), and every durable backend in the house
(`shared_preferences`, as Splendid uses throughout) is **async**. That mismatch forces the
implementation's shape — it is not a free choice:

- **Load-all-into-memory at construction, write-behind on stamp.** `lastServedAt` cannot await, so
  the durable store must hold the whole seen-map in memory and answer synchronously from it. The
  async `load()` / `init()` lives on the concrete class, **outside** the interface, called by
  whoever constructs the store before the loader uses it. `stamp` updates the in-memory map and
  schedules a background persist (fire-and-forget — the interface returns `void`, so there is no
  await-a-flush and no way to surface a write failure through it).
- **This is exactly Splendid's repository pattern** (`game_state_repository`, `stats_repository`,
  etc. all load a `Future` at startup then answer synchronously). Phase 3 follows it; nothing novel.
- **Bounded, append-only.** `stamp` is the sole mutator — no delete/clear anywhere. The seen-map is
  bounded by pool size (≤ 25,940 entries across all six listed buckets), so it grows but never
  unbounded; no pruning is needed.

⚠️ **The interface property below still holds and is why nothing needs undoing; the "seen-state
syncs with the account" plan does NOT — see CLAUDE.md decision 6.**

**Cloud sync fits the interface signatures unchanged — the sync logic lives entirely in the
concrete class.** Because v1-accounts is firm, seen-state syncs with the account so it follows a
user across devices. The merge policy is **max-wins on timestamp**: for any id, the later
`lastServedAt` wins (a puzzle seen on either device is seen). This needs no interface change —
`lastServedAt`/`stamp` never learn about sync; the concrete store merges a remote snapshot into its
in-memory map on load and on account events, and pushes local stamps up write-behind.

⚠️ **Two properties to hold in the design, both benign but worth stating:**

- **No arrival hook.** Nothing lets a synced store notify the loader that remote state landed
  mid-session. This is benign because `_select` re-reads the store on every serve, so a store
  mutated underneath is picked up on the next serve — but there is no way to *force* a refresh, and
  no notifier. v1 lives with it; if "another device's progress should reflect instantly" is ever
  wanted, that is a later interface addition, not a Phase 3 need.
- **The clock is the caller's.** `PoolLoader.serve` takes `DateTime now` as a parameter; the store
  never calls `DateTime.now()`. LRS correctness needs only comparable timestamps. Cross-device skew
  is the caller's concern, and max-wins tolerates it (a puzzle seen is seen regardless of which
  device's clock stamped it).

---

## The PackSource implementation — what the real one adds

The interface is clean (`Future<String> readManifest()` / `Future<String> readPack(String file)`,
`String`/`Future<String>` only, no `dart:io`, no Flutter type leak — `engine/lib` stays pure Dart).
The real implementation lives in `app/` (which may depend on Flutter), not in `engine/lib`. It adds
what `MapPackSource` does not:

- **A path→asset-key mapping.** Manifest `file` values are `packs/6x6-hard-s….json` — relative,
  forward-slash, rooted at `pool/out`. The real source rebases them onto the chosen asset root
  (`assets/pool/` + `file`) and calls `rootBundle.loadString`. The loader passes `file` through
  verbatim and has no notion of a root, so the rebasing is entirely the source's job.
- **An error contract.** A missing asset throws a Flutter error raw; the loader does not catch. The
  source should surface a clear, typed failure for a missing pack so a bundling mistake fails
  loudly rather than as an opaque Flutter exception. (A missing *asset* at runtime is a build error,
  not a user-facing case — it means promotion mis-declared the assets.)

⚠️ **Main-isolate parse cost, noted not solved.** `jsonDecode` of packs runs on the main isolate,
and reads are sequential (one `await readPack` per manifest entry in the index-build loop).
Worst-case whole-session cost if a player touches all six buckets is ~9 MB parsed across 187 reads
— which is fine for v1 and does **not** need an isolate or precomputed index (the id-index recon
resolved this: linear scan of 187 manifest entries is cheap). Recorded so a future perf pass knows
the cost was measured and accepted, not overlooked.

---

## The manifest reconciliation (fix in passing)

`STEP8_POOL_LOADER.md` Component 3 says "Manifest — EAGER," but the loader re-reads and re-parses
the manifest once per tier index built (up to 6 times per instance). Benign — the manifest is 43 KB
— but it is a doc-vs-code divergence, the exact stale-claim-elsewhere defect class the project
watches for. Phase 3 holds the parsed manifest once at construction and updates the doc to match, so
the doc and code agree.

---

## What feeds Phase 4 (recorded now, since the recon surfaced it)

The Splendid account facts the recon read for Phase 3's sync story also feed the Phase 4 shell
port, so they are captured here rather than re-read later:

- **Splendid is NOT namespaced.** It writes to a top-level `users/{uid}` Firestore collection with
  no app identity in the doc (`{firstName, lastName, email, region}`), and its rules match only
  `users/{uid}`. So Killer **must** write under its own namespace (an app-segmented path or
  subcollection) to avoid collision under the shared Firebase project, and needs its own
  `firestore.rules` match block (everything is default-deny today). This confirms the already-chosen
  Option A (shared identity, per-app profiles) is *necessary*, not just preferred.
- **Splendid creates profiles at sign-up, best-effort, with a lazy recovery path.** So "a Splendid
  account exists" ≈ "an Auth UID exists," but a `users/{uid}` doc is **not** guaranteed (three
  documented paths produce a UID with no doc). The doc carries no app identity, so its presence
  cannot distinguish "has played Splendid" from "has any account." The differentiator for
  "is a Killer user" is therefore the presence of the **Killer** per-app profile — exactly Option
  A's design. Phase 4's auth port keys on that, not on Splendid-doc presence.

These are context for Phase 4, not Phase 3 work items — but the seen-state sync (Phase 3) and the
account namespace (Phase 4) must agree on where Killer's per-user data lives, so the namespace
decision is effectively made here: **Killer's seen-state and profile live under a Killer-owned path,
never the top-level `users/{uid}` Splendid assumes.**

---

## Build order (each its own reviewed commit, gated, no `project.pbxproj`)

1. ✅ **DONE (`e628b2e`) — Promote the assets.** 388 packs + manifest copied into `app/assets/pool/`
   (`packs/` subdirectory preserved, byte-identical to `pool/out/`), declared in `app/pubspec.yaml`,
   committed with `docs/POOL_PROVENANCE.md`. The "reviewed act" the `.gitignore` names.
   ⚠️ **ONE CLAUSE HERE WAS WRONG AND IS CORRECTED RATHER THAN QUIETLY DROPPED: it read
   "(directory-form entry)", SINGULAR.** Flutter's directory-form entry is **NON-RECURSIVE**, so
   **TWO** are required — `assets/pool/` *and* `assets/pool/packs/`. One line ships the manifest and
   **zero** packs, silently at build time. Caught in step 1's recon, before anything was copied.
2. ✅ **DONE (`73ddcae`) — The real PackSource.** `AssetPackSource`
   (`app/lib/pool/asset_pack_source.dart`): injectable `AssetBundle` defaulting to `rootBundle`,
   literal `'assets/pool/' + file` rebase, typed `PackNotFoundException`. 7 tests — fake-bundle for
   rebase and error contract, plus **one real-bundle test that converts the two-entry pubspec claim
   above from argued to checked.**
   ⚠️ **THIS STEP READ "Wire `PoolLoader` to it" AND THAT WAS NOT DONE — DELIBERATELY, NOT MISSED.**
   There is no consumer: `PoolLoader` is constructed only in `engine/test`, and `main.dart`'s engine
   reference is the documented throwaway. Wiring it would build ahead of its consumer — the same
   argument that put cloud sync in Phase 4 — and it needs step 3's durable store first. **The wiring
   lands in Phase 4, with the screen that serves a puzzle.** *(Original clause preserved above so the
   change of plan is on the record rather than invisible.)*
   ⚠️ **"Tests against a real (small) bundled fixture" also did not happen as written** — no separate
   fixture was bundled. The tests run against a fake bundle plus **the real shipped pool**, which is
   strictly better: a fixture would have proven the class works against a fixture.
3. ✅ **DONE (`507ef34`) — The durable SeenStateStore.** `PrefsSeenStateStore`
   (`app/lib/pool/seen_state_store_prefs.dart`): load-at-construction via an async `load()`
   factory outside the interface, sync `lastServedAt` off the resident map, debounced
   write-behind with an off-interface `flush()`, epoch-millis-UTC blob under a device-global
   `killer_seen_state` key. 12 tests. **Nothing is injected** — `load()` calls
   `SharedPreferences.getInstance()` internally and tests drive it with `setMockInitialValues`,
   matching Splendid, which injects nothing across 14 call sites.
   ⚠️ **This step carried the project's FIRST pubspec/plugin change**, so the pubspec →
   iOS-build → `Podfile.lock`-in-the-same-commit rule bound for real and passed.
4. ⚠️ **SUPERSEDED — cloud sync was REMOVED FROM SCOPE by CLAUDE.md decision 6 (2026-08-10). This
   step is historical, not outstanding work.** The original text is kept below as the record of the
   plan it replaced.
   ⛔ **PHASE 4, NOT PHASE 3 — cloud sync on the durable store** — max-wins merge, account-event
   hooks, write-behind push. Tests for merge semantics (two snapshots, later-wins). **It lands with
   the auth port**, and is listed here because it is the next rung on this store and the build order
   is where a reader will look for it. See "The sequencing decision."
5. **The manifest-held-once fix** + doc reconciliation.

Steps 3 and 4 are the ones with genuine design in them (the forced shape, the merge policy); 1, 2,
and 5 are assembly. **Step 4 depends on the account system existing, and that dependency is now
SETTLED rather than open: it is a Phase 4 item.** Phase 3 ships build-order steps 1–3 + 5 — pool
reachable, seen-state locally durable — and sync layers on in Phase 4 alongside the auth port.

---

## The sequencing decision

⛔ **THIS DECISION IS SUPERSEDED. CLAUDE.md decision 6 (2026-08-10) removes cloud sync from scope
entirely — it is not a Phase 4 item, it is not happening.** What follows is the reasoning as it
stood; the rationale for why deferral was free is also the reason removal costs nothing.

⭐ **DECIDED (Rohan's call, recorded): CLOUD SYNC IS A PHASE 4 ITEM.** Step 4 lands **alongside the
auth port**, when the account system it syncs to exists. ⛔ **Phase 3 ships pool-reachable +
LOCAL-DURABLE seen-state — build-order steps 1–3 + 5.**

**The rationale is kept, because it is what makes the deferral free rather than merely convenient:**

- **Step 3's durable store is a STRICT SUBSET of step 4's synced store.** The interface takes the
  synced implementation unchanged (see Decision 3), so layering sync on later is **not rework** —
  nothing built in step 3 is unbuilt or rewritten by step 4.
- **Sync has no account to sync TO until Phase 4.** The account seam does not exist until the auth
  port lands, so building sync in Phase 3 would build it ahead of its consumer.

**What "Phase 3 done" therefore means: the pool is reachable from the app, and seen-state survives
a restart on-device.** Cross-device continuity is Phase 4's, with the account system — and the
namespace both halves must agree on is already settled above: **Killer's per-user data lives under a
Killer-owned path, never the top-level `users/{uid}` Splendid assumes.**
