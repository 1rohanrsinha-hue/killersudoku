# SOLVER_DESIGN.md — The Killer-aware solver (paper design)

Design reference for the Killer engine's keystone component. Written before any engine code, and what that code is grounded against. If the implementation diverges from this doc, one of them is wrong — reconcile before committing.

Referenced from `CLAUDE.md` (correctness invariant #1). Read that file's "Killer-specific correctness invariants" section alongside this.

---

## Why this document exists

The Killer-aware solver is the single most important component in the engine, because **both** of the two genuinely hard correctness requirements stand on it:

- **Uniqueness verification** — every served puzzle must have exactly one solution (the app's core correctness rule).
- **Difficulty grading** — a puzzle's tier is the hardest technique its solution requires.

These are not two solvers. They are **one instrumented solver read two ways.** Uniqueness asks "how many solutions exist?" Grading asks "what was the hardest technique needed to reach the one solution?" The design problem is to build a constraint core once and wrap it twice.

A classic Sudoku solver **cannot** do either job for Killer — it never applies cage-sum or no-repeat-within-cage constraints, so it counts solutions the cages actually forbid and grades against techniques that don't include the cage-native ones. Reusing a classic solver here produces false results silently. This is the trap the whole design is built to avoid.

---

## 1. The constraint model

### 1.1 Units — the cage is a fourth unit type

Classic Sudoku: each cell belongs to three **units** (row, column, box). A digit placed anywhere eliminates it from all peers in those three units. This is the substrate inherited from Splendid.

Killer adds a **fourth unit type: the cage.** A cell now belongs to four units (row, col, box, cage). The cage unit carries what the other three do NOT — a **sum** — plus the same no-repeat constraint the others have:

- **No-repeat within a cage** — structurally identical to the other units. For uniqueness/propagation purposes, a cage is "just another unit."
- **Sum** — genuinely new. The cage's digits must total exactly its target.

The practical consequence for implementation: wherever the solver iterates units, it must iterate a **list** of units that includes cages — never three hardcoded passes. (This is the #1 thing to watch when copy-adapting Splendid's classic techniques; see §5.)

### 1.2 The three layers

The model has three layers that propagate against each other until a fixpoint (no layer can make further progress):

1. **Cell candidates** — per cell, the set of still-possible digits. Represented as a **`Set<int>`** (the proven representation inherited from Splendid's `difficulty.dart`). A **bitmask** (`int`; bit *d* = digit *d* possible) is the later perf option if generation-time grading proves a bottleneck — see `TRANSFER_MANIFEST.md`'s representation decision, which governs. The design below is identical either way; only the concrete type differs.

2. **Cage combinations** — per cage, the set of digit-sets that could fill it. Each combination is a set of digits (no repeats), so each is itself a **`Set<int>`** (or bitmask, per the representation decision); a cage holds a **list of combination sets**. Computed (never hardcoded — invariant #2) from cage size + sum + eliminated candidates: enumerate combinations of the digit range that (a) have the right size, (b) sum to the target, (c) respect min/max bounds. From the surviving combinations, derive the **cage mask** = union of all surviving combination sets (the digits appearing in any surviving combination).

3. **Unit constraints** — row/col/box/cage no-repeat, applied as ordinary peer elimination.

### 1.3 The feedback loop (the part a classic solver lacks)

The coupling between layers 1 and 2 is bidirectional, and it **is** the Killer solving engine:

- **Combinations → cells:** a digit not in the cage mask is eliminated from every cell in the cage. (Size-2 cage summing to 17 → only {8,9} survive → both cells lose 1–7.)
- **Cells → combinations:** when a cell's candidates shrink (via row/col/box pressure), any combination requiring a now-impossible digit dies → the mask shrinks → that pushes back on the other cells in the cage.

A combination "survives" iff (a) every digit in it still appears in the union of its cells' candidates, and — the stronger check — (b) it is **assignable** to the cells (each digit can land in some cell, and the cells can collectively host the whole set). Check (b) is a bipartite-matching question; see §3 for the decision on when to implement full matching vs. the cheaper filter.

This right-hand loop (cells ↔ combinations) is exactly what a classic propagator never runs. Everything in the technique ladder rides on top of this core.

---

## 2. The technique ladder (in grading order)

The grading solver tries deductions in a fixed order, cheapest first. At each step it applies the cheapest technique that makes progress; it reaches for a harder one only when everything below is exhausted. **The hardest technique it was forced to use is the puzzle's difficulty.** The same order defines the tiers.

| Rung | Technique | Killer-native? | Tier (default) |
|---|---|---|---|
| 1 | Cage combination math (locked cages → digit sets) | **Fresh** | Beginner |
| 2 | Naked / hidden singles (classic + in-cage) | Inherited + extend | Easy |
| 3 | Rule of 45, single region (one innie / one outie) | **Fresh** | Medium |
| 4 | Naked/hidden pairs & triples, cage-line interactions | Inherited + extend | Medium/Hard |
| 5 | Innies/outies over multiple regions | **Fresh** | Hard |
| 6 | Chains + classic-advanced (X-wing, coloring, forcing chains) | Inherited + extend | Expert |

Walking the rungs, with the design point each forces:

**Rung 1 — cage combination math.** The Killer-native entry point; the only technique that works on a no-givens puzzle at move zero. Locked cages (2/17→{8,9}, 3/6→{1,2,3}) are the seeds everything else grows from. Puzzle solves on rung 1 alone → **Beginner**.

**Rung 2 — singles, classic and in-cage.** Naked single (cell down to one candidate) and hidden single (digit fits one cell in a unit) — inherited from Splendid's classic solver, but the "unit" set now includes cages. The Killer wrinkle: a **hidden single inside a cage** falls out of the combination↔cell matching (if digit 9 can only land in one of a cage's cells across all surviving combinations, that cell is 9). This is where the matching check (§3) earns its keep. **Easy**.

**Rung 3 — Rule of 45, single region.** A row/col/box sums to 45 (9×9) or 21 (6×6). If cages are entirely inside the region except one cell poking out (outie) or in (innie), that cell's value is deducible from the region sum minus the fully-contained cages. Needs region↔cage geometry (for each region: which cages are fully inside, which straddle the boundary). **Medium**.

**Rung 4 — subsets + cage-line interactions.** Naked/hidden pairs and triples (classic, over all four unit types now) plus the Killer-specific cage-confined-to-a-line interaction with the region's remaining sum. **Medium/Hard**.

**Rung 5 — multi-region innies/outies.** The 45-rule over 2–3 combined regions, where the spill is 2–3 cells whose *total* is known even if the individuals aren't. Larger search over region combinations. **Hard**.

**Rung 6 — chains + classic-advanced.** X-wing, coloring, forcing chains, cage-aware forcing. **Expert**. 6×6 stops below here — its small solution space rarely needs rungs 5–6, so 6×6 implements Beginner→Hard only.

---

## 3. Decision — matching now vs. filter first

**DECISION: start with the combination-survival filter; add full bipartite matching as a named later step, gated on whether generated puzzles actually need it.**

The cheap filter: a combination survives if every digit in it still appears somewhere in the union of its cells' candidates. The full check: Hall's-theorem / augmenting-path matching that also confirms the digits are collectively *assignable* to the cells (no two digits forced into the same single cell, etc.).

The filter catches most real cases and is far less code. Full matching is strictly more correct — it's what makes in-cage hidden singles (rung 2) fully reliable — but it's more machinery than the first working solver needs. Since we'll have real generated puzzles to test against, the honest path is: ship the filter, measure whether uniqueness/grading is ever wrong because a non-assignable combination survived, and add matching only if it is.

Recorded so the first solver is deliberately simpler, not accidentally incomplete — the missing matching is a known, named gap, not an oversight.

---

## 4. One solver, two modes

Same constraint core (§1), wrapped two ways.

### 4.1 Uniqueness mode — branch-and-count

Propagate to fixpoint; if unsolved, **branch** on a minimum-candidate cell and recurse. Count solutions, **short-circuiting the instant a second full solution is found** — return "not unique" immediately, no need to count further. Branching (guessing) is allowed here because only the *count* matters, not human-solvability. This is the generation gate: partition → run uniqueness → if count ≠ 1, re-partition and retry.

> **⚠️ AS BUILT (Commits H, R2 and S-c1a) — three corrections to the paragraph above.**
>
> **1. There is no "propagate to fixpoint" step.** `KillerSolver` carries no candidate model at all: step 4 deliberately chose a `Board` with mutate-in-place-and-undo over a propagating candidate grid, because branch-and-count wants cheap undo and per-node candidate copies were the expensive path. It selects the branching cell by TRIAL-PLACING each digit and counting the legal ones (`_mostConstrained` — an MRV heuristic through the same `_isLegalPlacement` gate), which narrows the branching factor but never propagates. The measured perf at Commit H said bounds-only pruning was sufficient, so the propagation this paragraph assumes was never needed. ⚠️ **THAT LAST CLAUSE IS DEAD (marked at Commit S-c1b).** It states H's CONCLUSION, and S-b falsified exactly that conclusion by measuring a real generated 9×9 at 4–22 s per call. CLAUDE.md's PERF note is careful to separate H's **floors** (correct, still standing) from H's **conclusion** (dead); this bullet asserted the conclusion with no such qualifier. What still stands is the bullet's actual subject: `KillerSolver` genuinely carries no candidate model, and the retraction of "propagate to fixpoint" as a description of what was BUILT needs no correction. **Two-step, deliberately: S-c1b only marks the conclusion dead, because propagation does not exist yet; Commit S-c3 rewrites this bullet to describe what propagation actually became once it is built.** Named here so S-c3 inherits that rather than re-deriving that this bullet needs a second pass. *(Pointer renumbered at S-c2b: the perf commit was called S-c2 when this was written, and S-c2 has since split into S-c2a — characterization, landed — and S-c3 — propagation. The instruction and its two-step are unchanged.)* Related to but distinct from §4.3's note: that one records that the two solvers do not share a core; this one retracts the propagation claim specifically.
>
> **2. The generation gate is TWO gates, in a mandated order.** `KillerGenerator` runs partition → **uniqueness** → **grading** → tier match → re-partition on any rejection. Uniqueness first is a CORRECTNESS ordering, not a performance choice: `Grader`'s verdict is only defined on inputs pure deduction can complete, and on a non-unique puzzle it returns `Stalled` regardless of what the cages say. The sentence above describes only the uniqueness half, which is correct for a section about uniqueness mode — but "the generation gate" is now the pair.
>
> **3. "if count ≠ 1" no longer describes the gate (Commit S-c1a).** `countSolutions` returns a **sealed** `SolutionCount` — `UniqueSolution | MultipleSolutions | NoSolution | SearchAbandoned` — not an integer, and the `limit` parameter is gone with it. The reason is this section's own subject: an integer cannot express *"the search ran out of budget"*, so `count != 1` would sweep an **undecided** search in with the decided ones, in the one file CLAUDE.md invariant #1 is about. `SearchAbandoned` means **nothing is proven** — not unique, not unsolvable — and the generator's switch is exhaustive with no `default:`, so the compiler forces that arm to be handled and rejects the partition. The budget is counted in **search nodes, not wall clock**, because the search is deterministic and a wall-clock bound would make abandonment machine-dependent — and therefore the *generator* machine-dependent, breaking invariant #6. It also retires a hazard this paragraph implied: under the old API `countSolutions(p, limit: 1)` returned the integer `1`, which reads as "unique" while proving only "at least one exists". What the paragraph above still gets right is the short-circuit itself — the search does stop the instant a second full solution is found, and that clause needs no correction. The budget is subordinate to it by design: `MultipleSolutions` is checked BEFORE the budget, in both the recursion and the verdict, because a solution already found cannot be un-found by the subtree the budget stopped the search from exploring. So a proof of non-uniqueness survives an abandonment, and only an undecided search reports `SearchAbandoned`.

### 4.2 Grading mode — pure-logic, no branching

Run the ladder (§2) top-down, applying **only deductive techniques, never branching.** Record the highest rung fired.

- Puzzle completes without ever branching → hardest rung reached = its tier.
- Puzzle **stalls** (no technique makes progress, not solved) → it's harder than the top rung, i.e. it needs guessing. For generation that means **reject** — never serve a puzzle whose only solution path is trial-and-error. A human-solvable Killer puzzle must complete in grading mode.

### 4.3 Why they share the core

Uniqueness mode = core + branching. Grading mode = core + the full ordered ladder, no branching. Build the constraint core once (§1); the two modes are thin wrappers. Grading is strictly more expensive than uniqueness (it must try every technique in order rather than just guessing), and it runs on every candidate puzzle that passes uniqueness — which is exactly why the pre-generation pool + background isolate is load-bearing from day one (CLAUDE.md invariant #8): the cost is burned ahead of when the player asks.

> **⚠️ RECONCILIATION — this is NOT what was built (as of Commit O).** The "one instrumented solver read two ways" above was the design intent; the engine ships **two separate Killer-aware solvers that do not share a core**:
> - **`KillerSolver`** (uniqueness) — branch-and-count over a `Board`, mutate-in-place with undo-on-backtrack (step 4, Commit H). Its legality gate applies no-repeat via `unitPeersOf` and sums via `CageSumRule`.
> - **`Grader`** (grading) — the technique ladder over a `CandidateGrid`, pure logic, no branching (step 6, Commit O). Cage sums enter via rung 1 (`CageMaskElimination` / `CageCombinations`).
>
> The split was a deliberate step-4 choice: branch-and-count wants cheap mutate-in-place undo, while grading wants the persistent candidate model — a single shared core served neither well. **Both apply the same cage constraints, so their verdicts agree** (a puzzle `KillerSolver` finds unique, `Grader` grades against the same cage rules). The original text is kept above as the design intent; this note records the shipped reality. Also mirrored in `grader.dart`'s class doc and CLAUDE.md's engine-build-status.

---

## 5. Decision — rung-to-tier mapping is a tunable table

**DECISION: the rung → tier mapping is DATA (a table), not hardcoded rung numbers in the grader.**

The spec names difficulty calibration as the biggest product risk for a variant this technical, and the tier boundaries in §2 are a first cut that will be recalibrated against real generated puzzles. Making the mapping a table means recalibration is editing a map, not rewriting the grader. The grader reports the hardest rung fired; a separate table turns rung → tier. The table also encodes the 6×6 cap (no Expert; rungs 5–6 clamp to Hard).

---

## 6. Fresh vs. inherited (dovetails with the transfer manifest)

For the file-by-file copy/write-fresh plan, see the transfer manifest (produced separately against Splendid's actual engine layout). At the design level:

- **Fresh (no classic analog):** the combination engine (rung 1), the cage↔cell feedback loop (§1.3), the Rule-of-45 region math (rungs 3, 5), the cage partitioner (generation), and — if/when needed — the bipartite matching (§3).
- **Inherited + extend (copy-and-generalize):** singles/pairs/triples/chains (rungs 2, 4, 6), the candidate model (`Set<int>`, from `difficulty.dart`), and the unit iteration — all retargeted to include the cage as a fourth unit type. Note: Splendid has no shared unit list; the techniques hand-roll three inline sweeps each, so "add a fourth unit" is really "extract a unit list first" — see the manifest.
- **Copy-as-scaffold, gut internals:** the uniqueness search skeleton (branch/recurse/count) and the solved-grid backtracking — shape transfers, propagation inside is replaced with the Killer-aware core.

The one trap worth restating: the uniqueness *checker* looks inherited but its propagation must be fresh. Copy the shape, swap the engine, verify by absence that no classic propagator is reachable from it.

---

## 7. Representation summary (lock these before coding)

- **Cell candidates:** `Set<int>` per cell (bitmask is the later perf option — manifest governs).
- **Cage combination:** `Set<int>` (a set of digits).
- **Cage combination set:** list of combination masks; **cage mask** = OR over the list.
- **Combination survival:** digit-presence filter now (§3); assignability/matching later if needed.
- **Grading output:** highest rung index fired → tier via the tunable table (§5).
- **Geometry:** all of size / digit range / box shape / region sum read from a grid-config, never a literal (CLAUDE.md invariant #4).

---

## Open questions (revisit as the engine is built)

- Does the combination-survival filter ever produce a wrong uniqueness/grading result on real puzzles? If yes → implement §3 matching. If no after a meaningful sample → the filter is sufficient, record that.
- Do the §2 tier boundaries hold against a real generated pool, or does the §5 table need shifting? This is the calibration risk the spec flags; expect to tune it.
- Rung 4's cage-line interaction and rung 5's multi-region search are the least-specified rungs here — flesh them out with concrete deduction rules when they're built, and update this doc.
