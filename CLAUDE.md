# CLAUDE.md — Killer Sudoku App

Project context for Claude Code. This file is auto-loaded each session. It defines what we are building, the scope boundary, conventions, and the correctness invariants. Read it fully before scaffolding or writing code.

This is a **brand-new, SEPARATE app** from Splendid Sudoku (classic Sudoku, shipped separately under the same publisher). Splendid is DONE and must **NOT** be reopened, referenced as live state, or treated as a dependency. Killer reuses code from Splendid by **copy-adapt into this repo** — never by a shared package that Splendid depends on. See "Reuse policy" below.

---

## What this is

A cross-platform **Killer Sudoku** game for **iOS and Android**, free-to-play and **ad-supported**, with an optional one-time **"Remove Ads"** in-app purchase. Built from Amit's spec sheet (`Killer_Sudoku_App.docx`). The deliverable is two shipped apps (App Store + Google Play).

**Build stack:** Flutter (single codebase, both stores). State serializes cleanly — including cage definitions alongside grid state — for auto-save now and cloud sync later.

**Scope is Part 1 (MVP) only.** Everything in Part 2 of the spec is explicitly out of scope — see the bottom of this file. Do not build Part 2 features unless told to. If a request seems to pull in Part 2 work, flag it and confirm before proceeding.

**Repo structure** (mirrors Splendid's container layout): a single git repo at `sudoku-killer/` containing:
- `engine/` — pure-Dart package (the Killer engine: solver, generator, cage logic, combination helper). No Flutter. Built and tested headless FIRST.
- `app/` — the Flutter app, depends on the engine via `engine: path: ../engine`.
- `docs/` — design notes and (later) shipped-work history.

Bundle IDs: Android `com.sarus.killer_app`, iOS `com.sarus.killerApp`. Same `com.sarus` org namespace as Splendid.

---

## The single most important correctness rule

**Every generated puzzle, in either grid size, must have exactly ONE unique solution.** Non-negotiable. This is the thing the app is judged correct or broken on.

**The uniqueness check MUST be Killer-aware** — it must apply cage-sum and no-repeat-within-cage constraints, not just classic Sudoku row/column/box rules. **A classic Sudoku solver produces FALSE results here** and must never be used for uniqueness verification. When reviewing the uniqueness checker, **verify by absence** that it never delegates to a classic (non-cage) propagator. The generator must confirm exactly one solution before serving any puzzle; reject and regenerate on failure.

---

## Killer-specific correctness invariants (canonical — these are what make it Killer, not classic)

These are load-bearing. A violation of any of them compiles cleanly, passes a shallow test, and ships broken. Treat them as the correctness spine.

1. **Uniqueness AND grading stand on the SAME Killer-aware solver.** One instrumented solver serves both jobs: uniqueness = branch-and-count (short-circuit at 2 solutions); grading = pure-logic, no branching, record the hardest technique fired. Build the solver first; both wrap it. See `docs/SOLVER_DESIGN.md`.

2. **Combinations are COMPUTED, never hardcoded.** The combination helper (and the solver's cage layer) must derive the possible digit set from cage **size + sum + eliminated candidates** at runtime. Hardcoded combination tables break on 6×6 and on any future variant, and are a spec red line. When reviewing, verify no lookup table of "sum → digits" exists.

3. **Difficulty is technique-based, never clue count.** Grade by running the pure-logic technique solver and recording the **hardest technique required**; that determines the tier. Not clue count, not cage-size distribution, not randomness. (Clue-count proxies are a known Splendid deviation — do NOT carry that pattern over as the primary grader here; Killer's whole difficulty story is the technique ladder.)

4. **The engine is grid-size PARAMETERIZED, never hardcoded to 9×9.** Region sum is 45 (9×9) or 21 (6×6); boxes are 3×3 (9×9) or 2×3 (6×6). Cage logic, the Rule of 45, combination math, and conflict detection all read geometry from a config, never a literal. 6×6 implements Beginner→Hard only (never Expert); 9×9 implements all five tiers.

5. **Cage definitions serialize alongside grid state.** Auto-save/resume must restore cages, not just cell values — a Killer save without its cages is meaningless. Architect the serialization so cages ride with the board from day one (this also unblocks Daily Challenge / seeded puzzles / shared puzzles later).

6. **Generation is seeded/deterministic-capable from day one.** The generator must support a seed so a specific puzzle reproduces exactly — needed for bug repro now, Daily Challenge later. Not retrofittable cheaply; build it in.

7. **Cage rendering is a polygon-PERIMETER problem, not per-cell borders.** A naive per-cell border approach doubles internal lines and misaligns corners. Prototype this EARLY, on the smallest target screen, with a 5-cell cage that spans boxes. Reserve layout space for cage-sum labels from the start — retrofitting them around digits and pencil marks produces cramped, illegible grids.

8. **Generation is expensive — pre-cache off the main thread.** Killer generation (partition → uniqueness-check → re-partition on failure → grade) is significantly more costly than classic hole-digging. The player must never see a spinner on "New Game." Pre-generate a pool per size/difficulty on a background isolate. This architecture is load-bearing from day one (it transfers from Splendid, which already hit a generation-perf wall).

---

## Reuse policy (Splendid → Killer)

Killer reuses ~70–80% of Splendid's engine substrate and app shell, but **by copy-adapt into THIS repo, never by a shared package Splendid depends on.** Reopening a launching app to extract a shared core is a risk we explicitly declined. If both apps later prove to share ongoing churn, extract a shared core THEN — after both ship.

Three distinct copy mechanisms, each reviewed differently:

- **Copy-and-generalize** (solver substrate: singles/pairs/chains, candidate model, unit iteration). Comes over, then edited to add the **cage as a fourth unit type** alongside row/col/box. Watch for techniques that hardcoded exactly three units instead of iterating a unit list — those need real restructuring, not a mechanical add.
- **Copy-as-scaffold, gut the internals** (uniqueness checker, generator). The search *skeleton* transfers (propagate → branch on min-candidate → recurse → count, short-circuit at 2); the propagation *inside* it is replaced with the Killer-aware core. **DANGER:** a copied uniqueness checker that still calls classic propagation looks done and ships false results. Verify by absence.
- **Copy-clean** (app shell: ad seam, auth, persistence, settings, stats, board-render scaffolding). Namespace/entity edits only. This is UI-layer and comes LAST, after the engine.

Build order: (1) scaffold [done]. (2) THIS CLAUDE.md. (3) solver design on paper → `docs/SOLVER_DESIGN.md`. (4) engine build: Killer-aware solver → cage generator → difficulty grader → combination helper (all headless, tested). (5) cage-render prototype. (6) port the app shell, wire the engine in.

A transfer **manifest** (file-by-file: copy / write-fresh / verify-by-absence, keyed to Splendid's actual engine layout) is produced in the planning session before any copying, and each copied file lands as its own reviewed commit.

---

## Working discipline (load-bearing — read before touching anything)

Inherited from Splendid's operating discipline, which ran that project clean. These are how every session operates — not defaults, not negotiable.

### Two-session split (never merged)

Two Claude sessions run this project and are never merged. A **PLANNING session (chat)** plans work, reviews diffs, writes Claude Code prompts, and approves. A **CLAUDE CODE session** executes file changes only. Code grounds in the real files and proposes a plan before writing any code, and waits for explicit approval — it does not start coding on its own. Rohan runs all flutter / dart / analyze / test / emulator / build commands himself in his terminal; Code never runs `flutter run` or `dart run`.

### Git

- **`git add` with explicit named paths only. NEVER `git add -A` and NEVER `git add .`**
- **One git operation at a time, each individually approved.** Never blanket-approve ("yes, don't ask again"). Rohan always picks the specific option, never a wildcard.
- **Verify staging with `git status --short`** before committing.
- **`app/ios/Runner.xcodeproj/project.pbxproj` stays permanently UNSTAGED.** It carries local-only signing-team and deployment-target changes. Real and necessary, but never staged and never committed.
- **Push to `origin` at the end of each clean feature.**

### Before every commit

- **`flutter analyze` must be at 0** (and `dart analyze` for the engine package) — real output, actually run and read, never assumed.
- **Run the test suite** when touching anything it covers. For the engine, run the whole suite when the solver, generator, or cage logic is touched. For the app, run `flutter test` when persistence/serialization is touched.
- **NEVER run `dart format`.** It reflows committed short-style code into tall-style and churns whole files. Hand-indent instead.
- **⚠️ A PUBSPEC CHANGE IS NOT COMPLETE UNTIL AN iOS BUILD HAS RUN.** `app/ios/Podfile.lock` is generated by `pod install`, which only runs during an **iOS** build — so a dependency commit gated only on `analyze` / `test` / `build apk` (all Android and Dart) leaves it silently stale and nothing catches it. **Touch `pubspec.yaml` → run an iOS build → commit the resulting `Podfile.lock` in the SAME commit.** (This bit Splendid for two days; do not repeat it.)

### Device verification

- **iOS: simulator for debug builds.** Physical-device *debug* builds crash on the iOS 26 JIT bug (a Flutter/Dart-VM tooling bug, not our code). **Profile mode for on-device testing** — release is AOT and shares the profile code path.
- **Android must be TESTED, not assumed.** A feature working on the iOS simulator says nothing about Android. Run it on a real Android emulator/device. Splendid surfaced three Android-only bugs on its first real Android run, all latent for months.
  - **Enforced edge-to-edge:** Flutter's default `targetSdk` is 36, and API 35+ force-enables edge-to-edge (draws behind system bars). Anything touching the system bars must be verified on an **API 35+ device/emulator** — a below-enforcement-line device (API ≤34) structurally cannot see that class of regression.
  - **Fullscreen ads fire the Android lifecycle mid-ad:** rewarded/interstitial ads present in `google_mobile_ads`' own Android Activity, so the Flutter activity goes `paused` and `didChangeAppLifecycleState` fires mid-ad (Android only; iOS stays `resumed`). Any lifecycle handler reacting to `paused` (anti-cheat pause, autosave-on-background) must distinguish "an ad is up" from "the player left."

### Documentation

- **CLAUDE.md is updated as its own paired `docs(claude):` commit AFTER each code commit.** Code commit first, doc commit second.
- **Status markers stay honest.** Simulator-verified is not device-verified; logic-reviewed is not verified; a green build is not a working app; a green `flutter analyze` is not evidence the app links (only `flutter test`, which imports `main.dart`, links the plugins). If something was not actually run, say so.
- **Symbol-based references, NO line numbers** — line numbers rot. Cite the symbol and let grep resolve it.
- **If a constraint matters, it goes in CLAUDE.md — not only in a session handoff.** Handoffs are ephemeral; this file is what survives. At the end of a session, anything that would change what the next session DOES belongs here.

  ⚠️ **THE FAILURE MODE IS UNREACHABILITY, NOT WRONGNESS — and it is demonstrated, not hypothetical.** Session handoffs are written to the **session scratchpad** (`/private/tmp/claude-501/<project>/<session-id>/scratchpad/`), which is **per-session, OUTSIDE the repo, and not discoverable from a later session.** Recovering the S-c3 handoff at the start of the pre-generation session required searching the filesystem across sibling session directories to find it, and it would have been simply gone had that directory been cleared. **What that nearly cost:** the S-c3b per-node **ABLATION** — three sources, two removable, share of the ~2× unmeasured — existed **ONLY in that handoff and in no committed file.** A session that failed to find it would have silently dropped it or re-derived it from scratch. It is now in the OWED list where it belongs.

  **THE RULE, SHARPENED: the handoff is a POINTER into CLAUDE.md, never the only copy of anything.** Writing a handoff is not a substitute for the `docs(claude):` commit — if a fact is worth handing off, it is worth committing first, and **the handoff should be re-derivable from the repo alone.**
- **COUNTED-PHRASE SWEEP before committing a docs edit that adds to a counted block.** A header like "two corrections", "four seams" or "three decisions" is a claim about the list beneath it, and adding an item silently falsifies it. This actually happened in Commit S-c1a: a third bullet was added to `SOLVER_DESIGN.md` §4.1's *"AS BUILT (Commits H and R2) — **two** corrections"* block, and the header was caught only because that one chunk got a second look the other fourteen did not.

  ```
  grep -rnoiE '\b(two|three|four|five|six|seven|eight|nine|ten) (corrections|seams|decisions|gates|reasons|consequences|axes|resolutions|mechanisms|options|layers|tiers|rungs|steps|halves|places|sites|constraints|assertions|tests|checks|hypotheses|sets|clauses)\b' CLAUDE.md docs engine/lib engine/test
  ```

  ⚠️ **It is a CLAIMS-SURFACING HEURISTIC with a MANUAL verdict, and it is NOT, and will not be, complete.** A clean run means *"nothing single-line and covered was caught"*, never *"every counted claim is correct"*. Known blind spots, all verified live and deliberately NOT patched by widening: line-WRAPPED phrases (grep is line-based), ADJECTIVE INSERTION (`three copy mechanisms`), nouns not in the list (`forks`, `sources`), and STALE STATUS CLAIMS IN PROSE (no counted noun at all — the widest surface). **DO NOT keep widening the grep** — that treats a heuristic as if it converged on completeness. **The real defect class is "an edit locally correct while a claim ELSEWHERE goes stale", and the only reliable control is re-reading what the edit is a claim ABOUT.** New counted headers are verified BY HAND, not by adding nouns. Full audit history (the S-c2b widening, the 16-header audit, the blind-spot demonstrations) is in `docs/engine_history.md`.

---

## Engine build status (pure-Dart package in `killer_engine/`)

**Steps 1–6 of 8 complete and correct; step 7 (the pool pipeline) is DONE through PG3 — THE POOL IS BUILT; and ⭐ STEP 8 (THE POOL LOADER) NOW HAS REAL CONTENT — `PoolLoader` + `SeenStateStore`, headless and tested 12/12 (`fd0d2cb`), design in `docs/STEP8_POOL_LOADER.md`. PG4 (format validation) REMAINS THE OPEN VALIDATION FRONT** — step 8 landing does not close it, and the two fronts are independent. ⛔ **NOTHING IS PROMOTED TO `app/`: the loader is built but not wired to real packs, which is Phase 3 and T-GATED.** All code is headless pure Dart, unit-tested, no Flutter. Package is `killer_engine`; `engine/README.md` and `engine/CHANGELOG.md` are still boilerplate (OWED). Step numbering is `docs/TRANSFER_MANIFEST.md`'s 8-step build sequence; `docs/SOLVER_DESIGN.md` is the paper design for steps 3–6.

⚠️ **The full derivation of everything below — the S-a…S-c3 characterization series, PG0, the CP-SAT spike, the Hard-yield run, and every superseded framing along the way — lives in `docs/engine_history.md`.** This section carries CURRENT STATE and the live constraints only. When a line here says "see history", that is where.

### What is built and works (steps 1–6)

1. **`GridConfig`** — immutable geometry, parameterized 6×6/9×9, with region enumeration (`cellsInRow/Col/Box`, `rows/cols/boxes`, flat `regions()`) for the Rule of 45. — `0e248a7`
2. **`Board` + `Cage` + `KillerPuzzle` + serialization** — `Board` is classic row/col/box only (`peersOf` deliberately cage-free); `KillerPuzzle` carries cages + board + nullable solution with `cageOf`/`coversAllCells`/`isCompletePartition`; versioned JSON. **Only `KillerPuzzle` serializes — a cageless save is not expressible** (invariant #5 by the type system). Deserialization validates via `FormatException`, never asserts. — `c0fdddf`, `86acee5`
3. **Unit abstraction + candidate core** — `Unit`/`UnitKind` (row/col/box/cage), `KillerPuzzle.allUnits`/`unitsOf`/`unitPeersOf` (the Killer-aware peer set; `Board.peersOf` is the classic one, names kept distinct on purpose). `CandidateGrid` is the propagation core: `Set<int>` per cell, `place`/`eliminate` walking `unitPeersOf` so all four unit kinds propagate. — `1c2c61c`, `e16d249`
4. **Killer-aware uniqueness (the keystone)** — `CageSumRule` (exact at cage completion + sound interval pruning over the availability-narrowed digit set). `KillerSolver.countSolutions` is branch-and-count over a `Board`, mutate-in-place with undo, short-circuiting at a second solution, returning a sealed `SolutionCount` verdict under a node budget. Its `_isLegalPlacement` applies BOTH no-repeat (via `unitPeersOf`, all four kinds) AND cage sums (invariant #1). Deliberately does NOT use `CandidateGrid`. — `c91bb61`, `0b9b0ed`
5. **Inherited technique rungs, rewired to the unit list.** Rung 2: `NakedSingle`, `HiddenSingle`. Rung 4: `NakedPair`, `HiddenPair`, `PointingPair`. Splendid's three inline sweeps per technique are gone. — `a1f06a6`, `926b38e`
6. **Fresh Killer rungs + the grader.** Rung 1 `CageCombinations` (digit-sets COMPUTED, no `sum→digits` table, no memo — invariant #2) + `CageMaskElimination`. Rungs 3 & 5 `RegionSum` (Rule of 45) wrapped by `RuleOf45SingleRegion` and `RuleOf45MultiRegion` (k≤3). `Grader` composes rungs 1–5 cheapest-first to a fixpoint, tracking hardest-rung-fired as a RUNNING MAX; returns `Solved(hardestRung, board) | Stalled | Contradiction`. `TierTable` maps rung→`Difficulty` as DATA (6×6 Expert cap is one entry); difficulty = hardest technique REQUIRED (invariant #3). — `fe6afd4`, `73ae345`, `f4c8604`, `b821dfb`, `64561a3`

✅ **The cage-as-fourth-unit claim is DEMONSTRATED both ways** (Commit I `HiddenSingle must NOT fire on a partial cage`; Commit J's naked pair firing through a box-crossing L-cage), each with controls proving the technique still fires on complete units. ✅ **The engine is not inert (Commit L):** rung 1 narrows cage cells from sums alone on an empty board, seeding everything above it.

**The rung ladder → tier (shipped `TierTable._byRung`):** rung 1 combination-math → Beginner (0–1); rung 2 singles → Easy (2); rung 3 Rule-of-45 single-region → Medium (3–4); rung 4 pairs/triples + cage-line → Medium/Hard; rung 5 multi-region innies/outies → Hard (5); rung 6 chains → Expert (unbuilt). **6×6 clamps rungs 5–6 → Hard** (one table entry). `TierTable.rungsFor` inverts `tierFor` over rungs 0–6 (never reads `_byRung` values directly, so the 6×6 clamp is not re-implemented). Machine-verified: 9×9 Hard `{5}`/Expert `{6}`; 6×6 Hard `{5,6}`/Expert `{}`.

### What the engine can and cannot generate

- **6×6: Easy/Medium/Hard generate at usable speed**, unique by verification, graded to tier. ✅ **AND 6×6 EASY IS CONFIRMED BUILDABLE GIVENS-FREE AT RATE** — 27.1% of uniques at 21.7 candidates per keeper, so all three 6×6 tiers build from one no-givens draw (`spike/results/six_by_six_easy.md`). **Beginner does NOT** — unreachable givens-free, pinned by a documented-gap test in `killer_generator_test.dart` (`Beginner is unreachable givens-free`). ⚠️ **IT DOES NOT FLIP IN v1 — v1 SHIPS NO BEGINNER (decided).** Its trigger was never "when the givens decision lands": that decision HAS landed (9×9 Easy at N=12) and the test did **not** flip, because givens do not reach Beginner at any N. Post-v1 the trigger would be a `TierTable._byRung` recalibration.
- **9×9: generates CORRECTLY but too slowly to serve ON DEVICE** — a single givens-free `countSolutions` runs 4–22 s (the branching search, not uniqueness exhaustion). This is ACCEPTABLE because generation moved offline (pre-generation decision). The `perf smoke (9x9 generation)` group stays committed SKIPPED; its un-skip trigger is **on-device generation being revived as a feature** — a product decision. Do not un-skip to "check whether things got faster"; nothing on the PG front touches the solver.
- **9×9 Expert cannot be generated** — needs rung 6 (unbuilt). Fails fast by name.
- **No pool AT RUNTIME, no isolate.** Every call generates synchronously. ⚠️ **Precision, since PG3: a BUILT pool now exists — but as an OFFLINE, GITIGNORED artifact under `pool/out/`, never as a runtime pool inside the engine.** **Nothing has been promoted to `app/`.** Under the pre-generation decision step 8 SHRANK: it loads an asset pack and tracks seen state; it does NOT orchestrate background generation. Invariant #8's INTENT (never a spinner on New Game) stands; offline pre-generation satisfies it more completely than an isolate would.

⭐ **STEP 8 EXISTS AS OF `fd0d2cb` — and the precision above is now split in two, because the halves diverged.** `engine/lib/src/pool_loader.dart` + `seen_state_store.dart` are built and tested (12/12, tests written FIRST against a throwing skeleton). ⛔ **BUT NOTHING IN `engine/` LOADS THE BUILT POOL, AND THAT IS STILL TRUE:** the loader reads packs only through an INJECTED `PackSource`, and the only implementation that exists is the tests' in-memory map. **`pool/out/` remains a gitignored offline artifact that no code path reaches.** Wiring the loader to real packs is Phase 3 and is **T-GATED** — tier is baked into the coordinate id, so a `TierTable._byRung` recalibration renumbers puzzles and stales the client's `{puzzleId → lastServedAt}` record. **Order: generate [DONE] → calibrate T → promote to `app/` → ship.**

⚠️ **TWO LOADER FACTS A FUTURE AUTHOR NEEDS AND `git log` DOES NOT CARRY:**

1. **`PackSource` IS ASYNC BY NECESSITY, NOT BY TASTE.** Phase 3's implementation reads the Flutter asset bundle, whose `rootBundle.loadString` returns a `Future`. **A synchronous interface would be unimplementable against the real source** and would have to be redesigned at exactly the point it was first used for real. Do not "simplify" it to sync because the in-memory test implementation could be.
2. **The loader is the FIRST PACK READER IN `engine/lib`.** Every other pack parser lives in `engine/tool/` (`pg4_validate`, `pack_dump`, `pg3_pack`, …). It therefore introduced `dart:convert` to `lib` — **a core library, NOT a package dependency, so PG1 F2's "`engine/` has zero runtime dependencies" claim is untouched.** ⛔ **`dart:io` must NEVER follow it in**; that is what the injected source exists to prevent, and it is why the app can supply the asset bundle at all.

### The pre-generation decision (Amit, landed after S-c3d2)

**Ship a PRE-GENERATED, PRE-VERIFIED BUNDLED POOL.** Puzzles generated offline, verified once, shipped as an asset. On-device generation is not a v1 feature. This retired 9×9 per-call speed as a LAUNCH BLOCKER — but NOT the question of whether the pool can be BUILT at all, which PG0 then answered.

**Pool scope (tiers with Amit; VOLUMES SET BY ROHAN):** Tiers Easy/Medium/Hard; **Expert OMITTED for v1** (6×6 Expert is structurally impossible — every rung clamps to ≤Hard; 9×9 Expert is merely unbuilt — needs rung 6; only the second could ever be revived). ⭐ **VOLUMES ARE 4,000 PER (GRID SIZE, TIER) — Easy/Medium/Hard × 6×6/9×9, SIX BUCKETS, 24,000 PUZZLES.**

⭐ **ALL SIX BUCKETS ARE SETTLED AT 4,000 (Rohan's call, recorded). THE CAVEAT IS LIFTED FROM EVERY TIER — THE ASYMMETRY IS GONE.** Amit delegated the app's SHAPE to Rohan, so the volumes are Rohan's to set, and they are set. **No tier carries a "positional-as-given / confirm with Amit / verify before PG3" caveat any longer** — that instruction is DISCHARGED, not pending, and PG3 needs no volume confirmation before it runs.

**History, kept because it explains the numbers and not because anything is still open:** Easy stood at ~1,500 as a toppable hedge on a tier that might not have been buildable at all, and was raised to 4,000 once the givens sweep proved it buildable at ~1:1. Medium and Hard were recorded positionally-as-given (the reading was Easy-smallest, in the order the numbers were given) and were **unconfirmed until set here**. ⛔ **Do not re-introduce the caveat on any tier.** The build cost of the raise is trivial — ~1:1 rows per keeper at N=12 givens for 9×9 Easy, i.e. minutes.

⭐ **POOL EXHAUSTION IS LRS — LEAST-RECENTLY-SERVED (Rohan's call, recorded).** Normal serve path is **the next UNSEEN puzzle.** On TRUE exhaustion — every puzzle in the tier served and no server top-up available — the app **re-serves the puzzle SHOWN LONGEST AGO** (minimum last-served timestamp across that tier's pool). **NEVER a fixed-order reset, NEVER a hard stop, NEVER a "you've run out" state.** The tier reads as effectively infinite and the recycle is invisible, because the gap before a repeat is maximal by construction.

- **Fallback chain, in order: server top-up when low → LRS → never reset.**
- **Keyed on LAST-SERVED, not last-solved** — solved, abandoned and skipped all sort uniformly. The timestamp records that the player SAW it, which is the only thing "does this feel like a repeat" turns on.
- ⛔ **THE LOAD-BEARING CONSEQUENCE — A HARD PG1 *FORMAT* REQUIREMENT, NOT AN APP-LAYER NOTE.** LRS survives a server top-up **only if every puzzle carries a STABLE, UNIQUE id that persists across updates and top-ups.** If PG1's id scheme renumbers on top-up — position-in-pack being the obvious trap — the client's `{puzzleId → lastServedAt}` record silently corrupts and LRS re-serves the wrong puzzles. **Stable-across-top-up ids are therefore a HARD PG1 requirement, and this is the concrete reason pool exhaustion is a FORMAT decision rather than one the app layer can settle later.**
- ⏸ **DEFERRED PRODUCT CALL, EXPLICITLY NOT PG1's: whether to surface an optional soft milestone acknowledgement** (*"you've solved every Hard puzzle"*) on genuine exhaustion. **The mechanic is unchanged either way; silent is the safe default.** Recorded as deferred — **do not build toward it.**

Seen-tracking itself is per-player and app-layer, a later session; what it pins on PG1 is the id stability above (plus per-pack ids).

### The current front — how the pool gets built

**PG0 RAN: brute-force own-generation CANNOT fill the 9×9 pool.** The abandonment tail is budget-resistant (30/22/28% of solver calls across three seeds, unchanged 250k→1M nodes). Not the accept count (1 of 3 seeds), not the multiplier (27, a lucky outlier). Grading is free; the entire cost is the uniqueness search. 5M was deliberately not taken — a bigger ceiling cannot make Hard less rare or clear a budget-resistant tail. — `08b777c`. Full detail in history.

**CP-SAT (OR-Tools, Apache-2.0) is ADOPTED as the OFFLINE BUILD-TIME uniqueness engine (Amit, 2026-07-28).** It replaces the slow uniqueness SEARCH only — the "exactly one solution?" question. ⚠️ **It is NEVER SHIPPED** — a build-time tool that produces packs; `engine/` stays pure Dart, the app's dependency footprint does not change. ⚠️ **It does NOT touch tier** — difficulty is the hardest technique REQUIRED, measured by our rung ladder on our `CandidateGrid` (invariant #3); no external solver supplies our tier. The spike validated it on the proxy corpus and the Hard-yield run confirmed it on the real fresh-grid population: **zero cap hits across 12,000+ adjudications.** CP-SAT was never the binding constraint; it does its job flawlessly. Verification history, the proxy→population caveat, and the register are in history.

⚠️ **S-c3c (hand-built propagation) is CLOSED — satisfied by CP-SAT, no propagator was ever written.** Do not read any "S-c3c required" framing as scheduled propagation work.

**The pipeline — PG1–PG4. ✅ BOTH GATES DISCHARGED — the givens sweep ran and the pool build-out is COMPLETE. PG4 is the only open row:**
1. ✅ **PG1 — DONE (`b02a902`, `docs/PG1_PACK_FORMAT.md`).** The pack format: versioned, APPENDABLE, stable per-puzzle id, per-pack id, load-all + track-seen. **The one expensive-to-change decision — hardest review of the four, went first.** ⛔ **The per-puzzle id must be STABLE AND UNIQUE ACROSS UPDATES AND TOP-UPS** — the LRS exhaustion decision reads `{puzzleId → lastServedAt}`, and a renumbering scheme corrupts it. See the pool-exhaustion block above.
2. ✅ **PG2 — RESOLVED, and the answer is NO CHANGE: `SolverBudget.standard` STAYS 100,000.** See `docs/PG2_SOLVER_BUDGET.md`. The constant is **read by zero PG3-pipeline paths** — CP-SAT adjudicates uniqueness, and the only Dart caller is the dig's gate via a REQUIRED `--dig-node-budget`. ⚠️ **The original framing is kept as the record of why this row existed, and was authored PRE-CP-SAT:** *"NOT trivial; PG0's numbers are its input. Offline the budget's job is 'cut off calls that will not finish so the RUN makes progress', not per-call latency — so it retunes UP, but how far up is open."* **Superseded, not wrong at the time.** ⛔ **The safety net is KEPT — PG2 did not delete it.**
3. ✅ **PG3 — DONE. THE POOL IS BUILT.** Seeded, sharded across processes, writes packs, runs unattended. ⚠️ **Its 6×6 arm draws GIVENS-FREE for all three tiers; its 9×9 arm digs to N=12 for Easy only** (`spike/results/six_by_six_easy.md`). **THE RUN: all six buckets at target — 9×9 easy 5,450 / medium 8,963 / hard 4,443; 6×6 easy 18,108 / medium 43,524 / hard 4,038. Three arms, ~2 h wall at `--concurrency 8` (shard-size 5,000). Across everything: ZERO aborted shards, ZERO CP-SAT cap hits, ZERO contradictions, ZERO id collisions — invariant A never fired in anger.** Phase E: id-uniqueness across all 388 packs PASS, **zero duplicate content across 84,581 records** (65,670 of them at 6×6, the smallest puzzle space — the strongest evidence available that invariant S held); 187 packs listed / 201 reserve; manifest written to gitignored `pool/out/`, git clean.
4. **PG4 — format validation on a small pool (~100/tier).** Not a substitute for PG0. ⚠️ **TWO THINGS IN THIS ROW HAVE MOVED, and the second is the one that matters.** (a) *"the multi-day run"* is superseded: the full fill took **~2 h, MEASURED**, not process-days. (b) ⛔ **THE ORDERING HAS INVERTED.** This row read *"BEFORE the multi-day run"* — but **PG3 HAS ALREADY RUN**, so PG4 no longer gates the fill; it validates ~100/tier drawn **FROM THE BUILT PACKS**. The cost of a format defect is therefore a measured ~2 h re-fill, not the process-days the original ordering was protecting against.

⚠️ **INTERIM ENTRY, MID-SCORED-RUN (5 of 8 green; 4, 6, 7 unrun) — here for one reason: THESE THREE FACTS ARE NOT RECONSTRUCTIBLE FROM `git log`.** Everything else owed to the doc layer — the locked prediction, the tools, the order-probe finding — is recoverable from history and waits for the post-run `docs(claude):` reconciliation, which ABSORBS this block. **The first fact below is an ABSENCE, and an absence leaves no trace anywhere in the repo.**

1. ⭐ **SCOREBOARD — 5 OF 8 GREEN, MID-RUN. PG4 IS NOT CLOSED.** ✅ **Green: checks 1, 2, 5** (Tier 1, `pg4_validate` over the whole pool — 0 failures against a bar of exactly 0) **and BOTH LOAD-BEARING CHECKS — check 3** (600/600 `UniqueSolution`, 0 abandoned, 600/600 cells match) **and check 8** (0 rung disagreements of 600). ⛔ **CHECK 4: the selection fix is committed (`14e2beb`) but the check HAS NOT RUN ON ANY ARM — did-not-run is not passed.** ⏳ **CHECKS 6/7: pending, and item 2 below governs how they must run.** ⚠️ **`h` (hash self-consistency) is a FOURTH `pg4_validate` output and is NOT one of the eight** — a diagnostic, never a ninth bar. ✅ **The tools: `pack_dump.dart`, `pg4_validate.dart`, `pg4_check4.dart`, `pg4_check8.dart` (`b8e90dc`), plus `pg3_manifest.dart` for checks 6/7 and phase C (`hard_yield_grade.dart`) reused UNCHANGED.** ⚠️ **THE ABSENCE THIS ENTRY TRACKS HAS MOVED TWICE, AND STILL HAS NOT CLOSED.** It read *"the build is 5 of 6 — check 8 has no comparator"*, then *"the tools are built but nothing is scored"*. **What is absent NOW is checks 4, 6 and 7 — and an unrun check leaves no trace in the repo any more than a missing tool did.** ⛔ **DO NOT READ 5 OF 8 AS A PASS.** Check 8 is rung correctness: a fresh phase-C re-grade of the 600-record sample compared against each record's stored `r`, joined on `id` (which `pack_dump` sets to the record id and phases B and C both carry forward). ⚠️ **`pg4_order_probe.dart` (`399f1f8`) IS STILL NOT CHECK 8** — 188 records drawn from the ORIGINAL build's grades files, a throwaway instrument committed precisely so its result could not be mistaken for the check. ⭐ **AND IT NEVER CAN BE SUPERSEDED BY ONE: check 8 STRUCTURALLY CANNOT MEASURE ORDER-DIFFERING COVERAGE**, because construction order is not recoverable from shipped bytes — KPZ1 stores canonical order only. The probe measured an axis the standing check can never re-measure, which is why the zero bar rests on its 188/188 and not on any check-8 run. ⛔ **The failure this entry exists to prevent is CLOSING PG4 SHORT** — first on a complete toolchain with nothing scored, and NOW on a 5-of-8 scoreboard whose green checks include both load-bearing ones. **Every commit message and the prediction doc would read perfectly consistent while checks 4, 6 and 7 went unscored.** ⚠️ **The two green load-bearing checks make this MORE tempting, not less: 3 and 8 are the run's real content, so 5 of 8 reads like the hard part is done. Check 4 is the only one of the eight whose subject is the PIPELINE rather than the artifact — nothing else covers it.** **KEEP THIS BLOCK UNTIL ALL EIGHT ARE SCORED**, which is what ABSORBS it.

2. ⛔ **CHECKS 6/7 — DO NOT RUN `pg3_manifest.dart` AGAINST `pool/out`.** `runPhaseE`'s existing-manifest guard sits ABOVE `loadPacks`, so **without `--force` it aborts and the checks never run**; **with `--force` they run and it then REWRITES `manifest.json`, mutating the artifact under validation** (and resets `manifestRevision` unless `--revision` is set deliberately). **Run against a SCRATCH root holding a copy of `pool/out/packs/` and NO `manifest.json`** — the guard does not fire, checks 6 and 7 run over all 388 packs, and the manifest it writes lands in scratch with the shipped one untouched. ⚠️ **The regenerated-vs-shipped manifest diff is a DIAGNOSTIC observation, NEVER a ninth bar** — a bar cannot be added after the numbers are seen any more than it can be moved.

3. ⛔ **A MEASURED PROPERTY OF THE BUILT POOL: `bucket → arm` IS NOT A FUNCTION, AND NO DOC RECORDED IT UNTIL NOW.** PG1's finding F4 says one PG3 shard writes up to THREE packs — one per tier byproduct — all sharing that shard's `genSeed`, so **a packId carries the TIER but NOT the ARM.** What that means in the artifact, counted against the real manifest: **9 of the 11 listed `9x9-easy` packs were produced by the `9x9-mh` arm** (only `s2000000000000` and `s2000010000000` came from the `9x9-easy` arm), and **14 listed `9x9-hard` packs came from the `9x9-mh-tune` arm** — the concurrency-tuning shards, whose keepers were correctly kept as inventory. ⚠️ **The producing arm is recoverable ONLY from the run-directory name (`<arm>-s<genSeed>`) or the shard's own `SHARD` file — never from the pack.** ⭐ **THIS WAS FOUND BY PG4 DOING ITS JOB, BEFORE CHECK 4 COULD SCORE ANYTHING:** check 4's `--plan` aborted on the `9x9-easy` arm rather than replaying a shard its selection rule had not chosen, and the fix is `14e2beb` (arm-matched selection + exact-equality arm guard, tests S6–S11). ⛔ **CHECK 4 HAS STILL NOT RUN ON ANY ARM — the fix makes `--plan` able to RESOLVE all three; it scores nothing.** ⚠️ **AND THE NEXT ABORT, IF IT COMES, IS A DIFFERENT FINDING, NOT THIS FIX FAILING:** the `9x9-easy` arm now selects `9x9-easy-s2000000000000`, a **DIG-arm** shard, and `parseShardFile` REQUIRES a dig arm to record `digNodeBudget` (contract (b)'s load-bearing clause, no default). If that `SHARD` file lacks it, `--plan` aborts again — correctly refusing rather than defaulting.

⭐ **CARRY-FORWARD MEASURED RATES — LIVE CONSTRAINTS ON ANY FUTURE TOP-UP, recorded here because a constraint that matters goes in CLAUDE.md and not only in a session handoff.** Both moved the SAFE direction, and both supersede a smaller-sample prior:

- **6×6 HARD = 100 CANDIDATES PER KEEPER, not calibration's 78.9.** Measured in production over 400,000 candidates. ⚠️ **This is the THIRD measurement of this rate and EACH LARGER SAMPLE CAME BACK WORSE** — 83.3 (n=6) → 78.9 (n=38) → **100 (n=4,000)**, and calibration's ±16% band did not contain the truth. **Use 100 for any future 6×6-hard top-up.**
- **WORST DIG UNIQUENESS CALL = 3,092 NODES, not the sweep's 795.** Ten times the sample. Headroom against `SolverBudget.standard` fell **126× → 32×**. ✅ **PG2's conclusion is UNAFFECTED** — 100,000 is still nowhere near binding, `digExhausted` and `removalsAbandoned` were both 0 across 5,000/5,000 digs.

⭐ **AND THE HARNESS DESIGN'S CORE CLAIM WAS VALIDATED LIVE: the wave loop absorbed the 27% 6×6-hard yield miss WITHOUT A RE-RUN**, self-correcting against actual yield rather than trusting the projection. A fixed shard count would have under-filled that bucket by a fifth.

**S-d** (partition quality) and **T** (tier calibration) still stand and matter less under a bundled pool (you over-generate and filter). ⛔ **T's GATE IS NOW NAMED, NOT OPEN — and it is a PROMOTION gate, not a build gate.** Tier is baked into the **COORDINATE id** `(gridSize, tier, genSeed, index)`, so a `TierTable._byRung` recalibration **renumbers puzzles across tiers** — a puzzle moving Medium → Easy gets a new id, the client's `{puzzleId → lastServedAt}` entry under the old id goes stale, and that is **the LRS-corruption path**. ⚠️ **ID-CHANGING VIA THE COORDINATE, NOT VIA THE CONTENT HASH** — PG1 excludes tier from the hash input *on purpose* (`docs/PG1_PACK_FORMAT.md`, *"the tier exclusion is load-bearing"*), so a recalibration does not invalidate stored hashes. **Do not write "baked into every id"** — that re-couples the tier/hash distinction PG1 deliberately decoupled. ⛔ **T MUST SETTLE BEFORE THE POOL IS PROMOTED TO `app/` AND SHIPPED.** The built manifest ships nothing — it is a gitignored `pool/out/` artifact, not an `app/` promotion — so **the BUILD was never gated on T and did not wait for it.** **The fixed order is: generate [DONE] → calibrate T → promote to `app/` → ship.**

### The Hard-yield run — what it settled (`spike/results/hard_yield.md`, `b5c83b5`)

Stage 1 (100 Hard-profile candidates) and Stage 2 (4,000 per profile Easy/Medium/Hard, paired seed 20260801) both ran, scored against the LOCKED blind prediction (`docs/hard_yield_prediction.md`, `17f3246`). The four findings that change what a future session does:

- ⭐ **THE PROFILE INVERSION — A STANDING PRODUCTION INSTRUCTION: TO PRODUCE HARD 9×9, DRAW WITH THE EASY PROFILE.** Every Hard keeper came from the Easy draw (Easy → 101 Hard + 196 Medium; Medium → 8 + 12; **Hard → 0 + 0**). The mechanism is the design working as documented: bigger/sparser cages mean FEWER sum constraints, so a partition is less likely to be uniquely determined (3.4% unique vs Easy's 20.5%) and NO harder — difficulty is hardest-technique-REQUIRED, and a sparse grid is UNDERDETERMINED, not difficult. It dies at the uniqueness gate. **Profile names describe the BIAS APPLIED, not the TIER PRODUCED; at 9×9 they are anti-correlated.**
- ✅ **MEDIUM AND HARD ARE BUILDABLE NOW via the Easy-profile draw — the "blocked" framing is RETRACTED.** MEASURED: ~40 candidates per Hard keeper (101/4,000, ±10%), ~20 per Medium (196/4,000, ±7%). PROJECTED (not measured): ~158,000 candidates for the 4,000-Hard target (band ~142k–174k), over-delivering Medium, ~70 min single-threaded. No run at that scale has been taken; PG3 confirms.
- ❌ **RUNG 6 IS FALSIFIED AS THE UNLOCK.** The decisive number is cells-remaining-at-stall: median 78/79/80 of 81. Stalls are BARELY-STARTED grids, not near-miss ones — the whole ladder placed one to three digits before nothing could fire. Chains need a constrained candidate lattice; there is none. 58–77% of stalls never even reached the ladder top, so they stopped for want of something BELOW rung 6.
- ❌ **EASY AND BEGINNER ARE UNREACHABLE GIVENS-FREE AT 9×9.** Zero keepers of either from 12,000 candidates / 1,364 uniques, all three profiles. **Nothing solves below rung 3**, so Beginner (0–1) and Easy (2) are structurally empty. This is the 6×6 Beginner finding widened by one tier at the other grid size.

⛔ **THE STANDING CONSTRAINT (governs any future rung-6 decision): the stall rung is UNATTRIBUTABLE BY CONSTRUCTION.** At a stall every rung was attempted and every one failed; `Grader.grade` returns `const Stalled()` with no fields. Which rung would unblock a stall lies above the ladder top and CANNOT be known without an implementation to test against. Re-grading the same data can never answer rung-6-vs-rung-7+; only building rung 6 and re-running can.

⚠️ **SCORING DISCIPLINE (held): four bars stand FALSIFIED and the good news does not rescue them.** B1c, B2b, B2c falsified; the headline is N/A (zero Hard-profile keepers, no rate exists). B1a, B2a, B2d held; B1b half-scored (median held, p99 never measured). **The Easy draw's ~40 candidates/keeper is BELOW the 100 headline bar but does NOT make it PASS** — that bar was bound to the Hard-profile draw. "Would have cleared it" ≠ "passed"; conflating them is retroactive re-scoring.

### THE GIVENS DECISION — the difficulty dial for the easier tiers (Rohan's call, recorded)

**Amit delegated the app's SHAPE to Rohan.** The direction is chosen: **use GIVENS as the difficulty dial for the easier tiers ONLY.** More givens → footholds → low rungs fire → easier tier. This is the missing difficulty knob (cage profile barely moves difficulty; givens does) and attacks both walls at root (stalls AND low unique-rate — each given removes ambiguity, so uniqueness rises too). ⚠️ **Medium and Hard need NO givens and must not get any** — they are buildable givens-free via the Easy-profile draw. ⛔ **AND THE DIAL IS 9×9-ONLY — 6×6 NEEDS NO GIVENS IN ANY TIER**, measured (`spike/results/six_by_six_easy.md`). **"The easier tiers" means 9×9 Easy, full stop.** **No Expert in v1** (an honest Expert needs a deeper solver that GRADES givens-free puzzles as genuinely Expert-hard and drops the rest — real work, out of scope; "ship ungraded givens-free puzzles as Expert" is rejected as the clue-count proxy invariant #3 departs from).

⛔ **FROZEN FILES — `engine/lib/src/cage_partitioner.dart` and `cage_size_profile.dart` must not change.** Check: `git diff --stat de61f3b -- engine/lib/src/cage_partitioner.dart engine/lib/src/cage_size_profile.dart` prints nothing. Lifting the freeze is its own commit with its own reasoning — never folded into other work. ✅ **ANSWERED CLEAN by the digger commit — NO FREEZE-LIFT NEEDED, and structurally rather than by promise:** `GivensDigger`'s entire import list is `dart:math`, `board.dart`, `killer_puzzle.dart`, `killer_solver.dart`, so neither frozen file is imported, named in code, or reachable; the diff-stat check printed nothing after it landed. **The freeze itself STANDS** — this answered the dig's question, not the freeze's future.

⛔ **AND THE BUILT POOL HAS MADE THE FREEZE A DE-FACTO LOCK — the amendment PG1 §F3 deferred to its own `docs(claude):` touch, landing here.** `regenerate(id)` runs `CagePartitioner` over a seeded stream, so **lifting the freeze would stale EVERY content hash in the built pool and fire the PG4 drift tripwire pool-wide** — 84,581 records, all at once. That is the tripwire working correctly, and it is also why the freeze is now far more expensive to lift than it was before the fill.

⚠️ **THE FREEZE THEREFORE STANDS ON TWO REASONS, and both are enumerated here rather than counted loosely:**

1. **The before/after-instrument argument** (already recorded, unchanged): seeded `Random` streams through `CagePartitioner` feed the golden corpus and the characterization sets, so editing either file **VOIDS** every before/after comparison in the series — not degrades, voids.
2. **The content-hash lock** (new, above): the built pool's hashes were all taken over partitions these two files produce.

**Neither reason alone is the whole case, and lifting the freeze must now answer both.**

✅ **THE DIG IS BUILT — `GivensDigger` (`engine/lib/src/givens_digger.dart`), its own reviewed commit, 20/20 tests.** Takes a solved grid + its accepted partition, reveals all, removes one cell at a time, each removal gated on `KillerSolver.countSolutions` (invariant #1 — verified by absence: no classic path is reachable from the file). Shape decisions a future caller must know: **`DigOutcome` is SEALED** (`DigSucceeded` | `DigExhausted`) because a dig that misses its target is a COUNTED sweep outcome, not an exception; **`SearchAbandoned` KEEPS the given** — an unproven verdict never licenses a removal, which is the invariant-#1 failure the sealed switch exists to prevent; **`removalsAbandoned` (one call ran out of nodes) and `DigExhausted` (the whole dig missed N) are never merged** — B2d's reporting bar; **`DigExhausted.bestEffort` is unique but NOT at the requested N and must never be recorded as an N-given keeper** (counting it corrupts the per-tier count the sweep exists to set); **`DigLimits.maxPasses = 8` is ARBITRARY and documented as such** — a safety net, not a measured constant like `SolverBudget.standard`. ⚠️ **THIS CLAUSE READ *"the sweep sets the real value and its exhaustion count IS the B2a tail"* — THAT IS NOW HISTORY.** The sweep RAN, at `--dig-max-passes 1`, and reported the B2a tail **at single pass**. It therefore never set a value for `maxPasses`: **8 REMAINS ARBITRARY AND UNMEASURED**, a safety net rather than a measured constant, and nothing since — including the production fill, which ran the digger 5,000 times with `digExhausted` 0 — has measured it. Single-pass-per-retry is sound by monotonicity (removing givens only ADDS solutions, so a decided rejection stays rejected on every sparser board); retries re-shuffle from fully-revealed, since only the ORDER changes the outcome. ⚠️ **NOT wired into `KillerGenerator.generate`.** The sweep's Phase A calls the digger directly, per `docs/givens_sweep.md`, and PG3's dig arm calls it the same way. ⚠️ **THE STATED DEFERRAL REASON — *"until the sweep sets the per-tier N"* — IS DISCHARGED: N=12 is set.** The digger is nonetheless **still not wired in**, which is now a standing choice rather than a wait. ⛔ **What wiring it in would COST is stated in `docs/PG2_SOLVER_BUDGET.md` as trigger 3** — the dig's gate would start reading `SolverBudget.standard` instead of a stated CLI value, and PG2's recoverability argument is lost with it. Read that trigger before wiring.

✅ **THE SWEEP RAN AND SET THEM — see the next section for the result.** The counts were never set by fiat (`docs/givens_sweep.md`, prediction `docs/givens_sweep_prediction.md`). **The sweep had to measure BOTH halves or it would have proved the wrong one:** (a) GRADEABILITY — does N givens grade Easy/Beginner, at what N; (b) GENERATABILITY-AT-RATE — candidates per keeper INCLUDING the uniqueness-preserving DIG cost. **GRADEABLE ≠ GENERATABLE-AT-RATE.** The dig is the hole-digging DELETED from the Splendid port, returning cage-aware, and may carry its own PG0-style budget-resistant tail — the PG0 pattern one level up, which has bitten this project twice. Tuning discipline: set N per tier from the AGGREGATE sweep, never per-puzzle (removing givens from one puzzle until it grades a tier is the manufacture-a-tier trap invariant #3 forbids). ⚠️ Hard is the open risk *within* the givens plan only if it were given givens — it is not; but the Easy/Beginner floor (does Beginner need N>20; does the dig terminate at rate) is what the sweep resolves.

### THE GIVENS SWEEP — RAN AND SCORED (Phase A+B+C, `docs/givens_sweep.md`)

⚠️ **EVERY COLUMN IN THIS SWEEP IS 9×9.** Nothing here measures 6×6 — that is the 6×6-Easy confirm below, which came back givens-free.

**N ∈ {0, 4, 8, 12, 16}, Easy profile throughout, seed 20260729, T=500 per column** (N=0 wall-bounded — see below). Phase A `engine/tool/givens_sweep_draw.dart` → Phase B CP-SAT (`spike/cpsat/run_hard_yield.py` + `model.py`, both UNCHANGED — sweep rows are a verified superset of HY's) → Phase C `engine/tool/hard_yield_grade.dart` (UNCHANGED). ⚠️ **N=20 was SKIPPED on the aesthetic-ceiling call** (20 givens stops reading as Killer), so **B1c is reported "not reached in range" and NOT scored.** Run output is gitignored; every row regenerates from the recorded seed.

✅ **THE N=0 ANCHOR CLEARED, STARK — so the N>0 columns are ANCHORED, not merely collected.** 30 uniques: **9 solved, 21 stalled. Nothing below rung 3** (1×r3, 3×r4, 5×r5), **zero Beginner and zero Easy keepers**, stalls barely-started at **median 79 of 81 cells empty** — reproducing HY's rung-3 floor and stall signature. Uniqueness half: **19.2% reached zero givens vs HY's 20.5%.** The dig harness did NOT alter the population. ⚠️ **STATE THE n HONESTLY: it cleared on NINE solved rows.** A floor is a CATEGORICAL claim ("nothing below rung 3"), which a thin sample can establish where a distribution could not — that is why it clears. It was **deliberately not widened**, and a future reader wanting a *distribution* at N=0 must run more, not cite this.

**THE BARS, held-or-falsified, NEVER MOVED:**

- ⚠️ **B1a — SPLIT, and the falsified half STANDS.** Non-increasing clause **HELD**: median hardest-rung-required **5 → 4 → 2 → 2 → 2** across N=0/4/8/12/16. Strict-decrease sub-clause **FALSIFIED**: median(8) = median(16) = 2, and 2 is not greater than 2. **Scored as written; the favourable endpoints-only reading of "across the 0→8→16 span" (5 > 2, which would pass) was available and DECLINED.** ⛔ **DO NOT UPGRADE THIS TO "B1a HELD" ANYWHERE.** The mechanism is an EXPLANATION, not an excuse: the median **saturated at the rung-2 floor by N=8** because Beginner (rungs 0–1) is empty, so it cannot drop below 2. The dial works; the bar as written still fails.
- ✅ **B1b — HELD overwhelmingly.** Easy is **99.8% at N=16** (499/500) against a committed ≥15%.
- ⬜ **B1c — NOT SCORED** (N=20 skipped). **Standing measurement: Beginner is 0% across all 2,030 uniques**, every column. This is the evidence that settles **Easy-only for v1**.
- ✅ **B1d — HELD.** Three clean modal bands: **Hard at N=0, Medium at N=4, Easy at N≥8.** Beginner has no band — anticipated by the prediction's own `{Beginner?, …}` question mark, so its absence does not falsify. ⚠️ **The usable targeting range is N=0–8**; above 8 the population saturates Easy (N=12 and N=16 are redundant with each other).

⭐ **THE GIVENS DECISION — RESOLVED (Rohan's call, recorded): 9×9 EASY SHIPS AT N=12 GIVENS.** ⛔ **THIS IS A 9×9 DECISION — 6×6 Easy ships givens-free, so do not read N=12 as a both-sizes number** (`spike/results/six_by_six_easy.md`). 98.6% Easy at **~1.0 Phase-B rows per keeper**, so the Easy pool line — previously IN QUESTION — is **BUILDABLE at ~1:1.** ⚠️ **THE RATE IS THE DURABLE NUMBER; THE ROW-COUNT PROJECTION IS NOT.** This block used to read *"~1,521 rows projected for a 1,500 target"* — **that arithmetic was against the OLD 1,500 Easy target and is WRONG, not merely stale**, now that Easy is 4,000 (FINAL — see the pool-scope block). At ~1:1, a 4,000-Easy target projects to **~4,000-odd Phase-B rows**; any future re-target re-derives from the ~1:1 RATE, never from a copied row count.

- **N=8 is the recorded PURIST ALTERNATIVE** — 77% Easy at ~1.3 rows/keeper, more Killer-like, and it filters out a Medium fifth.
- **N=16 was explicitly NOT chosen**: redundant with N=12 (99.8% vs 98.6%) at the cost of aesthetic headroom, and the lowest-N-that-ships-the-tier rule points at 12.
- ⚠️ **The choice is TASTE within the settled ≤16 ceiling, NOT difficulty** — N=8/12/16 all grade rung-2 Easy.
- ⛔ **MEDIUM AND HARD GET NO GIVENS.** They are buildable givens-free via the Easy-profile draw (the profile inversion), unchanged by this sweep. **No column here licenses givens on Medium or Hard** — the low-N columns exist to bracket the Easy floor from below.

⛔ **BEGINNER IS STILL UNREACHABLE, AND GIVENS DO NOT REACH IT.** 0% at every N including N=16: rung 2 (in-cage singles) always fires before rung 1 (combination math alone) can close a grid. **Beginner-in-v1 is therefore NOT a givens question** — and it is now **DECIDED: v1 ships no Beginner** (Rohan's call; see Open items). The `Beginner is unreachable givens-free` documented-gap test in `killer_generator_test.dart` **does NOT flip on this result** and does not flip in v1 at all. ⭐ **AND NOW 0% AT A THIRD INDEPENDENT POPULATION** — 6×6 givens-free, 85 uniques, rung 1 empty (`spike/results/six_by_six_easy.md`). **Three populations, across both grid sizes and both with and without givens, agree: rung 2 fires before rung 1 can close a grid.**

✅ **BAR 2 AFFORDABILITY — HELD; no PG0-shaped surprise this time.** The dig terminates, cost inverts toward low N (median dig 10.9 ms at N=16 → 265.7 ms at N=4 → 1,367 ms at N=0), and there is **no budget-resistant tail**: DigExhausted was 0% at N=8/12/16 and **~1.2% at N=4**, itself a **single-pass upper bound** (`--dig-max-passes 1`, chosen so the four streams stay nested). N=4's one censored dig-removal **decided clean under CP-SAT** — `SearchAbandoned` keeps the given, so the worst case is one extra given, never an ambiguous puzzle. **Cross-solver evidence: 2,030 adjudications 100% unique, 0 cap hits, 1,940 solved rows cell-identical, 0 rung-agreement disagreements.**

### THE 6×6-EASY GIVENS-FREE CONFIRM — RAN AND SCORED (`spike/results/six_by_six_easy.md`)

⭐ **6×6 EASY SHIPS GIVENS-FREE — a HARNESS RULE SETTLED BY MEASUREMENT, and the fork was bound in the prediction BEFORE any number existed** (`docs/six_by_six_easy_prediction.md`, locked blind at `85e20d6`). 500 Easy-profile candidates, seed 20260802, **givens-free**; CP-SAT adjudicated; our `Grader` tiered. **23 of 85 uniques (27.1%) graded Easy at 21.7 candidates per keeper.** E1, E2 (all six rows) and E3 held; gates green — 0 cap hits, 85/85 solutions cell-identical, 76/76 boards identical, 0 contradictions, 0 rung disagreements.

⛔ **WHAT IT BINDS:**

- **ALL THREE 6×6 TIERS BUILD FROM ONE NO-GIVENS EASY-PROFILE DRAW** — Easy, Medium, Hard.
- **THE DIG IS 9×9-EASY-ONLY.** No 6×6 dig arm; `GivensDigger` is on no 6×6 path.
- **NO 6×6 GIVENS SWEEP — CLOSED BY MEASUREMENT**, not deferred and not declined on taste.
- **9×9 Easy is unchanged at N=12 givens.**

⭐ **THE 9×9 RUNG-3 FLOOR IS 9×9-SPECIFIC — and that floor is the entire reason the dig exists.** 23 puzzles solved at **rung 2**, printed as its own histogram row so *"no floor"* is a MEASUREMENT, not an inference from a healthy Easy count. Solved ladder: r1 **0**, r2 **23**, r3 **30**, r4 **17**, r5 **6**.

⚠️ **THE 9×9 PROFILE INVERSION DOES NOT TRANSFER.** At 6×6 the Easy profile yields a real Easy band and **Hard is the SMALLEST graded tier** — 23 Easy / 47 Medium / 6 Hard, against 9×9's 0 / 196 / 101. ⛔ **"Draw Easy to get Hard" is a 9×9-ONLY instruction.**

⚠️ **A HELD BAR DID NOT LAUNDER A FALSIFIED PRIOR.** The 6×6 unique rate was predicted HIGHER than 9×9's 20.5% and measured **LOWER at 17.0%** (~2.1 SE). E3's 21.7 is ~3× its own ~4–8 central estimate and clears only because the bar was set loose. **Density helps the ladder fire; it does not raise the unique rate** — the same predicted sentence produced the run's best call and its worst.

⚠️ **WATCH AT SCALE, NOT A FINDING — the 6×6 stall distribution is WIDER than 9×9's.** 9 stalls, median 30 of 36 cells empty, range **max 36 (the whole ladder fired nothing) to min 16 (56% complete)**. 9×9 stalls were uniformly barely-started with no near-miss end. **n = 9 — re-check at pool scale, never quote as a result.**

**Tooling:** phase A `hard_yield_draw.dart` gained `--grid-size` (`7b69131`, default 9); phases B and C **UNCHANGED**. **The default 9×9 stream was proven un-perturbed** — the existing on-disk column regenerated and diffed empty under an eleven-field wall-clock mask that was itself audited. Output gitignored; every row regenerates from seed 20260802.

### The classic-solver containment (ACTIVE since `SolvedGridBuilder` landed)

`SolvedGridBuilder.build` is cage-blind by design (a solved grid predates any cage) and correct for its one job. Contained by four seams, strongest first: (1) **signature** — takes only `GridConfig` + `Random`, cannot see a `Cage`, compiler-enforced; (2) **no classic counter was ported** — only `KillerSolver.countSolutions` exists; (3) **not exported** from `engine.dart` — reaching it is a visible `src/` import (the naming seam, not a prohibition — the HY and givens-sweep phase-A draw tools are legitimate importers, five in total with `killer_generator.dart` and the two tests); (4) **classic primitives confined** — `Board.peersOf`/`isValidPlacement` run only in `board.dart` and `solved_grid_builder.dart`; every Killer path uses `KillerPuzzle.unitPeersOf`. A green generator suite is itself proof the gate is cage-aware: a cage-blind gate handed a givens-free grid finds a second solution immediately and rejects every attempt, so the invariant-#1 trap is a loud can't-generate failure, not a silent falsehood.

---

### Engine implementation notes (live deviations & known targets)

Settled characterization tables (S-c2a's five-set node measurements, S-c3b's forced-move cascade re-measurement, the µs/node-clause reasoning, the servability-multiple drift) and closed OWED items are in `docs/engine_history.md`. What remains here is live — constraints a future rung or PG author must know:

- **Placed cells seed as SINGLETONS (`{value}`), not `{}`** — a deliberate departure from Splendid's `_initCandidates`. Makes "candidates == {value}" a real invariant and lets `hasContradiction` key off empty-set-means-impossible. Anyone diffing against Splendid will notice; it is intentional.
- ⚠️ **COMPLETENESS AXIS — a correctness constraint.** `Unit` has two independent axes: GEOMETRY (can the technique be expressed on a flat cell set at all — pointing pair, box-line, Rule-of-45 containment cannot; they query `GridConfig`/`Board` directly) and COMPLETENESS (does the technique's justification assume the unit holds EVERY digit). **A cage is flat-set-expressible but NOT complete** (a 3-cell cage holds three of nine digits). **Hidden-family techniques are PIGEONHOLE reasoning and are INVALID on incomplete units** — worked counterexample: a 2-cell cage summing to 3 is {1,2}; with candidates {1,2} and {1,2,3}, digit 3 sits in one cage cell, and "therefore that cell is 3" writes a digit the cage forbids. **`Unit.holdsEveryDigit(gridSize)` is the filter** — the hidden family MUST filter on it; the naked family needs only no-repeat and deliberately does not. **Any future rung author routing a technique through `allUnits` must know this**, guarded by `inherited_techniques_test.dart`'s `HiddenSingle must NOT fire on a partial cage`.
- **Every technique that PLACES a digit must guard on `board.isEmpty`** — a consequence of singleton-seeding. A placed cell has one candidate (naked single matches it) and is eliminated from unit peers (hidden single matches its own cell). Without the guard the technique reports progress forever and the fixpoint never terminates. Any fresh placing rung inherits this.
- **THE 9×9 uniqueness cost is ONE REGIME (~114k–≥600k nodes) WITH ONE OUTLIER** (the 165→71-node set-A fixture, one pathological (grid, partition) pair — NOT a baseline). The 4–22 s givens-free calls are the normal regime; the cost is the branching search (`_mostConstrained` trial-places every digit per node; nothing propagates on a givens-free grid), not uniqueness exhaustion. **If propagation is ever revived, its acceptance is WALL CLOCK on set C over multiple runs — node count is a DIAGNOSTIC, not a criterion** (S-c3b cut nodes ~49% and raised per-node cost ~2×, cancelling to no wall-clock gain). Noise floor on this machine: a single-run wall-clock delta below ~15% is not evidence. Full tables in history.
- **THE NODE BUDGET IS MEASURED (`SolverBudget.standard` = 100,000 nodes = 9042 × 11.06, the worst 6×6 in-loop `countSolutions` call ×11).** Sized to the 6×6 IN-LOOP distribution (the tail lives in the ~1000 in-loop calls a full budget makes, exposed by `GenerationStats.maxUniquenessNodes`); standalone 9×9's 165 is 55× smaller and does not enter the arithmetic. ✅ **PG2 RESOLVED — see `docs/PG2_SOLVER_BUDGET.md`: `standard` STAYS 100,000, it is not read by the CP-SAT-era pool build, and the net is KEPT. Everything from "OWED TO PG2" onward is PRESERVED as the reasoning trail, not as outstanding work.** ⚠️ **OWED TO PG2 — the retune.** The standard budget sits BELOW the real 9×9 median (C's pre-cascade median 113,771, tail >600,000), so offline it defines the TERMINATION cutoff — the abandoned tail is exactly the fraction deciding whether a pool fills. It retunes UP (offline has no latency bound), but "set it high and let calls run" is WRONG: D and E abandoned at 600,000 and censoring did not clear as budget rose — no latency bound ≠ will finish. **PG2 must not delete the safety net** — even offline it stops one pathological pair from hanging an unattended multi-day run.
- **PIPELINE ACCOUNTING:** `abandoned` counts only attempts that reached GATE 1 and had their uniqueness call abandoned; a partitioner-rejected attempt lands in `partitionRejected` and never calls `countSolutions`. The identity `attempts == partitionRejected + abandoned + notUnique + stalled + contradiction + Σ wrongTier (+1 if returned)` is read off `KillerGenerator.generate`'s loop; only the two-bucket case (`partitionRejected` + `abandoned`) is exercised by tests (S-c1b section H, `expectFullyAccounted`).

**OWED (housekeeping, non-blocking):** `engine/README.md` + `engine/CHANGELOG.md` still boilerplate; `kSetANodesAtSc1a` name misfits its value (71, doc-comment carries the 165→71 history) — when propagation moves set A again, ADD a third named constant, do not rename; 14 bare `S-c2` pointers in Dart comments await the S-c2→S-c2a/S-c3 sweep (inert, comment-only). ✅ **DISCHARGED — `engine/tool/hard_yield_grade.dart`'s `kPoolTargets` now reads `'easy': 4000` (`c257126`), its own code commit, `dart analyze` green.** ⚠️ **AND IT LEFT ONE LIVE CONSTRAINT PG3 INHERITS: `kPoolTargets` is TIER-KEYED, NOT GRID-SIZE AWARE**, and that is correct ONLY because all six buckets carry the same number. **PG3 feeds BOTH geometries through this tool.** A future scope in which 6×6 and 9×9 differ per tier needs a **SECOND KEY**, not a re-tuned value — recorded here because a CLAUDE.md reader cannot see the tool's doc comment. ✅ **THE STALE CLAUSE THIS FLAG TRACKED IS FIXED, AND THE FLAG IS RETIRED WITH IT.** It read *"AND ONE STALE CLAUSE, LEFT DELIBERATELY UNFIXED HERE"* and pointed at the digger paragraph's *"the sweep sets the real value and its exhaustion count IS the B2a tail"*, asking for a later docs touch. **This is that touch**, the clause is corrected at its own site above, and `DigLimits.maxPasses = 8` is recorded there as arbitrary and unmeasured. ⚠️ **The flag is removed rather than left standing, because a flag pointing at a defect that no longer exists BECOMES the stale claim** — which is the defect class this list exists to catch. All headless, unit-tested, before the app layer goes on top.
## Flutter app build status (`app/`)

**Scaffold + the engine wired in — no UI.** `flutter create` output, iOS+Android only (linux/macos/windows/web pruned to match Splendid). **No Killer UI written.**

✅ **ENGINE WIRED AS A PATH DEPENDENCY — DONE (`41449cf`, phase 1 of the app build).** `app/pubspec.yaml` carries `killer_engine:` / `path: ../engine`. ⚠️ **The dependency KEY is the PACKAGE NAME (`killer_engine`) and the path is the DIRECTORY (`engine/`) — they differ BY DESIGN; do not "fix" them to match.** CLAUDE.md's own build-order line and engine-status header have each stated one half of this wrongly, which is why it is pinned here against the two pubspecs, the only ground truth.

- **Verified by EXECUTION, not resolution.** `app/lib/main.dart` imports `package:killer_engine/engine.dart` and `_MyHomePageState.initState` constructs `GridConfig.classic9()` and `debugPrint`s its `regionSum`. **`initState`, NOT `main()`, deliberately:** `widget_test` pumps `MyApp` but never calls `main`, so a call in `main()` would COMPILE under `flutter test` and never RUN. Gates: `flutter pub get` resolved, `dart analyze` 0 (an unused import would have linted), `flutter test` green with `regionSum=45` printed mid-test.
- ⚠️ **THE WIRING PROOF IS A THROWAWAY — removed when the real board screen lands.** It renders nothing, so the counter smoke test's assertions are untouched and a red `flutter test` means the wiring broke rather than the test having moved.
- **The iOS build ran, per the pubspec rule — and produced NO `Podfile.lock`.** The app has zero plugins and a pure-Dart path dependency adds nothing for CocoaPods, so the build skipped the pod step entirely; `project.pbxproj` was not dirtied. **Observed, not assumed** — which is the whole point of the rule.
- ✅ **PG1 decision D3 CONFIRMED AGAINST THE RESOLVED LOCK:** `app/pubspec.lock` gained exactly one entry (`killer_engine`, `source: path`) and **no transitive additions — `crypto` did not cross over.** `app/` depends on the engine by path and does not inherit its dev-deps, so the shipped app's dependency footprint is unchanged.

App-shell work (ad seam, auth if pulled in, persistence, settings, stats, board renderer, number pad, cage rendering) is the LAST phase — copy-adapt from Splendid after the engine is complete and tested.

---

## ⚠️ Open items for Amit (track — do not assume resolved)

- ✅ **RESOLVED — PRE-GENERATED BUNDLED POOL (Amit, decided after S-c3d2).** Ship a pre-generated, pre-verified pool rather than generating on device. **Recorded as RESOLVED rather than deleted**, because it is the reason S-c3c is conditionally deferred, step 8 shrank, and S-d/T dropped in value — a future reader hitting those three needs the cause. Scope: **Easy/Medium/Hard × {6×6, 9×9} — SIX BUCKETS AT 4,000 EACH, 24,000 puzzles, Expert omitted, ALL SIX SETTLED (Rohan's call, recorded)** (Easy read ~1,500 when Amit decided this and Medium/Hard were positional-as-given; **Rohan set all three at 4,000 and the caveat is LIFTED FROM EVERY TIER** — see the pool-scope block). Full detail in the pre-generation decision block in Engine build status. ⚠️ **It resolved a DIRECTION, not a feasibility — see PG0.**
- ⚠️ **OPEN, NEW, AND NOT YET ASKED — EXTERNAL SOURCING OF PUZZLES, yes or no?** If own-engine generation proves infeasible or uneconomical, puzzles could be **sourced externally** (other generators, licensed sets, open datasets) and run through **our engine for verification + grading only**. ⚠️ **Amit approved a pool FROM OUR ENGINE; the TERMINATION RISK SURFACED AFTER THAT APPROVAL, and he has not been asked about external puzzles.** It changes **provenance** (*"the puzzles are ours"* vs *"sourced and verified"*) and possibly **budget and licensing terms**, so it is his call, not an engineering one. ⚠️ **Do not build toward it and do not record it anywhere as planned.** **The trigger for asking is PG0 coming back unfavourable** — ask then, with numbers in hand, not before.
- ✅ **RESOLVED — v1 SHIPS NO BEGINNER (Rohan's call, recorded).** The question was *"is Beginner absent by OMISSION or by DECISION?"* — **it is now by DECISION.** The pool tiers are Easy/Medium/Hard on both grid sizes, and Beginner is deliberately not among them. ⛔ **The A/B below (a few givens vs. recalibrate `TierTable._byRung`) is therefore MOOT FOR v1 — not pending, not deferred, and not to be worked on.** The `Beginner is unreachable givens-free` documented-gap test's flip trigger **does not fire in v1**; the test asserts today's real behaviour and stays as it is. ⚠️ **The evidence CONFIRMS the tier is unbuildable givens-free; it does NOT reopen the question** — Beginner is out of v1 regardless of what a future rung ladder could reach. ⭐ **THE EVIDENCE IS NOW THREE INDEPENDENT POPULATIONS DEEP** — 9×9 givens-free (1,364 uniques), the 9×9 givens sweep N=0–16 (2,030), and 6×6 givens-free (85): **3,479 uniques, zero Beginner.** **That evidence made the question sharper; ROHAN'S CALL ANSWERED IT.** ⚠️ **The documented-gap test's flip trigger is the `TierTable._byRung` recalibration** — not the givens decision, which landed at N=12 without flipping it — **and that recalibration is MOOT for v1**, so the trigger does not fire. If Beginner is ever revived post-v1, it is a `TierTable._byRung` question and not a givens one.
- **PUBLISHING ENTITY — CONTRADICTION, needs Amit's confirmation.** The Killer spec names the publisher as **"Splendid Films Incorporated, trade name Splendid Media"** — a *different* legal entity from Splendid Sudoku's **"The Golden Girl, LLC"**. Rohan's current read is that it is the **same entity** as Splendid's publisher (which is why the `com.sarus` bundle namespace was reused). **These cannot both be current — one is stale.** This is Amit's to resolve, and it affects: store accounts (same vs new Apple/Play org), DUNS, app-ads.txt host, AdMob account. **Do NOT assume Killer inherits Splendid's store accounts until confirmed.** Bundle IDs are `com.sarus.*` on the same-entity assumption; if that's wrong, renaming is painful (touches `project.pbxproj`), so confirm early.
- **Store accounts / verification** — whatever Splendid's launch is gated on (org verification, company website going live for app-ads.txt hosting) likely applies here too, but only if it's the same entity. Front-load engine work (entity-agnostic) while this resolves.
- **Audience** — Killer's mathematical demands make it inherently adult/teen; positioning 13+ (general-audience, standard AdMob config) is both honest and simpler. Confirm with Amit before building the ad layer.
- **Remove-Ads IAP price** — Splendid set $2.99. Confirm the same for Killer.
- ✅ **RESOLVED BY THE GIVENS SWEEP — the Easy pool line is BUILDABLE at N=12 givens (~1:1 rows per keeper); Easy has since been raised to 4,000, FINAL (Rohan).** Read the givens-sweep section above for the scored result; the entry below is kept because it is the reason the sweep exists and it still states the standing Beginner question correctly. ⚠️ **BEGINNER remains unresolved and is NOT a givens question** — 0% at every N up to 16. **(HY stage 2) — EASY AND BEGINNER WERE UNREACHABLE GIVENS-FREE AT 9×9, and the agreed Easy = 1,500 pool line** *(the volume as it stood then — now 4,000, final)* **was therefore IN QUESTION.** Zero Easy and zero Beginner keepers from **12,000 candidates and 1,364 uniques**, across all three cage-size profiles; **nothing solves below rung 3**, so both tiers are structurally empty rather than merely rare (`spike/results/hard_yield.md`, commit `b5c83b5`). Same levers as the 6×6 Beginner item below, and the same reason it is not an engineering call: it decides the difficulty floor the app ships. ✅ **SHAPE DELEGATED TO ROHAN BY AMIT, AND THE DIRECTION IS CHOSEN: GIVENS, FOR THE EASIER TIERS ONLY.** Not a whole-pool rescue — **Medium and Hard need no givens and must not get any.** Per-tier givens counts to be set by a **MEASURED SWEEP**, not picked. ⚠️ **AND THE SWEEP MUST MEASURE GENERATION YIELD, NOT ONLY TIER MAPPING — including the cost of the uniqueness-preserving DIG.** Adding givens means digging, and every candidate dig is its own uniqueness question: a given must be placed so the puzzle **stays uniquely solvable**. **GRADEABLE ≠ GENERATABLE-AT-RATE.** Knowing that *k* givens maps to Easy says nothing about how many attempts it costs to produce one, and the dig may carry its own PG0-style budget-resistant tail — **the same shape of surprise that has now bitten this project twice.** A sweep reporting only the tier mapping would license a plan on half the evidence. **No Expert in v1.** ✅ **DISCHARGED: the sweep ran as its own reviewed work and the counts are now MEASURED — N=12 for Easy. Everything from "Per-tier givens counts to be set" onward in this entry is the ORIGINAL charge, preserved to show what was asked for; it is not outstanding work.**
- **BEGINNER IS UNREACHABLE WITHOUT GIVENS — a product decision, not a tuning problem.** Measured in step 7, not predicted. Beginner means `hardestRung <= 1`: cage-combination math **alone** completes the whole grid. On a givens-free board that essentially never happens — rung 1 narrows candidates, then *something has to place a digit*, and placing is rung 2. **Evidence** (6×6, seed 7, full budget of 5 solved grids × 200 partitions): **345 puzzles were unique AND deduction-solvable, and ZERO graded Beginner** — 185 Medium, 152 Easy, 8 Hard. Easy, Medium and Hard all generate fine; only Beginner is empty. Two resolutions, and the choice is **Amit's** because it decides the difficulty floor the app ships:
  - **(A) Beginner gets a few givens.** CLAUDE.md already anticipates this ("no givens, or few, Beginner-only"). Keeps technique-based tiering honest and matches what real Killer apps do, but adds a givens code path nothing else in the engine has.
  - **(B) Recalibrate — rung 2 → Beginner, everything shifts up.** Cheaper (a `TierTable._byRung` edit, squarely T's territory) and the histogram supports it, since rung-2 puzzles are plentiful. But it redefines every tier, and it arguably papers over "make easy puzzles easy" as "redefine easy."

  ⛔ **MOOT FOR v1 — THE YES/NO LANDED: v1 SHIPS NO BEGINNER (Rohan's call, recorded; see the resolved item above).** This is no longer "may be moot pending an answer" — the answer is in. This A/B remains correctly stated and its evidence stands, and it is retained as the record of a decision v1 does not need. ⛔ **Spend NO engine time on either resolution.** It becomes live again only if Beginner is revived post-v1.

  Whichever is chosen is **its own commit with its own review** — not folded into T's calibration. **Commit R2 lands WITHOUT Beginner working**: its Beginner tests become a documented-gap test asserting today's real behaviour (`GenerationFailure`), which flips when this decision lands. Sits alongside the rung-6 / 9×9-Expert scope item as the second launch-scope difficulty question.

---

## Ad model (core — identical shape to Splendid, which is device-verified)

Reused wholesale from Splendid (device-verified there). Formats at launch:
- **Banner** — menu/home and results screens only. NEVER adjacent to the board or number pad (mis-taps, crowds cage-sum labels).
- **Interstitial** — natural breakpoints only (after completing/abandoning a game). NEVER mid-puzzle. Frequency-capped (~1 per 2–3 min; none on first session/game).
- **Rewarded (opt-in)** — extra hints, unlock the combination helper for a session, or "check my grid." The highest-value, least-intrusive format.

**Remove-Ads IAP** — one-time, permanently disables banner + interstitial; rewarded remains opt-in. Securely validated (StoreKit 2 / Play Billing token verify) — a client-side boolean is trivially defeated. Restore Purchases required by Apple.

Killer's longer, more cognitively loaded sessions make interruptions MORE costly than classic Sudoku — cap aggressively, lean on rewarded. If an ad fails to load, proceed silently — never surface an error. UMP consent + ATT integrated from the first build.

---

## Stats model (core)

Per **difficulty level** AND separately per **grid size** (a 6×6 Hard time is not comparable to a 9×9 Hard time). Best completion time and success % per level+size.

- A game counts as **started** on the first digit entered (not on opening the puzzle).
- A game counts as **success** when completed correctly; abandoning or starting a new game without finishing counts against success %.
- **Helper-assisted games (combination helper) COUNT toward best time** — the helper is core to Killer, so excluding helper-assisted games would exclude nearly everything. **Only explicit HINTS disqualify a record.** (Note: this is the OPPOSITE nuance from Splendid, where hints were later made non-disqualifying too — but here the combination helper is the thing that must stay eligible; explicit hints are the disqualifier. Confirm the exact hint/helper stats rule with Amit as it's built.)

---

## Testing rule (IMPORTANT — read before running any test)

- **Engine tests:** run with **`dart run --enable-asserts test/<file>.dart`** in the **FOREGROUND only**. `--enable-asserts` is required — plain `dart run` strips asserts, silently passing assert-based tests that should fire.
- **NEVER use `dart test`** for the engine — its harness stalls between tests on this machine (a harness bug, not a code bug). `dart run` on the test file executes the suite directly and reliably.
- **Never background test processes / never poll output files in loops** — that spawns stray dart VMs that pin CPU and produce phantom "hangs." One blocking run at a time. If a run appears to hang: check `ps aux | grep -i dart | grep -v grep` and `pkill -9 dart`, or time the suspect call in isolation.
- **Flutter smoke test** (`app/test/widget_test.dart`, once the app has real screens): `flutter test` works fine for widget tests; the `dart run` / no-`dart test` rule applies only to the engine package. The smoke test is the ONLY test that imports `main.dart`, so it is the only thing that actually **LINKS** the plugins — run it before every commit that touches dependencies, not just when its own subject changed. A green `flutter analyze` is not evidence the app links.

---

## Platform & technical baseline

| Item | Requirement |
|---|---|
| iOS target | iOS 16+ |
| Android minSdk | Inherited from Flutter default (24 / Android 7.0). A floor that lives only in a doc is not a floor — if a higher minSdk is wanted, write it into `build.gradle.kts`. |
| Android target/compile SDK | 36 (Flutter default; API 36 required for new Play apps from Aug 31 2026 — confirm at build time). |
| Orientation | Portrait primary (tablet/landscape is Part 2) |
| Offline | Core gameplay fully playable offline. Ads simply don't load offline and must NEVER block or degrade play. |
| Persistence | Local on-device: game state (incl. cages), settings, stats, Remove-Ads status |
| Screen support | Scale cleanly from iPhone SE up to large phones, both 6×6 and 9×9, without cramping cage-sum labels |
| Ad SDK | Google AdMob (mediation is Part 2) |
| Consent | Google UMP (GDPR) + Apple ATT on iOS |
| Analytics | Firebase Analytics + Crashlytics |
| iOS build SDK | iOS & iPadOS 26 SDK or later (Apple enforcement since Apr 28 2026) |

Killer-specific analytics worth capturing (informs generator tuning — the biggest product risk for a variant this technical): which cage configurations correlate with abandonment, and time-to-first-digit per difficulty.

---

## Conventions

- Engine (generation/solving/validation/cage logic/combination math) is pure Dart, grid-size aware, and unit-tested independently of UI — especially the unique-solution guarantee and the technique grader.
- Architect game state to **serialize cleanly, cages included** — enables auto-save (Part 1) and cloud sync (Part 2) without rework.
- Keep ad and IAP code isolated behind interfaces so "Remove Ads" state and future mediation wire in easily (copy Splendid's `AdService` / `adsRemoved` / consent seam pattern).
- Integrate UMP + ATT correctly from the first build; retrofitting is painful and risks rejection.
- Compute combinations; never hardcode them. Grade by technique; never by clue count. (Restated here because they are the two easiest invariants to violate under time pressure.)

---

## OUT OF SCOPE (Part 2 — do not build unless explicitly asked)

Recognized and deferred, not started: Daily Killer Challenge and streaks, extended stats, achievements, difficulty progression; themes/dark mode/cage-tint palettes, expanded sound/haptics, cage-completion animation, customizable input layout; account & cloud sync, cross-device continuity; interactive tutorial, technique hints ("why", not just "what"), combination reference cheat-sheet; leaderboards, head-to-head races, shareable result cards; Killer variants (Killer-X, Greater-Than, zero-cage), classic Sudoku mode, 6×6 packs; ad mediation and A/B testing; VoiceOver/TalkBack (cage announcements), localization, deeper analytics.

If any of these come up, confirm with Rohan before building — deliberately deferred to protect the MVP timeline.

---

## Decisions

1. **Separate standalone app, new repo.** NOT part of Splendid Sudoku. Splendid is DONE and not reopened.
2. **Reuse by copy-adapt into this repo, NOT a shared package.** Extract a shared core later (after both ship) only if ongoing churn justifies it.
3. **Engine built FIRST, headless, pure-Dart, fully unit-tested** — no Flutter/UI until the engine is complete, exactly as Splendid's engine was built.
4. **Difficulty is technique-based** (hardest technique reached via the pure-logic solver), not clue count — Killer's core difficulty story, and a deliberate departure from Splendid's clue-count difficulty proxies.
5. **Publishing entity is UNCONFIRMED** (see Open items for Amit) — bundle IDs use `com.sarus.*` on the same-entity assumption, pending Amit.
