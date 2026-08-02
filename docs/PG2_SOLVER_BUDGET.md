# PG2_SOLVER_BUDGET.md — the `SolverBudget.standard` question, resolved

**PG2 is the second of step 7's four PG steps.** It was scoped as a retune. It is not one.

> ⭐ **THE DECISION: `SolverBudget.standard` STAYS AT 100,000 NODES. PG2 CHANGES NO CONSTANT.
> THE SAFETY NET IS KEPT.**
>
> **PG2's deliverable is this document** — a recorded finding and a recorded decision — because
> the premise the step was scoped under was authored **before CP-SAT adoption** and no longer
> describes how the pool gets built.

Read alongside `CLAUDE.md` (the invariants, the pre-generation decision, the impl-notes budget
entry — **and it wins on any conflict**), `spike/results/givens_sweep.md` (the committed
measurement this cites), and `docs/PG1_PACK_FORMAT.md` (what PG3 consumes).

⚠️ **Node counts below are DIAGNOSTIC, never the acceptance criterion.** The standing rule from
the S-c3b finding is that solver acceptance is **WALL CLOCK**, because node count and per-node
cost move independently — S-c3b cut nodes ~49% while raising per-node cost ~2×, cancelling to no
wall-clock gain. Every justification here is therefore stated in wall clock first, with node
figures as the supporting diagnostic.

---

## The finding — the constant is read by ZERO PG3-pipeline paths

Every executable `countSolutions` caller in the repo:

| caller | in the pool-build pipeline? | how it gets its budget |
|---|---|---|
| `KillerSolver.countSolutions` | — | the definition |
| `KillerGenerator.generate` (gate 1) | **NO — neither Phase-A tool constructs a `KillerGenerator`** | `solver` param, defaults to `const KillerSolver()` → `standard` |
| `GivensDigger` (per-removal gate) | **YES — the Easy path only** | `solver` param, injected by the tool |
| `extract_spike_corpus.dart` | no — a one-off corpus extractor | its own solver |

And the two Phase-A tools PG3 is modelled on, per step 7's inherited note that **PG3 must NOT
simply loop `generate(difficulty)`** (offline a wrong-tier puzzle is inventory, not waste):

- **`hard_yield_draw.dart`** — the Medium/Hard, givens-free path. Its own run envelope records
  `uniquenessRun: "none — KillerSolver is not imported or called in phase A"`. **No Dart
  uniqueness call exists in it.** CP-SAT adjudicates uniqueness in phase B.
- **`givens_sweep_draw.dart`** — the Easy path, carrying the dig. This is the **only** Dart
  uniqueness caller in the pipeline, and it builds
  `KillerSolver(budget: SolverBudget(maxNodes: args.digNodeBudget))` from **`--dig-node-budget`,
  a REQUIRED CLI argument.** It never reads `SolverBudget.standard`.

> ⭐ **THEREFORE: `SolverBudget.standard` AS A CONSTANT IS READ BY NO PG3-PIPELINE CODE PATH.**
> Its *value* governed exactly one surface during the givens sweep — the dig gate — and only
> because the operator passed `100000` on the command line.

---

## The superseded premise — kept, because it was right when it was written

The instruction this step was scoped under, preserved verbatim:

> *"NOT trivial; PG0's numbers are its input. Offline the budget's job is 'cut off calls that
> will not finish so the RUN makes progress', not per-call latency — so it retunes UP, but how
> far up is open."*

⚠️ **That was authored PRE-CP-SAT, and it was CORRECT ON THE EVIDENCE IT HAD.** While the Dart
branching search was the pool's uniqueness engine, the budget genuinely *was* the termination
cutoff, and the abandoned tail genuinely *was* the fraction deciding whether the pool could be
filled. Every clause of it followed.

**What changed is not the reasoning but the pipeline.** CP-SAT was adopted as the offline
build-time uniqueness engine, which moved the "exactly one solution?" question off
`KillerSolver` entirely for the givens-free population — the very population the premise was
worried about. **The premise is SUPERSEDED, not wrong.** It is recorded here rather than deleted
so a future session can see which reasoning has already been worked through, and why it stopped
applying.

---

## Four reasons the value stays at 100,000

**1. It is not read by the pool build at all.** The finding above. A constant no pipeline path
consults cannot be mis-sized for that pipeline.

**2. Where its value DID bite, it had enormous headroom — and the wall clock says so before the
node count does.** At the shipping Easy configuration (N=12 givens), the **entire dig for one
candidate — every uniqueness call it makes — completed in ~21 ms median and ~73 ms at p99**, and
a full 500-candidate column ran end to end in **20 seconds**. A 100,000-node ceiling cannot bind
inside 21 ms.

*Diagnostic, from `spike/results/givens_sweep.md`:* the worst **single** uniqueness call across
those 500 candidates cost **795 nodes against the 100,000-node ceiling — 126× headroom — with
zero abandoned removals.** That figure is `DigStats.maxUniquenessNodes`, a **max, not a
cumulative**, so it cannot hide one catastrophic call behind a hundred cheap ones. Every sweep
column ran at `digNodeBudget: 100000`, exactly `SolverBudget.standard`.

⚠️ **SUPERSEDED BY THE PRODUCTION FILL — AND THE 795 ABOVE IS KEPT, AS THE SWEEP'S TRUE RECORD.**
PG3's 9×9 Easy arm ran the digger at **ten times the sweep's sample — 5,000 candidates — and the
worst single uniqueness call was 3,092 nodes, not 795. Headroom against the 100,000-node ceiling is
therefore 32×, not 126×.**

✅ **PG2's DECISION IS UNAFFECTED. 100,000 is still nowhere near binding**, and the supporting
evidence got stronger rather than weaker: **`digExhausted` 0 and `removalsAbandoned` 0 across
5,000 of 5,000 digs**, every one reaching N=12. The constant stays at 100,000 and the net stays.

⚠️ **The number moved the SAFE direction, and the SHAPE of the move is the thing to carry forward:**
a deeper sample found a worse tail, exactly as the 6×6-hard rate did over the same fill (83.3 at
n=6 → 78.9 at n=38 → **100 at n=4,000**). **Neither reversed a decision; both say that a maximum
measured on a small sample is a floor on the real maximum, not an estimate of it.** ⚠️ **A future
session citing 795 as the worst dig call is citing a superseded figure** — the sweep's max, not the
pool's.

**The mechanism**: a given collapses a cell and propagates through `unitPeersOf`, which is
precisely the foothold the branching search lacks on an empty board. Givens are what make the
search cheap, and the shipping tier has twelve of them.

**3. PG0's tail is BUDGET-RESISTANT, so raising the ceiling cannot convert doomed calls — only
lengthen them.** PG0 measured abandonment at **30% / 22% / 28% across three seeds, UNCHANGED as
the per-call ceiling went 250k → 1M.** The characterization sets tell the same story in wall
clock: **D and E stayed censored at 600,000 nodes across both measurement rounds while their
wall clock rose from 12.4 s to 22.7 s and from 8.7 s to 20.6 s.** ⛔ **"No latency bound" is not
"will finish."** A higher ceiling buys more seconds spent on calls that were never going to
decide.

**4. The net's job survives every fork, and it is the one job that does.** The budget converts
an **unbounded hang into a bounded rejection**. Offline that is not a latency concern — it is
what stops a single pathological `(grid, partition)` pair from hanging an **unattended,
multi-day run** with nothing to notice it. ⛔ **PG2 MUST NOT DELETE THE SAFETY NET, AND DOES
NOT.** Even under external sourcing, where our generator is replaced entirely, the budget still
governs verification.

---

## Where the budget still bites — this is NOT "the budget is dead"

**The dig's per-removal gate**, in `GivensDigger`, reached through
`givens_sweep_draw.dart`'s `--dig-node-budget`. That is a live surface and it did fire during
the sweep: at N=0 the ceiling **saturated** (80.8% of digs never reached target) and at N=4 it
bound exactly once in 500 candidates. Both are below the shipping configuration; neither is a
column the pool builds from.

⛔ **`--dig-node-budget` MUST STAY A REQUIRED ARGUMENT AND MUST NOT DEFAULT TO
`SolverBudget.standard`.** Forcing the operator to state the value is what puts it into the run
trailer, and **that recorded value is the only reason this finding is checkable at all** — the
sweep's trailers carry `digNodeBudget: 100000` on every column, which is what licenses reading
795 nodes as "126× headroom" rather than as an unanchored number. A convenience default would
silently decouple the run from the constant and destroy that.

⚠️ **`SearchAbandoned` KEEPS the given.** An unproven verdict never licenses a removal, so the
worst consequence of the budget binding during a dig is **one extra given, never an ambiguous
puzzle** — invariant #1 holds through the budget, not around it.

---

## Why there is no PG2b

**The 6×6 build route is settled as route A**: 6×6 builds through the same batched Phase-A draw
→ CP-SAT → grade pipeline as 9×9, not by looping `KillerGenerator.generate`. So there is **no
`generate()` loop in the pool build at either grid size, and therefore no in-loop budget
distribution to measure.** The route decision removed the only place a retune could still have
been live.

---

## What would reopen this — three triggers

Named so a future session recognises them rather than re-deriving them:

1. **PG3 ever looping `KillerGenerator.generate`** at either grid size — i.e. route B returning.
   Gate 1 is the constant's real consumer, and the constant was sized to exactly that population
   (the worst 6×6 in-loop call × 11). Its sizing would then need re-checking **at PG3 scale**,
   because 100,000 came from a max observed over a small sample and PG3 would make orders of
   magnitude more in-loop calls.
2. **On-device generation revived as a feature** — the same trigger that un-skips the
   `perf smoke (9x9 generation)` group. A latency bound would return, and with it the original
   "how far *down*" question the pre-generation decision retired.
3. **The digger being wired into `KillerGenerator.generate`.** It is deliberately not wired in
   today, and the reason given for deferring it — *"until the sweep sets the per-tier N"* — **has
   now been discharged**, so a future session may reasonably do it. If it lands **and** trigger 1
   is also live, the dig's gate starts reading `standard` instead of a stated CLI value, and the
   recoverability argument above is lost with it.

**Absent all three, PG2 is closed and the constant is correct at 100,000.**
