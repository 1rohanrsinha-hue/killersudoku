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
- **COUNTED-PHRASE SWEEP before committing a docs edit that adds to a counted block.** A header like "two corrections", "four seams" or "three decisions" is a claim about the list beneath it, and adding an item silently falsifies it. This actually happened in Commit S-c1a: a third bullet was added to `SOLVER_DESIGN.md` §4.1's *"AS BUILT (Commits H and R2) — **two** corrections"* block, and the header was caught only because that one chunk got a second look the other fourteen did not.

  ```
  grep -rnoiE '\b(two|three|four|five|six|seven|eight|nine|ten) (corrections|seams|decisions|gates|reasons|consequences|axes|resolutions|mechanisms|options|layers|tiers|rungs|steps|halves|places|sites|constraints|assertions|tests|checks|hypotheses|sets|clauses)\b' CLAUDE.md docs engine/lib engine/test
  ```

  ⚠️ **This is a CLAIMS-SURFACING sweep with a MANUAL verdict — NOT a pass/fail grep like the `default:` containment check, which either is or is not comment-only.** It surfaces **~40 candidates repo-wide** on the widened list (~22 on the narrow one it shipped with), of which **more than half are not claims at all** — ~10 self-hits from this rule's own examples plus ~13 prose facts that count nothing (`five tiers`, `two places`); the counted-list headers among them must be checked by eye. Its value is that it converts an unbounded re-read into a bounded checklist — the expensive part was never counting the bullets, it was noticing the header existed.

  ✅ **THE AUDIT HAS NOW RUN, at Commit S-c2b.** This rule used to say the ~11 standing headers were unverified and owed their own pass. That pass happened — as Step 1 of S-c2b, before any edit — and **all 16 genuine counted headers checked out**, `SOLVER_DESIGN.md` §4.1's *"three corrections"* explicitly among them. Exactly one imprecision surfaced, and it is recorded in OWED below rather than fixed in a reconciliation commit.

  🙃 **The sweep flags its own examples** — the phrases quoted in this very rule (`two corrections`, `four seams`, `three decisions`, `five tiers`, `two places`) match it, adding ~10 self-hits. Found by running the sweep as its first exercise, and left as-is rather than reworded around: the examples earn their place, and knowing about the self-hits costs one sentence while chasing them would cost the rule its readability. This subsection itself carries **no** counted header, so there is nothing here for the sweep to validate.

  📐 **WIDENED at Commit S-c2b, and the result is worth stating precisely — three independent facts:**

  1. **WIDENING.** Five nouns added: `assertions|tests|checks|hypotheses|sets|clauses`. `places` and `sites` were **already** covered — the brief that proposed the widening assumed otherwise, and grepping the real list rather than trusting the description is what caught it.
  2. **YIELD: 8 newly-visible hits, ZERO defects among them.** The widening bought **COVERAGE, not BUGS.** Recorded explicitly because silence would let a future reader conclude the narrow list had been hiding defects. It had not. (The one real imprecision standing in the repo — see OWED below — was *already* visible to the shipped list.)
  3. ⚠️ **BLIND SPOT: the grep is LINE-BASED, and that defeats wrapped claims EVEN WHEN THE NOUN IS COVERED.** Demonstrated, not theorised: Commit S-c2a wrote *"load-bearing in three / places"* across a line break and the sweep missed it entirely — on `places`, a noun it had covered since Commit 07c8231. **Widening does not touch this class at all.** At 80-column comments a wrapped counted phrase is the common case, not an edge case. Fixing it needs `-z` or a preprocessing pass, which makes the rule too awkward to run casually — so it is recorded as a **KNOWN LIMITATION and is NOT scheduled as future work.** ⚠️ **This sweep is not, and will not be, complete.** It is a claims-surfacing heuristic; a clean run means "nothing single-line was caught", never "every counted claim is correct".

  ⚠️ **TWO FURTHER BLIND SPOTS, found by the S-c3 orientation audit — and the lesson is NOT "add more nouns".** Both are the same shape as the line-wrapping one above: the noun IS covered, and the grep is defeated by what sits around it.

  - **ADJECTIVE INSERTION.** `three copy mechanisms`, `two DERIVED queries`, `TWO independent axes` — one word between the number and the noun defeats the pattern completely. The audit found **7** such headers across `CLAUDE.md` and `TRANSFER_MANIFEST.md` and verified **all 7 CORRECT**, so like the S-c2b widening this bought COVERAGE, not BUGS.
  - **STALE STATUS CLAIMS IN PROSE — the widest surface of the three, and the one that keeps biting.** `Still ahead in S–T:`'s *"S-a, S-b and S-c1a have landed"* was stale by two commits and is fixed in this commit. It carries **no counted noun and no commit-name pointer**, so neither this sweep nor the bare-`S-c2` grep could ever have seen it. **S-c2b's sweep ran clean and was RIGHT to** — the defect was simply outside its reach, and reading the clean run as "the docs are consistent" is the actual trap.

  🛑 **DO NOT BUILD A GREP FOR EITHER.** Widening the noun list again, adding an optional adjective slot, or inventing a status-claim pattern all treat the sweep as though it were converging on completeness. It is not, and the ⚠️ above already says so. **The sweep is a heuristic. The real defect class is "an edit that is locally correct while a claim elsewhere goes stale", and the only reliable control for it is re-reading what the edit is a claim ABOUT.** This was the **SIXTH consecutive instance** of that class, and the previous five were each caught by tripping over an instance rather than by grepping the class.

---

## Engine build status (pure-Dart package in `engine/`)

**IN PROGRESS — steps 1–6 of 8 complete; step 7 UNDERWAY (P–R2, S-a, S-b, S-c1a, S-c1b, S-c2a landed; S-c3, S-d and T ahead). The engine GENERATES — 6×6 Easy/Medium/Hard at usable speed, unique by verification and graded to the requested tier. It ALSO generates a 9×9 correctly but too slowly to serve — a single givens-free uniqueness check runs seconds (measured in S-b; the SAFETY NET is S-c1a, characterized in S-c2a, and the perf fix is S-c3). It has no pre-generation pool or isolate (step 8), and cannot produce Beginner (see Open items for Amit).** Package renamed `engine` → **`killer_engine`** and the `dart create` scaffold cleared from `lib/`, `test/` and the pubspec description — but **`engine/README.md` and `engine/CHANGELOG.md` are still verbatim boilerplate** (OWED below). All code is headless pure Dart with unit tests; nothing depends on Flutter.

Step numbering below is **`docs/TRANSFER_MANIFEST.md`'s build sequence** (8 steps), which is the authoritative ordering — not the older 5-item list this section used to carry. `docs/SOLVER_DESIGN.md` is the paper design governing steps 3–6.

**Done:**
1. **Grid config** (`GridConfig`) — immutable geometry: box shape → size, digits, box index/origin math, `regionSum`, plus region enumeration (`cellsInRow`/`cellsInCol`/`cellsInBox`, `rows()`/`cols()`/`boxes()`, flat `regions()`) for the Rule of 45. Parameterized 6×6 / 9×9. — `0e248a7`
2. **Board + cage model + serialization** — `Board` (classic row/col/box only; `peersOf` deliberately cage-free), `Cage` (immutable, canonical cell order, sum bounds derived from `config.digits`), `KillerPuzzle` (cages + board + nullable solution, `cageOf`, `coversAllCells` / `isCompletePartition` generator gates), and versioned JSON `toJson`/`fromJson` (`schemaVersion`, `boxRows`/`boxCols` not `size`). **Only `KillerPuzzle` serializes — `Board` has no `toJson`, so a cageless save is not expressible** (invariant #5 enforced by the type system). Deserialization validates via `FormatException`, never asserts (release AOT strips asserts). — `c0fdddf`, `86acee5`
3. **Unit abstraction + candidate core** — `Unit`/`UnitKind` (row, column, box, cage) as the pure no-repeat abstraction, with `KillerPuzzle.allUnits` / `unitsOf` / **`unitPeersOf`** (the Killer-aware peer set; `Board.peersOf` is the classic one and the names are kept distinct on purpose). `CandidateGrid` is the propagation core: `Set<int>` per cell, `place`/`eliminate` walking `unitPeersOf` so all four unit kinds propagate. — `1c2c61c`, `e16d249`

4. **Killer-aware uniqueness (the keystone)** — `CageSumRule` supplies the minimal sum predicate: EXACT at cage completion (this is what makes the solution count correct) plus sound interval pruning over the availability-narrowed digit set (`config.digits` minus digits already spent in that cage — never `Cage.minSumFor`/`maxSumFor`, which bound by raw cage size). `KillerSolver.countSolutions` is branch-and-count over a `Board`, mutate-in-place with undo-on-backtrack, short-circuiting the instant a second solution is found. (It returned an `int` with a `limit` parameter until **Commit S-c1a**, which replaced both with the sealed `SolutionCount` verdict and a node budget — see the S-c1a note below.) Its single legality gate `_isLegalPlacement` applies BOTH no-repeat (via `unitPeersOf`, all four unit kinds) AND cage sums (via `CageSumRule`) — invariant #1. Deliberately does NOT use `CandidateGrid` (no undo/trail; per-node copies would be the expensive path). The classic solver is deferred to step 7, so "no classic propagation reachable" is structurally true, not true-by-inspection. — `c91bb61` (Commit G), `0b9b0ed` (Commit H)
5. **Inherited technique rungs — rewired to the unit list.** `Technique` abstraction (`name` + `apply(CandidateGrid) → bool`; carries no rung index and no tier — ordering and rung→tier belong to the ladder). Rung 2: `NakedSingle` (cell-local), `HiddenSingle`. Rung 4: `NakedPair`, `HiddenPair`, `PointingPair`. Splendid's three inline sweeps per technique are gone; the naked family sweeps `allUnits` UNFILTERED (valid on cages — needs only no-repeat), the hidden family filters on `Unit.holdsEveryDigit` (pigeonhole, invalid on incomplete cages), and `PointingPair` reads `GridConfig` box×line geometry directly and never touches `allUnits`. Every rung that places a digit guards on `board.isEmpty`. — `a1f06a6` (Commit I), `926b38e` (Commit J)

✅ **The cage-as-fourth-unit claim is DEMONSTRATED on both sides, not asserted.** Exclusion: Commit I's `HiddenSingle must NOT fire on a partial cage` — a 2-cell cage summing to 3 with digit 3 cornered in one of its cells, where a naive `allUnits` sweep writes a forbidden digit. Inclusion: Commit J's KEYSTONE — a naked pair firing through an L-shaped cage that crosses a box boundary, where the locked pair `(0,2)`/`(1,3)` shares **no row, no column and no box**, so the cage is provably the only unit holding both and nothing else can explain the elimination. Both traps carry controls proving the technique still fires on complete units in the same grid, so a passing result cannot mean "inert".

6. **Fresh Killer rungs + the grader.** Rung 1 — `CageCombinations` (the combination engine: digit-sets COMPUTED from `config.digits` + size + target by increasing-index DFS, survival by PRESENCE + PER-CELL, **no `sum → digits` table and no memo cache**, invariant #2) + `CageMaskElimination` (per cage, mask = union of surviving combinations, eliminate outside it; iterates `puzzle.cages` for the SUM, eliminates only, one cage per `apply()`). Rungs 3 & 5 — `RegionSum` (pure Rule-of-45 primitive: containment via `.every(region.contains)`, innie/outie by disjoint-bucket accounting) wrapped by `RuleOf45SingleRegion` (rung 3, single region) and `RuleOf45MultiRegion` (rung 5, unions of 2–3 adjacent parallel lines, target `k × regionSum`; soundness is `RegionSum`'s `|unknowns| == 1`, NOT a coverage precondition; capped at k=3, deferred cases documented). Both read `GridConfig` geometry, never `allUnits`. **The grader** — `Grader` composes rungs 1–5 cheapest-first, break-and-restart to a fixpoint, tracking hardest-rung-fired as a **RUNNING MAX** (not last-fired — cheap rungs resume after a hard one); result `Solved(hardestRung, board) | Stalled | Contradiction`, where `Stalled` (no progress, unsolved = needs guessing) is the generator's reject signal. `TierTable` maps rung → `Difficulty` as DATA (the 6×6 Expert cap is one table entry), grades on a `CandidateGrid` COPY (non-destructive), difficulty = hardest technique REQUIRED (invariant #3, zero clue count). The feedback loop (cells↔combinations, §1.3) emerges from the fixpoint's monotonicity, so `CandidateGrid.eliminate`'s documented hook stays deliberately **unused**. — `fe6afd4` (K), `73ae345` (L), `f4c8604` (M), `b821dfb` (N), `64561a3` (O)

✅ **THE ENGINE IS NO LONGER INERT — as of Commit L.** Until rung 1, every technique deduced **nothing** on a real puzzle: a generated Killer puzzle has no givens, so every cell starts with every digit and no single, pair or pointing pair can fire. Rung 1 narrows cage cells from **cage sums alone on an empty board**, which is what seeds everything above it. `killer_techniques_test.dart`'s `narrows a locked cage on a givens-free grid` asserts the before-state as well as the after, so it proves the narrowing is rung 1's doing and not something the constructor already did.

**Current front — step 7: the generator.** **P, Q, R1, R2, S-a, S-b, S-c1a, S-c1b and S-c2a have landed; S-c3 (propagation — the perf fix), S-d and T are ahead.**

✅ **THE ENGINE GENERATES — 6×6 at usable speed; 9×9 correctly but too slowly to serve (S-c3).** `KillerGenerator.generate` runs the full pipeline — solved grid → cage partition → uniqueness → grading → tier match — and returns a puzzle that is unique by verification and of exactly the tier requested. On 6×6 that is fast. On 9×9 it is **correct but not yet servable** — a single givens-free uniqueness check runs seconds (measured in S-b; see the 9×9 bullet below and the PERF note in engine implementation notes).

⚠️ **What that does NOT yet mean — the marker cut both ways, so read the replacement carefully.** For four commits this section said "cannot generate a puzzle". That is now false and has been retired deliberately, not quietly; but deleting it outright would overstate the progress as badly as keeping it overstated the gap. The narrower truth:

- **On 6×6, only three tiers.** Easy, Medium and Hard generate. **Beginner does not** — unreachable givens-free, pending the Amit decision (see Open items). A documented-gap test pins that reality rather than hiding it.
- **9×9 generates CORRECTLY but too slowly to serve — the givens-free cost question is now ANSWERED (S-b), and the answer is "too slow".** A real givens-free 9×9 generates and verifies unique, but a single `countSolutions` on it runs **4–22 s** (the branching search, not uniqueness exhaustion — see the PERF note in engine implementation notes). **S-c1a landed the per-call budget half — a SAFETY NET, not a speed fix: it converts an unbounded call into a bounded rejection and does not make 9×9 affordable.** The `perf smoke (9x9 generation)` group is therefore still committed **SKIPPED**, now pending **Commit S-c3** (propagation — the speedup), which un-skips it. This is no longer "genuinely open" — it is measured and parked.
- **No pool, no isolate.** Every call generates synchronously on the calling thread. The pre-generation pool on a background isolate (invariant #8) is **step 8** and does not exist.
- **9×9 Expert cannot be generated at all** — it needs rung 6, which is unbuilt. It fails fast and by name rather than looping.

| Commit | What | Status |
|---|---|---|
| **P** | `SolvedGridBuilder` — seeded randomized backtracking to a full valid classic grid, plus the classic-solver containment seams | ✅ landed |
| **Q** | `CagePartitioner` + `CageSizeProfile` — seed-and-grow over the solved grid. The genuinely novel piece, no Splendid analog | ✅ landed |
| **R1** | `TierTable.rungsFor` + `Grader.implementedRungs` — the derived INPUTS to the unsatisfiable-tier pre-check. No loop | ✅ landed |
| **R2** | `KillerGenerator` — the generate → verify-unique → grade loop itself | ✅ landed |
| **S-a** | GENERATED hard puzzle + rung-5 ablation — real hard-rung grading discharged | ✅ landed |
| **S-b** | 9×9 perf smoke, first real 9×9 — landed **SKIPPED**, surfaced the branching-search perf finding | ✅ landed |
| **S-c1a** | The SAFETY NET: sealed `SolutionCount` verdict + per-call node budget. Bounds a call; does NOT speed it up | ✅ landed |
| **S-c1b** | The generator invariant suite — `SearchAbandoned` is rejected, and NO path accepts it. Test-only; mixed-budget leak test proves an accepted puzzle is still unique while abandonment demonstrably occurred | ✅ landed |
| **S-c2a** | The CHARACTERIZATION: five sets over one solved grid. Answer — **there is no driver.** One regime ~114k–≥600k nodes; the 165-node fixture is a lone outlier 700–3600× below it | ✅ landed |
| **S-c3** | **PROPAGATION.** Basis: the **µs/node clause and the absolute arithmetic**, NOT the decision rule as a whole — its node clause is UNINFORMATIVE (a ratio against an outlier; a representative ~10,000-node baseline would have put C at 11× and FAILED it). Generated partitions are **3.8× CHEAPER per node** than the fixture (27.7 vs 104.1 µs), so the constant-factors branch fails at 0.27× against a ≥5× threshold. ~114k × 27.7 µs ≈ **3.1 s/call vs a ~50 ms target** — ~60×, and it must come from visiting ~60× FEWER NODES. **Also owns the `SolverBudget.standard` retune** (see impl notes) | ⬜ next |
| **S-d** | Partition quality (fewer non-unique 9×9 candidates) — S-c2a has now measured. **S-c1a observation:** per-call cost tracks partition structure and tier profile, NOT attempt volume — the *widest* sample peaked *lower* (Beginner, 3567 max over 1000 attempts) than the narrowest (Hard, 9042 max over 152) | ⬜ |
| **T** | Tier calibration against the generated pool | ⬜ |

⚠️ **THE CLASSIC SOLVER NOW EXISTS — containment is ACTIVE, no longer true by deferral.** Through Commit O, "no classic propagation is reachable from the Killer paths" held because no classic solver had been written. `SolvedGridBuilder` ends that. It is cage-blind by design and correct for its one job (a solved grid predates any cage), and it is contained by four seams — strongest first:

1. **Signature.** `SolvedGridBuilder.build` takes only a `GridConfig` and a `Random`, and the file imports only `board.dart` / `grid_config.dart`. It cannot *see* a `Cage`, so it cannot be handed one. Compiler-enforced — the primary guarantee.
2. **No classic counter was ported.** Splendid's classic `countSolutions` was deliberately left behind; only `KillerSolver.countSolutions` exists, so there is nothing classic to call by accident.
3. **Not exported** from `engine.dart`. Only the generator will import it, by naming `src/` explicitly — as `solved_grid_builder_test.dart` already must. Commit Q took the barrel from 15 to 17 exports (`CagePartitioner`, `CageSizeProfile` — public API the generator and app layer will both use); `SolvedGridBuilder` is still not among them. **The count moves, the seam holds** — and the distinction is the point: what the app may legitimately call gets exported, the cage-blind solver does not.
4. **Classic primitives confined.** `Board.peersOf` / `Board.isValidPlacement` execute only in `board.dart` and `solved_grid_builder.dart`; every Killer path uses `KillerPuzzle.unitPeersOf` instead. The deliberately distinct naming is what makes that check decisive.

**Re-run this containment check whenever the solver, generator or unit code is touched** (comment lines stripped, so only executable uses show):

```
grep -rn "countSolutions" engine/lib
grep -rn "SolvedGridBuilder" engine/lib
grep -rn "peersOf\|isValidPlacement" engine/lib | grep -v unitPeersOf | grep -vE ":\s*(///|//|\*)"
grep -rn "unitPeersOf" engine/lib | grep -vE ":\s*(///|//|\*)"
grep -rn "default:" engine/lib
grep -rn "SearchAbandoned\|GeneratedPuzzle(" engine/lib
git diff --stat de61f3b -- engine/lib/src/cage_partitioner.dart engine/lib/src/cage_size_profile.dart
```

⛔ **FROZEN THROUGH S-c3d — the `git diff --stat` line must print NOTHING.** `cage_partitioner.dart` and `cage_size_profile.dart` must not change for the duration of S-c3. Seeded `Random` streams through `CagePartitioner` feed **both** `solver_golden_corpus_test.dart`'s Section 2 **and** `characterization_9x9_test.dart`'s sets B and C, so editing either file redraws those partitions and **VOIDS every before/after comparison in the series — not degrades, voids.** Full argument and the `de61f3b` baseline itself are in Commit `8a71fde` (S-c3a). **Delete this note at S-c3d**, once the last after-run has been taken.

⚠️ **`default:` is new in S-c1a and it must stay COMMENT-ONLY.** `SolutionCount` is sealed so the compiler forces the generator's uniqueness switch to handle `SearchAbandoned`; a `default:` or `_` arm anywhere would silently restore the hazard the sealed type replaced — an undecided search swept in with the decided ones.

🔁 **The `SearchAbandoned` / `GeneratedPuzzle(` line is new in S-c1b and it DUPLICATES what `killer_generator_test.dart` section H already pins — deliberately, not by oversight.** Expect exactly two facts: `SearchAbandoned` has ONE executable occurrence outside `killer_solver.dart` (the generator's arm, containing `stats.abandoned++` and `continue`, with **no `return`**), and `GeneratedPuzzle` is constructed at exactly ONE site, nested inside `case Solved(...)` inside `case UniqueSolution()`. Section H asserts both behaviourally; this grep is belt-and-braces, and the reason for keeping both copies is that **this block is re-run whenever solver, generator or unit code is touched, and the test comments are not.** A later reader tidying one copy should know the other exists and is intentional.

🧩 **Cage partitioning is DONE (Commit Q) — and it is PURE PARTITION.** No solver, no grader, no uniqueness anywhere in it. `cage_partitioner.dart` imports no solver, grader or puzzle type, which makes that a structural guarantee rather than a claim, and it is exactly the boundary Commit R2 sits on top of.

- **`CagePartitioner.partition(config, solution, profile, rng)`** — seed a cage, draw a target size, annex orthogonal neighbours until full or hemmed in. Undersized cages are expected and fine. Returns `List<Cage>?`; **null is a CHEAP failure** (the singleton budget was blown) that costs R2's loop one attempt instead of aborting the request — deliberately the first and cheapest gate in the pipeline, before any uniqueness work.
- **No-duplicate-digit is an invariant BY CONSTRUCTION, not a post-hoc check.** `_frontier` is the single gate every annexation passes: a neighbour is eligible only if its SOLVED-GRID digit is absent from the cage. A duplicate is unrepresentable rather than rejected. Two consequences R2 relies on: cage digits are distinct, so the sum necessarily lands inside `Cage.minSumFor`..`Cage.maxSumFor` and **`Cage`'s constructor can never throw on a cage built here**; and the solved grid is by construction *a* valid filling — whether it is the ONLY one is R2's question.
- **`SeedPolicy` is a tunable PARAMETER**, `mostConstrained` by default (seeds at fewest-unassigned-neighbours, consuming holes first so cells strand into singletons far less often), `readingOrder` the swappable fallback. Same reasoning as tier-mapping-as-data. A test pins the default so a silent flip fails loudly, and another pins that the two policies actually diverge — a parameter that is accepted and ignored would otherwise pass everything.
- **Singletons: absorb, then cap-and-reject.** `_absorbSingletons` is fully deterministic (no rng; creation order, first eligible neighbour N,E,S,W) and merges only when no-dup holds, `maxSize` has room (re-read live), and connectivity survives — the last is automatic, since the host is found by walking the singleton's own orthogonal neighbours. Contiguity is invariant #7's requirement and absorb is the only step that could break it, so every cage is swept for connectivity in the tests.
- **`CageSizeProfile` BIASES; the grader DECIDES.** Nothing in the profile sets a tier — difficulty is the hardest technique the solution requires (invariant #3), measured in R2. The weights only make the requested tier likely enough that R2's loop terminates. **Two separately derived weight tables, never one scaled:** `_nineByNine` and `_sixBySix`, each carrying its arithmetic in-source. The 6×6 derivation, from `config.digits` rather than by analogy: 2-cell cages span 3..11 with four of NINE sums locking (3, 4, 10, 11 — proportionally more than 9×9's four of fifteen); sum 7 admits 1+6/2+5/3+4 and so narrows NOTHING; and **the cap is 4**, because a 5-cell cage covers 5 of 6 digits and is near-determined — the OPPOSITE role a 5-cell cage plays on 9×9.
- ⚠️ **Determinism discipline, and it must be preserved by anything editing this file:** every `rng.nextInt(n)` indexes a `List` built by a fixed-order scan (the profile's cumulative weight walk; `_frontier`, built from cage cells in insertion order × neighbours N,E,S,W; the seed `candidates` list from a reading-order scan). Sets are **membership-only** and are never indexed or iterated to make a choice, because `LinkedHashSet` order depends on insertion order — precisely the accidental order-sensitivity that would make attempt N of R2's loop irreproducible.

🔢 **R1 landed the pre-check's two DERIVED queries — inputs only, not the loop.**

- **`TierTable.rungsFor(difficulty, config)`** — every rung that grades to a tier. Computed by **inverting `tierFor`**, never by reading `_byRung`'s values: the 6×6 clamp lives inside `tierFor`, so a second reader of the raw map would re-implement the clamp and could drift from the forward mapping. `_byRung` is touched only for its KEYS. ⚠️ **Domain asymmetry** (documented at the definition and pinned by a test): `tierFor` is TOTAL via its `?? Difficulty.hard` fallback, so `tierFor(7)` answers Hard, but `rungsFor` enumerates keys only and so omits 7. It is the exact inverse **over rungs 0–6**, not over all ints. The test loops are bounded 0..6 deliberately — widening them fails on a test bug, not a code bug.
- **`Grader.implementedRungs`** — the instance's `ladder` rungs ∪ `{0}`. Derived from the ladder it was actually given, so an ablated ladder answers truthfully (what S's "this rung was REQUIRED, not merely fired" test needs). **Rung 0 is present but is NOT a ladder entry** — no technique carries it; `grade` can genuinely return `Solved(0, …)` when an already-complete puzzle satisfies `isSolved` before any technique is consulted. The set means "what can be REPORTED", not "what is implemented as a technique", and a test asserts that reachability so the inclusion is verified rather than assumed.
- **Machine-verified worked cases** against the shipped `_byRung`: 9×9 Hard `{5}` / Expert `{6}`; **6×6 Hard `{5,6}` / Expert `{}`** — which are ONE clamp seen twice, since rung 6's base tier (Expert, index 4) exceeds the 6×6 cap (Hard, index 3), simultaneously filling Hard and emptying Expert.
- ✅ **The two halves line up, and R2 now CONSUMES them.** Both Expert cases intersect to empty, every other tier is non-empty on both sizes, and 9×9 Expert flips to satisfiable the moment a rung-6 ladder entry exists — all pinned by tests. `KillerGenerator.generate` runs exactly that intersection as its first act.

⚙️ **R2 — the loop itself (`KillerGenerator`).** Solved grid → partition → uniqueness → grading → tier match, re-partitioning on any rejection, with one seeded `Random` threaded through the whole thing so attempt N is reproducible. `GeneratedPuzzle` carries the puzzle, the seed (drawn and RECORDED when the caller passes none, so a bug from a player's save is reproducible), the tier, the hardest rung, and `GenerationStats`.

⚠️ **VERIFY-BY-ABSENCE IS NOW LIVE, NOT DEFERRED — and this is the highest-review file in the engine.** `killer_generator.dart` is the FIRST file to import both the classic `SolvedGridBuilder` and the Killer-aware `KillerSolver`. Until R2, containment held partly because the two never met in one file. Verified by the standard grep set (see the containment block above), with one addition specific to this file: **`killer_generator.dart` must NOT appear in the `peersOf` / `isValidPlacement` results**, and it does not. `countSolutions` reaches exactly two places — `KillerSolver`'s definition and the generator's single call site, which passes a `KillerPuzzle` and therefore sees cages. The one classic call, `_builder.build(config, rng)`, sits at the top of the OUTER loop before any cage exists, above both gates. The barrel went 17 → 18 exports; `SolvedGridBuilder` is still not among them, and it is a `static const` PRIVATE field rather than an injectable constructor parameter, so a public API cannot hand the cage-blind builder to anything.

✅ **A green generator suite is ITSELF proof the uniqueness gate is cage-aware.** Every generated puzzle has an empty board, and a classic counter handed a givens-free grid finds a second solution immediately — so a cage-blind gate would reject every attempt and throw `GenerationFailure` for every seed and every tier. **The invariant-#1 trap here is a loud can't-generate failure, not a silent falsehood.** Belt-and-suspenders alongside the greps, never a replacement for them.

- **Cross-solver agreement is ENFORCED, not assumed.** The grader's completed board must equal the solved grid the cage sums came from. The two Killer-aware solvers do not share a core, so this is where their verdicts are checked against each other. A mismatch is an ENGINE BUG rather than a bad puzzle, so it throws `StateError` — deliberately not `assert`, which strips in release AOT.
- 🧾 **OWED (Commit S-c2b) — ONE counted-header imprecision, found by the audit that ran at S-c2b and deliberately left unfixed.** The audit itself is DONE (16 headers verified — see the Documentation subsection); what remains is this single item. `engine/test/killer_generator_test.dart`'s group (b) comment reads *"ONE starved run, shared by the group. The three tests below…"* — the group has **4** tests and exactly **3** reference `starvedMedium`; the fourth, `CONTROL`, builds its own unbounded generator and is genuinely not about that failure. So *"the three tests"* is precise and *"shared by the group"* is the loose half. **Suggested fix — `shared by the group` → `shared by three of this group's four tests` — NOTED, DELIBERATELY NOT APPLIED.** It predates Commit ea070c5 and nothing in the characterization touched it; folding an unrelated correction into a reconciliation commit is its own class of error.
- 🧾 **OWED (Finding #3, surfaced in S-c1a) — `NoSolution` from a generated partition is IMPOSSIBLE by construction, and the loop does not yet say so.** The solved grid the cage sums were computed from *is* a solution, so a `NoSolution` verdict there is an ENGINE BUG of exactly the same class as the cross-solver disagreement that already throws `StateError`. S-c1a deliberately folds it into the `notUnique` bucket alongside `MultipleSolutions`, because splitting them would change the histogram semantics S-b's finding is written against — a behaviour change with no bearing on S-c1a's subject. **Owed to a later commit, with its own review.** Recorded here and not only as a source comment, so it is discharged rather than rediscovered.
- 🧾 **OWED — `docs/TRANSFER_MANIFEST.md` needs an AS-BUILT pass. Four divergences, all predating S-c2, none urgent.** Its 8-step build sequence and its per-file risk classifications are **still correct and still authoritative** — the audit checked and says so explicitly. It also carries **zero commit-name pointers**, so nothing in it has rotted that way, and **nothing in it was falsified by the characterization** (it makes no perf, node-count or budget claim at all), which is why S-c2b was right to leave it untouched. What HAS drifted is four specific instructions the engine deliberately did not follow. Recorded rather than fixed because two of them interact directly with what S-c3 is about to build and would otherwise be corrected twice.
  - **`:60` — `short-circuit at limit=2` is a DEAD API.** S-c1a removed the `limit` parameter and replaced the `int` return with the sealed `SolutionCount`. `SOLVER_DESIGN.md` §4.1's correction 3 records exactly this; the manifest was simply not updated alongside it. The one unambiguously stale pointer.
  - **`:60` — the skeleton is described as `propagate/guess/recurse/count`.** §4.1's correction 1 retracted "propagate" as a description of what was built. ⏳ **Correct this AFTER S-c3, not before — S-c3 is what makes the word true.**
  - **`:74` — instructs extending elimination to shrink cage-combination possibilities (the cells↔combinations loop, `SOLVER_DESIGN.md` §1.3).** Deliberately NOT built: `CandidateGrid.eliminate`'s hook stays unused because the grader's fixpoint monotonicity converges to the same answer without cache-invalidation risk (see the `CandidateGrid` note above). It still reads as an outstanding instruction.
  - ⚠️ **`:86` — THE CONSEQUENTIAL ONE: its verify-by-absence check would FLAG CORRECT CODE.** It requires "every technique iterates the unit list, no residual inline three-unit sweeps". `PointingPair` deliberately reads `GridConfig` box×line geometry and never touches `allUnits`, and the hidden family filters on `holdsEveryDigit` — both correct, both would fail this check as written. **A review rule that fails correct code is worse than a stale instruction**, because it teaches the reviewer to override the rule. **Fix this one first if the pass is ever split.**
- 🧾 **OWED (open question, deliberately NOT resolved here) — the two docs disagree about where review effort goes.** `TRANSFER_MANIFEST.md:121` says steps 4 and 6 need the hardest review; the verify-by-absence note above calls `killer_generator.dart` (step 7) "the highest-review file in the engine". Both are defensible and neither is wrong on its own terms — **4 and 6 are where the invariants are ESTABLISHED, step 7 is where they first MEET.** Settle it in the as-built pass above; do not silently edit one to match the other.
- 🧾 **OWED (cosmetic, and a SEPARATE cleanup — explicitly not docs-reconciliation business):** `engine/README.md` is verbatim `dart create` boilerplate (`TODO: Put a short description of the package here`, `const like = 'sample';`) and `engine/CHANGELOG.md` is still `## 1.0.0 / - Initial version.` The package's `lib/`, `test/` and pubspec description are genuinely cleared — those two files are the whole of what the engine-build-status claim used to overstate.
- 📌 **Deliberate limitation, inherited by step 8:** a puzzle grading to a tier other than the one requested is rejected and re-partitioned — including a perfectly good Hard puzzle produced while Medium was asked for. Thrown-away work, and the right trade for a single-request API. A pool builder may well want "generate anything, file it under whatever tier it grades to" instead. **Recorded as a decision so step 8 inherits it rather than rediscovering it as a bug.**
- 🚧 **The Beginner documented-gap test lives in `killer_generator_test.dart`'s `Beginner is unreachable givens-free` group** — it asserts today's real behaviour and proves the MECHANISM rather than just the throw (budget fully exhausted, 300+ puzzles graded, every one above Beginner). **FLIP, do not delete:** it fails loudly when the A/B decision in Open-items-for-Amit lands, and its own failure message says so. That is the flip's named home in the code.

**Still ahead in S–T:** **S-a, S-b, S-c1a, S-c1b and S-c2a have landed; S-c3 is next.** S-a discharged real hard-rung grading (a GENERATED hard puzzle graded with a rung-5 ablation, seed *and* attempt count pinned). S-b ran the generation perf smoke — the first real 9×9 generation — and its answer was a genuine architectural finding, not a green checkmark: a single givens-free 9×9 `countSolutions` runs 4–22 s (the branching search, not uniqueness exhaustion), so the perf group landed SKIPPED. **S-c1a** built the safety net S-b's finding called for — a sealed `SolutionCount` verdict and a per-call node budget — and it bounds a call rather than speeding it up. **S-c1b** proved it (test-only, `killer_generator_test.dart` section H): a starved generator rejects every attempt, a 25-seed × 3-tier sweep never yields a puzzle, and the **mixed-budget** test — the only configuration in which an accepted-but-unproven puzzle could exist — shows abandonment demonstrably occurring (14 calls) while the accepted puzzle is byte-identical to the unbounded run and still verifies `UniqueSolution`. **S-c2a** then CHARACTERIZED the 9×9 cost before anything was optimised, and inverted the question: there is no driver, the 4–22 s calls are the normal regime, and the 165-node fixture is a lone outlier (see the discharged Finding #5 below). **S-c3** is the actual perf fix — **propagation**, on the strength of the µs/node clause and the absolute arithmetic rather than the decision rule as a whole; **S-d** is partition quality; **T** calibrates the tier boundaries, but only once **S-c3** makes a 9×9 pool affordable to build.

⚠️ **S-c2a CANCELLED the constant-factor work — CANCELLED, not deferred.** Memoizing `unitPeersOf` and rebuilding the MRV scan were S-c2's presumed content. They target **µs/node**, and generated partitions are already **3.8× CHEAPER per node** than the fixture they would have been measured against (27.7 vs 104.1 µs). There is no per-node fat to trim; the entire gap is tree size. Do not revive them as "cheap wins while we're in there" — they are aimed at the half of the product that is already small.

⚠️ **S-c1b WENT RED FIRST, and the wrong assertion was the test's, not the engine's.** Section H originally asserted `abandoned == attempts`, which was never true — not even before S-c1a — and failed at all three sites. See the pipeline-accounting note in engine implementation notes for the identity and the measured splits. Recorded because a green section H built on that assertion would have encoded a false model of the pipeline into the suite, and the next person to touch `partitionRejected` would have inherited a mystery.

📊 **An S-c1a measurement that belongs to S-d, not to the perf work (S-c3).** Across the calibration runs the *widest* sample peaked *lower* than the narrowest: Beginner's full 1000-attempt exhaustion topped out at **3567** nodes in a single uniqueness call, while Hard's 152 attempts topped out at **9042**. Per-call cost therefore tracks **partition structure and tier profile, not attempt volume** — which is a partition-quality signal, and partition quality is S-d's subject.

🔧 **The 9×9 Expert cage-size profile — a fenced claim caught FALSE and made true.** `CageSizeProfile._nineByNine` now carries a `Difficulty.expert` row (weights `[0,1,3,5,4]`, mean 3.92 — deliberately just above Hard's 3.77, since Expert's difficulty is rung-6 reasoning and not cage geometry; skewing bigger would encode "Expert = huge cages", the profile-DECIDES inversion). It fixes `CageSizeProfile.forDifficulty(expert, nine)` throwing `ArgumentError`.

⚠️ **Why this matters more than a missing table row:** fenced decision #3 below claimed the unsatisfiable-tier pre-check *"unlocks itself when rung 6 lands — no special-case edit"*. That was **asserted but FALSE**. With a rung-6 ladder injected, the derived pre-check correctly passed for 9×9 Expert and the loop then crashed on the missing profile. R2's rung-6-injection test caught it, and the fix makes the claim genuinely true — **the fence's entire value is catching exactly this, so it is recorded as caught-and-fixed rather than quietly repaired.** The decision STAYS fenced (rung 6 is still unbuilt), but the mechanism is now real rather than aspirational.

The Expert row is **present but not yet exercised by real generation**: 9×9 Expert stays unsatisfiable until rung 6 exists, so the row is proven only by profile-shape tests and the rung-6-injection path, never by a generated Expert puzzle. `_sixBySix` deliberately has NO Expert row and still throws — every 6×6 rung clamps to at most Hard, so a 6×6 Expert profile would describe a partition that can never be accepted. This was a Q-territory repair rather than an R2 landing — it changed no status marker of its own; R2 landed separately, immediately after.

🎉 **THE FENCE IS EMPTY — every planning-time promise for the loop is now real.** The "APPROVED IN PLANNING, NOT YET BUILT" block that stood here through Commits P, Q and R1 held four decisions. R2 built **all four**, and each is PROVEN by a test rather than merely present. That milestone is worth stating: nothing about the generator is aspirational any more. (The fifth decision from the original list, seed policy as a named strategy parameter, shipped earlier in Q.)

- **Gate order is CORRECTNESS, not a tuning knob — BUILT.** `KillerGenerator.generate` runs `GATE 1: UNIQUENESS` (`KillerSolver.countSolutions`) strictly before `GATE 2: GRADING` (`Grader.grade`), and the design comment says why in those terms: `Grader`'s verdict is only DEFINED on inputs pure deduction can complete, so on a non-unique puzzle it returns `Stalled` regardless of the cages. Reversed, a non-unique puzzle would be miscounted as "stalled" and the histogram would lie about which knob to turn. **Do not reorder.**
- **The failure surface is bounded in TIME — BUILT.** `GenerationLimits.maxDuration` trips `GenerationFailure` regardless of attempt count, alongside `maxPartitionAttempts` (200) × `maxSolvedGrids` (5), with the full `GenerationStats` histogram in the payload. ⚠️ **GUARANTEE BOUNDARY, and do not let the default read as more than it is:** this bounds the LOOP, not a single solver call. `maxDuration: 30s` is **not** a wall-clock ceiling — S-b confirmed a single call alone can blow past it.

  ✅ **THE PREDICTION WAS CORRECT, AND IT IS NOW BUILT — kept visible rather than overwritten.** This note used to read *"`KillerSolver` has no internal deadline, so worst-case overshoot is one `countSolutions` call… the fix is a node budget inside `KillerSolver`, not a change to the loop."* Every clause of that was right: S-b **measured** the overshoot at 4–22 s on a givens-free 9×9, and **S-c1a built exactly the predicted node budget** (`SolverBudget`, default 100,000 nodes). The old claim is recorded here rather than deleted because "this was predicted, then confirmed, then built" is worth more to a future reader than a bare statement of current state.

  **What is true now:** `KillerSolver` DOES have an internal bound, so the worst-case overshoot past `maxDuration` is one **budgeted** call rather than one unbounded one. The two bounds stay deliberately separate and answer different questions — `maxDuration` bounds how long the LOOP may spin, `SolverBudget` bounds how long ONE search may run — and **neither substitutes for the other.** `maxDuration` was not touched by S-c1a and must not be raised to paper over a per-call cost.
- **A structurally unsatisfiable tier fails fast — BUILT and PROVEN BY ORDERING.** `TierTable.rungsFor(difficulty, config)` ∩ `Grader.implementedRungs`; empty → `UnsatisfiableDifficulty`, above the clock, zero loop iterations. The ordering is proven structurally, not by timing: under `maxDuration: Duration.zero` the loop *would* fail on the clock, so Expert throwing `UnsatisfiableDifficulty` instead of `GenerationFailure` proves the pre-check ran first. ⚠️ **This claim was caught FALSE once** — see the Expert-profile note above — and the rung-6-injection test that caught it now passes.
- **The generator NEVER downgrades — BUILT.** A wrong-tier grade is counted in `GenerationStats.wrongTier` and discarded; there is no code path returning a tier other than the one requested, in either direction. An unsatisfiable request throws.

📌 **Step-7 obligations carried from step 6:**
- **Real hard-rung grading — DISCHARGED (Commit S-a).** `grader_test.dart`'s `a GENERATED hard puzzle REQUIRES its hard rung (ablation)` group grades a GENERATED 6×6 Hard puzzle (seed 7, 152 attempts, 11 cages, unique by construction) and proves rung 5 is **REQUIRED, not merely fired**: ablate it from the ladder and the same puzzle Stalls, because `Grader.grade` is break-and-restart so a hard rung only ever fires when every cheaper rung is exhausted. The ablated rung is DERIVED, not hand-picked (`TierTable.rungsFor(hard, 6×6) ∩ Grader.implementedRungs == {5}`), and fixture identity is pinned on seed **and** attempt count **and** cage count — the tripwire on the RNG stream, since the seed alone identifies a stream, not a puzzle. ⚠️ **Fragility, recorded not hidden:** the fixture sits at 152 of 200 per-grid attempts (76%); a future RNG-stream shift that pushes it past the budget makes `setUpAll` throw `GenerationFailure` and error the whole group with no `[discovery]` line. **Fix = re-derive the fixture (a lower-attempt seed), NOT raise `maxPartitionAttempts`** — same papering-over discipline as the `maxDuration` guarantee boundary.
- **Tier boundaries are UNCALIBRATED.** `TierTable._byRung` is `SOLVER_DESIGN.md` §2's first-cut mapping, tunable only once step 7's generated pool exists. Rung 4 (medium vs hard) is the fuzziest boundary (§2 calls it "medium/hard") — and it may not be settleable from a rung histogram at all, since the histogram says how many puzzles land on rung 4, not whether they *feel* Medium. If the pool proves too small or too slow to calibrate confidently, say so explicitly and carry the boundaries as uncalibrated-but-tunable; do not leave them silently unchanged.
- **Beginner may be unreachable givens-free — decide from the pool, not in advance.** Step 7 generates with zero givens (`Board.empty`). If the pool shows Beginner unreachable that way, "a few Beginner-only givens" is the lever CLAUDE.md already anticipates — but it is **its own commit with its own review, NOT folded into T's calibration.**

**Also deferred into or past step 7:** cage-line interactions (the locked-candidates generalization of `PointingPair`, now unblocked by rung 1 since combination analysis can answer "must `v` appear in this cage"); naked/hidden triples (rung 4 completeness); and rung 6 (chains + advanced — its `6 → expert` tier-table slot is ready, but until it exists 9×9 Expert cannot be generated, the Amit-tracked launch-scope item).

🔁 **CORRECTION — the two "flip when rung 1 lands" markers were WRONG, and Commit L proved it. NEITHER test flips.** Both suites passed unchanged after rung 1, which is the empirical confirmation. The assertions were right; only the comments were wrong, and both have been corrected in place:
- `candidate_grid_test.dart`'s locked-17 — **assertion is permanent.** Rung 1 is a `Technique` acting on `apply()`; it never touches `CandidateGrid`'s constructor, so the core stays sum-blind and the assertion stays true. The separation is REQUIRED, not incidental: difficulty is graded by the hardest technique a puzzle demands (invariant #3), so the grader must be able to SEE rung 1 fire. Narrowing silently at construction would erase that signal and grade every puzzle easier than it is. The `{8,9}` narrowing is asserted in `killer_techniques_test.dart` instead.
- `cage_sum_rule_test.dart`'s `documented gap` — **still open, and rung 1 cannot close it.** It lives in `CageSumRule`, consumed by `KillerSolver` on the UNIQUENESS path (`Board` + mutate-in-place), which touches neither `CandidateGrid` nor any `Technique`. The two subsystems never meet. It closes only if `CageSumRule` is deliberately routed through `CageCombinations` — a PERF decision, since enumeration would then run in the solver's inner loop, and the measured sub-ms exhaustive proof argues against it. Revisit only if generation proves slow AND profiling points there.

⚠️ **GOTCHA — do not build 6×6 fixtures by analogy with 9×9 ones; re-derive the arithmetic.** A 2-cell cage summing to 9 on 9×9 excludes digit 9 (its partner would be 0), so rung 1 narrows. The "same" fixture on 6×6 summing to 7 excludes **nothing** — every digit 1–6 has a partner (1+6, 2+5, 3+4) — so the mask covers the whole range and rung 1 correctly reports no progress. This cost a red test in Commit L, where a 6×6 case was transferred rather than recomputed. `killer_techniques_test.dart`'s `a mask covering every digit narrows nothing` pins the specific case, but the lesson applies to **every remaining 6×6 fixture in steps 6–7**.

**Not started:** step 8 (`puzzle_service` pool/isolate wiring — the pre-generation pool on a background isolate, invariant #8).

⚠️ **THE TWO SOLVERS DO NOT SHARE A CORE.** `SOLVER_DESIGN.md` §4.3 sketched "one instrumented solver read two ways"; that is NOT what shipped. The engine has TWO Killer-aware solvers: `KillerSolver` (uniqueness) on `Board` + mutate-in-place-with-undo, and `Grader` (grading) on `CandidateGrid` + techniques. A deliberate step-4 choice — branch-and-count wants cheap undo, grading wants the candidate model. Both apply the same cage constraints (`unitPeersOf` + cage sums), so their verdicts agree. Reconciled in `grader.dart`'s class doc and in `SOLVER_DESIGN.md` §4.3.

⚠️ **What `CandidateGrid` does NOT do: cage SUMS — and this is permanent layering, not a gap.** It applies the cage's **no-repeat** constraint only. Sum reasoning lives in rung 1 (`CageMaskElimination`), which acts on `apply()` and never touches the constructor, so the core stays sum-blind by design — invariant #3 needs the grader to SEE rung 1 fire. The `CandidateGrid.eliminate` seam documented for the cells↔combinations loop (`SOLVER_DESIGN.md` §1.3) is deliberately **unused**: monotonicity means the grader's fixpoint iteration converges to the same answer, without cache-invalidation risk. It stays documented as the place to hook if profiling ever demands it.

### Engine implementation notes (deliberate deviations & known targets)

- **Placed cells seed as SINGLETONS (`{value}`), not `{}`.** A deliberate departure from Splendid's `difficulty.dart` `_initCandidates`, which seeded placed cells as the empty set. Rationale: it makes "candidates == {value}" a real invariant, and lets `hasContradiction` key off empty-set-means-impossible rather than overloading empty to also mean "already placed." Anyone diffing against Splendid will notice this — it is intentional.
- **`CandidateGrid.copy()` is redundant by construction** — it runs the full constructor (re-seeding and re-propagating from the board) and then overwrites every candidate set. Correct, but it does the work twice. **It turned out NOT to be in the uniqueness hot path:** step 4 chose `Board` + mutate-in-place-with-undo specifically to avoid per-node copies, so `KillerSolver` never calls it. It remains a **profile-then-fix target** only if the grading solver (steps 5–6) ends up copying grids. Measure before rewriting; do not optimize it speculatively.

- **⚠️ COMPLETENESS AXIS — a correctness constraint, not a style note.** `Unit` has TWO independent axes governing which techniques may sweep it, and only one is about geometry:
  - **Geometry** — can the technique be expressed on a flat cell set at all? Pointing pair, box-line reduction, and the Rule of 45's region↔cage containment cannot; they query `GridConfig`/`Board` directly.
  - **Completeness** — does the technique's justification assume the unit contains EVERY digit? **A cage is flat-set-expressible but NOT complete.** A 3-cell cage holds three of nine digits.

  **Hidden-family techniques are PIGEONHOLE reasoning** ("digit `v` must be somewhere in this unit, and only one cell can hold it, so it goes there") and are **INVALID on incomplete units.** Worked counterexample: a 2-cell cage summing to 3 must be {1,2}; with candidates {1,2} and {1,2,3}, digit 3 sits in exactly one cage cell, and concluding "therefore that cell is 3" writes a digit the cage forbids. It compiles, passes shallow tests, and silently poisons every generated puzzle.

  **`Unit.holdsEveryDigit(gridSize)` is the filter.** The hidden family (hidden single, hidden pair, locked candidates/pointing pair) MUST filter on it; the naked family (naked single, naked pair) needs only no-repeat and deliberately does not. **Any future rung author must know this before routing a technique through `allUnits`.** Guarded behaviourally by `inherited_techniques_test.dart`'s `HiddenSingle must NOT fire on a partial cage` group — a version without the filter passes every other test in that file and fails only there.

- **Every technique that PLACES a digit must guard on `board.isEmpty`.** A consequence of the singleton-seeding decision above, and it bites twice for different reasons: a placed cell has exactly one candidate (so naked single matches it), and a placed digit is eliminated from all unit peers (so within its unit it is a candidate in exactly one cell — its own — and hidden single matches it). Without the guard the technique reports progress forever and the grader's fixpoint loop never terminates. **Any fresh rung in step 6 that places a digit inherits this requirement.**

- **PERF (measured, Commit H — its CONCLUSION since FALSIFIED by S-b; the floors still stand).** Exhaustive 9×9 uniqueness proof **<1 ms**; find-2 on a givens-free 9×9 with a full cage partition **9 ms**. Both are **floors, not worst cases** — the exhaustive test had a full row of givens narrowing the space, and the genuinely expensive operation (a proof on a *givens-free* puzzle) could not be constructed until the generator existed. H concluded from these that `CageSumRule`'s bounds-only pruning was sufficient and **no trail-based propagation was needed before the generator leaned on the checker** — and that CONCLUSION did **NOT** survive the givens-free case H itself flagged as unmeasurable. **S-b measured a real generated 9×9:** a single `countSolutions` runs **4–22 s** (4315 / 16706 / 21743 / 3707 / 9713 ms across five attempts), and `limit:1 ≈ limit:2` on every one — so the cost is the **branching search** (`_mostConstrained` trial-places every digit in every empty cell per node; nothing propagates to narrow the branching factor on a givens-free grid), **not** uniqueness exhaustion. H's floors were correct, and H's own caveat — *"re-profile against real generated puzzles before blaming the solver"* — is exactly what made this legible rather than a surprise. **The safety net is Commit S-c1a (landed); the fix is Commit S-c3.** `killer_solver_test.dart`'s `perf smoke (9x9)` still prints the floors; the real cost lives in `killer_generator_test.dart`'s SKIPPED `perf smoke (9x9 generation)` group, which **S-c3** un-skips.

  ⚠️ **REPLACE-NOT-DELETE — S-c2a moved the INTERPRETATION of this note, not its numbers.** Everything above stays CORRECT: H's floors are real floors, S-b's 4315/16706/21743/3707/9713 ms are real measurements, and the cost really is the branching search. What changed is what the **9 ms / 165-node floor MEANS.** This note reads it as a cheap case that the expensive one must be explained against. S-c2a showed the opposite: **the floor is the anomaly.** Characterization sets A and E share identical cage geometry and differ only in sum values, at 165 vs ≥600,000 nodes, so there is nothing to explain about the 4–22 s calls — they are the normal regime, and the 165-node fixture is one pathological (grid, partition) pair. Read this note's floors as *"one lucky puzzle"*, never as *"the cheap end of a distribution"*.

- ✅ **DISCHARGED (Finding #5) — the characterization ran, and it caught something. Commit S-c2a.** The instruction stood as: *"what structurally separates a 165-node fixture from a 4–22 s call of nominally the same shape (cage tightness? partition quality? cage count?) is uncharacterized, and optimising against an uncharacterized case is how you ship a speedup that does not move the number that matters — Commit H's falsified conclusion arriving a second time. Characterize first, then optimise."* **It was followed, and following it inverted the question.**

  **THE ANSWER: there is no driver.** None of the three candidates survived. `_rowChunkCages` builds its cell sets from **geometry alone** — the grid argument supplies only the **sums** — so characterization sets A and E are **the same 27 cages over the same cells**, differing in nothing but sum values, and sit at **165 vs ≥600,000 nodes**. No geometric, size, or count statistic can explain a difference between two puzzles that share all of them exactly. Everything measured occupies **one regime, ~114,000 to ≥600,000 nodes** (a ~5× spread); **set A is a lone outlier 700–3600× below it.**

  **So the framing was backwards.** The question was "why are generated partitions expensive". They are not — **the baseline was cheap once, by accident**, on one pathological (grid, partition) pair. ⚠️ **Had the characterization been skipped, the constant-factor work would have been aimed at the 165-node case and would have moved nothing.** That is exactly the failure this note existed to prevent, and it is the reason to keep the note rather than delete it: it was right, it was followed, and it paid.

  ⚠️ **Reading-order hypothesis: DEAD, on a prediction fixed before the run.** Set E (row-aligned on the transposed grid) is the exact isomorphic image of set D. Both branches were written into the source first — `E ≈ A` → the asymmetry is the search's traversal order; `E ≈ D` → reading order is not the mechanism. **E ≈ D fired.** A residual 1.5× traversal effect on µs/node exists (18.3 vs 12.4) but is nowhere near a driver.

- 📊 **THE 9×9 COST IS ONE REGIME WITH ONE OUTLIER — measured, Commit S-c2a (`engine/test/characterization_9x9_test.dart`).** Five sets over ONE solved grid held constant, so partition geometry was the only variable:

  ```
  A  row-aligned size-3, hand-built       MultipleSolutions(165)      17 ms  104.1 µs/node
  D  column-aligned size-3, hand-built    Abandoned(600,000)      10,953 ms   18.3 µs/node
  E  row-aligned size-3 on the TRANSPOSE  Abandoned(600,000)       7,464 ms   12.4 µs/node
  B  CagePartitioner forced to size 3     median 140,367 nodes   30% censored  29.4 µs/node
  C  the real medium 9×9 profile          median 113,771 nodes   30% censored  27.7 µs/node
  ```

  **There is no driver.** ~114k–≥600k nodes is one regime; A sits 700–3600× below it, alone. **A is NOT a baseline** — it is one pathological (grid, partition) pair, and A and E are the same 27 cages over the same cells differing only in sum values. The harness keeps A pinned at EXACTLY 165 anyway, because detecting a solver change is a different job from being a representative cost; **if S-c3 moves it, re-derive the pin deliberately — do NOT widen it to a tolerance.**

  ⚠️ **THE DECISION RULE PASSED, AND ONE OF ITS CLAUSES IS UNINFORMATIVE. S-c3 must not inherit it uncritically.** The rule was fixed in source before any numbers and is deliberately NOT repaired — it was applied as written and it passes, and that is recorded alongside its defect rather than instead of it:
  - **NODE CLAUSE** (`C median ≥ 50 × A`): **UNINFORMATIVE.** A ratio against an outlier passes for essentially any C. A representative ~10,000-node baseline would have put C at 11× and **FAILED** this clause.
  - **µs/NODE CLAUSE:** **DECISIVE**, and it never references A's node count. Generated partitions run **3.8× CHEAPER** per node (27.7 vs 104.1). The constant-factors branch needs ≥5×; it is at 0.27×.
  - **ABSOLUTE ARITHMETIC**, needing no baseline at all: ~114k × 27.7 µs ≈ **3.1 s/call vs a ~50 ms target** — ~60×, and it must come from ~60× fewer NODES.

  **S-c3's basis is the µs/node clause AND the absolute arithmetic, NOT the rule as a whole.**

  🚫 **THEREFORE THE CONSTANT-FACTOR WORK IS CANCELLED, NOT DEFERRED — specifically: memoizing `unitPeersOf`, and stopping `_mostConstrained` from rebuilding the MRV scan.** Both were Commit S-c2's presumed content, and both target **µs/node** — the half of the product that is already 3.8× smaller than the fixture they would have been measured against. **Do not revive them as "cheap wins while we're in there."** Named here in full so that grepping either `unitPeersOf` or `MRV scan` lands on the cancellation rather than on the original plan: deferred work gets picked up by whoever is looking for the next thing to do, cancelled work has a reason attached. Same conclusion recorded in the S–T narrative above.

  **Cage count is a ~3× MODULATOR, not the gap.** Set B is the well-powered case (only two counts): 27 cages `n=11, 6/11 censored, median 119,530`; 28 cages `n=9, 0/9 censored, median 39,207` — three size-2 cages flip the outcome. Set C's split is **THIN** (26 cages `n=11`, every other bucket `n=1–3`): the DIRECTION agrees, but the effect size is only properly measured in B, and C's per-bucket medians are not estimates. It is not the gap regardless — A and E share cage count 27 and size 3 exactly and differ 3600×, and at FIXED count 27 set B still spans 3,636 to ≥250,000 (70×).

  📐 **Counted-phrase sweep, run against ea070c5: ZERO counted claims invalidated.** All **16 genuine counted headers standing at ea070c5** verified correct, including `SOLVER_DESIGN.md` §4.1's *"three corrections"* (re-checked EXPLICITLY, because that is the exact thing that broke in Commit 866ca94). Stated positively so a future session can see the check RAN and came back clean, rather than inferring it from silence. *(S-c2b then added three counted headers of its own — two `five sets`, one `three independent facts` — each verified as written; 16 is the audited population, not the current total.)*

- ⚠️ **PIPELINE ACCOUNTING — `abandoned == attempts` is NOT the invariant, and reading it that way cost a red (Commit S-c1b).** `GenerationStats.attempts` counts EVERY partition attempt; `abandoned` counts only those that reached **GATE 1** and had their uniqueness call abandoned. An attempt the partitioner rejects never calls `countSolutions` at all and lands in `partitionRejected` instead. **DERIVED FROM SOURCE** (`KillerGenerator.generate`'s loop, not from a test): `stats.attempts++` runs before `partition()`; a null partition does `partitionRejected++; continue` ABOVE GATE 1; and the clock's `fail('timeout')` sits above `attempts++` so it cannot inflate the count. The full identity that follows is therefore

  `attempts == partitionRejected + abandoned + notUnique + stalled + contradiction + Σ wrongTier (+1 if a puzzle was returned)`

  ⚠️ **Only the two-bucket case is MEASURED.** S-c1b's starved solver exercises `partitionRejected` and `abandoned`; the other four were asserted **zero**, not exercised. The wider identity is read off the loop, not observed — flagged because presenting the whole thing as measured would be the same over-claiming that produced the red. **Measured splits** (starved solver, `maxNodes: 1`): medium seed 7 `1000 = 907 + 93`; seed 1 medium `40 = 38 + 2`; hard seed 7 `1000 = 756 + 244`; sweep aggregate over 75 runs `3000 = 2629 + 371`. Every gap is `partitionRejected` to the unit. Pinned by `expectFullyAccounted` in `killer_generator_test.dart` section H.
- **THE NODE BUDGET IS MEASURED, and re-derivable from this line alone (Commit S-c1a).** `SolverBudget.standard` = **100,000 nodes = 9042 × 11.06, rounded up**, where 9042 is the worst single in-loop `countSolutions` call observed (6×6 Hard, seed 7, 152 attempts). **Sized to the 6×6 IN-LOOP distribution**, because standalone fixtures are the wrong distribution for a safety net — the tail lives in the ~1000 in-loop calls a full generation budget makes, which is what `GenerationStats.maxUniquenessNodes` (a MAX, kept separate from the cumulative `uniquenessTime`) exposes. Per-distribution maxima: standalone 6×6 **41**, standalone 9×9 **165**, in-loop 6×6 **9042** — so the 9×9 standalone number is 55× *smaller* than the driver and does not enter the arithmetic. ⚠️ **PROVISIONAL IN BOTH DIRECTIONS:** S-c3 should LOWER nodes per call, and if the in-loop tail drops to a few hundred this becomes a ~200× margin and must be retuned **DOWN**, not left alone because the suite is still green.

  ⚠️ **THE "standalone 9×9 165" FIGURE ABOVE IS AN OUTLIER, NOT A DISTRIBUTION MAXIMUM (Commit S-c2a).** It was read as the top of the 9×9 standalone distribution. It is one pathological (grid, partition) pair: the same 27 cages over the same cells, with different sum values, cost ≥600,000 nodes. The derivation's ARITHMETIC is unaffected — 165 never entered it, the 6×6 in-loop tail was and remains the driver — but the figure must not be cited as a 9×9 cost. The ~6 s wall-clock reading of 100,000 nodes was extrapolated from it and is therefore **doubly** not a measurement.

- ⚠️ **OWED TO S-c3 — `SolverBudget.standard = 100,000` SITS BELOW THE REAL 9×9 DISTRIBUTION (measured, Commit S-c2a).** Characterization set C (the real medium 9×9 profile) has a **median of 113,771 nodes**; sets D and E exceed **600,000**. So the standard budget is under the median of the very calls it would have to decide. **9×9 generation today would return `SearchAbandoned` on the majority of its uniqueness calls** — **SAFE**, because Commit S-c1b proved abandonment is always rejected and never accepted, so nothing unproven can be served — but it would fail **by BUDGET rather than by anything meaningful**, and the `GenerationStats` histogram would say "raise the budget" when the real answer is "the search tree is too big". This is the first real content in the "provisional in both directions" note above, and it points the opposite way from the one that note anticipated. **The retune belongs with S-c3**, because the right value depends on what propagation does to the node counts — retuning first would calibrate against a distribution that is about to move.

All headless, unit-tested, no Flutter, before the app layer goes on top.

---

## Flutter app build status (`app/`)

**Scaffold only.** `flutter create` output, iOS+Android only (linux/macos/windows/web pruned to match Splendid). Engine wired as a path dependency is NOT yet done. No Killer UI written.

App-shell work (ad seam, auth if pulled in, persistence, settings, stats, board renderer, number pad, cage rendering) is the LAST phase — copy-adapt from Splendid after the engine is complete and tested.

---

## ⚠️ Open items for Amit (track — do not assume resolved)

- **PUBLISHING ENTITY — CONTRADICTION, needs Amit's confirmation.** The Killer spec names the publisher as **"Splendid Films Incorporated, trade name Splendid Media"** — a *different* legal entity from Splendid Sudoku's **"The Golden Girl, LLC"**. Rohan's current read is that it is the **same entity** as Splendid's publisher (which is why the `com.sarus` bundle namespace was reused). **These cannot both be current — one is stale.** This is Amit's to resolve, and it affects: store accounts (same vs new Apple/Play org), DUNS, app-ads.txt host, AdMob account. **Do NOT assume Killer inherits Splendid's store accounts until confirmed.** Bundle IDs are `com.sarus.*` on the same-entity assumption; if that's wrong, renaming is painful (touches `project.pbxproj`), so confirm early.
- **Store accounts / verification** — whatever Splendid's launch is gated on (org verification, company website going live for app-ads.txt hosting) likely applies here too, but only if it's the same entity. Front-load engine work (entity-agnostic) while this resolves.
- **Audience** — Killer's mathematical demands make it inherently adult/teen; positioning 13+ (general-audience, standard AdMob config) is both honest and simpler. Confirm with Amit before building the ad layer.
- **Remove-Ads IAP price** — Splendid set $2.99. Confirm the same for Killer.
- **BEGINNER IS UNREACHABLE WITHOUT GIVENS — a product decision, not a tuning problem.** Measured in step 7, not predicted. Beginner means `hardestRung <= 1`: cage-combination math **alone** completes the whole grid. On a givens-free board that essentially never happens — rung 1 narrows candidates, then *something has to place a digit*, and placing is rung 2. **Evidence** (6×6, seed 7, full budget of 5 solved grids × 200 partitions): **345 puzzles were unique AND deduction-solvable, and ZERO graded Beginner** — 185 Medium, 152 Easy, 8 Hard. Easy, Medium and Hard all generate fine; only Beginner is empty. Two resolutions, and the choice is **Amit's** because it decides the difficulty floor the app ships:
  - **(A) Beginner gets a few givens.** CLAUDE.md already anticipates this ("no givens, or few, Beginner-only"). Keeps technique-based tiering honest and matches what real Killer apps do, but adds a givens code path nothing else in the engine has.
  - **(B) Recalibrate — rung 2 → Beginner, everything shifts up.** Cheaper (a `TierTable._byRung` edit, squarely T's territory) and the histogram supports it, since rung-2 puzzles are plentiful. But it redefines every tier, and it arguably papers over "make easy puzzles easy" as "redefine easy."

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
