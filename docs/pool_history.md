# pool_history.md — the PG1–PG4 gate records

⚠️ **RELOCATED HISTORY, NOT NEW WRITING.** Everything below §1 moved out of `CLAUDE.md`'s *"The
current front — how the pool gets built"* subsection, **verbatim**, as commit 1 of the CLAUDE.md
compaction. Nothing was rewritten and nothing was deleted.

⛔ **`CLAUDE.md` WINS ON ANY CONFLICT.** This file is the DERIVATION layer — what each gate decided,
ran and scored. **The LIVE constraints those gates left behind STAYED in `CLAUDE.md` and are
deliberately NOT duplicated here**, because a constraint with two homes is a constraint free to
drift:

- **PG1's stable-id requirement** — ids must survive updates and top-ups, or LRS corrupts.
- **PG2's kept safety net** and `SolverBudget.standard` = 100,000.
- **PG3's per-geometry draw rule** — 6×6 givens-free on all three tiers, 9×9 digs to N=12 for Easy
  only.
- **The checks-6/7 hazard** — do not run `pg3_manifest.dart` against `pool/out`.
- **The `bucket → arm` finding** — a packId carries the TIER but not the ARM.
- **The carry-forward measured rates** — 6×6 Hard at 100 candidates per keeper, worst dig at 3,092
  nodes.

**If you need a constraint, read `CLAUDE.md`. This file tells you why it is what it is.**

⚠️ **NOT AUTO-LOADED.** Claude Code auto-loads `CLAUDE.md` and never this file. Upload it only when
a specific gate's derivation is needed — see `docs/UPLOAD_GUIDE.md`.

⚠️ **ONE STALE CLAIM WAS CORRECTED ON THE WAY OUT, AND IT IS RECORDED RATHER THAN SILENTLY FIXED.**
The block below was introduced in `CLAUDE.md` by the header *"**The pipeline — PG1–PG4. ✅ BOTH
GATES DISCHARGED — the givens sweep ran and the pool build-out is COMPLETE. PG4 is the only open
row:**"* — which had gone false: PG4 closed (all eight checks green, `docs/pg4_result.md`), and the
same file said so three paragraphs further down. **The rows themselves are verbatim; only that
header was replaced, and this is where it is recorded.**

---

## 1. The pipeline — PG1–PG4

*Verbatim from `CLAUDE.md` as it stood at commit `11432ce`.*

1. ✅ **PG1 — DONE (`b02a902`, `docs/PG1_PACK_FORMAT.md`).** The pack format: versioned, APPENDABLE, stable per-puzzle id, per-pack id, load-all + track-seen. **The one expensive-to-change decision — hardest review of the four, went first.** ⛔ **The per-puzzle id must be STABLE AND UNIQUE ACROSS UPDATES AND TOP-UPS** — the LRS exhaustion decision reads `{puzzleId → lastServedAt}`, and a renumbering scheme corrupts it. See the pool-exhaustion block above.
2. ✅ **PG2 — RESOLVED, and the answer is NO CHANGE: `SolverBudget.standard` STAYS 100,000.** See `docs/PG2_SOLVER_BUDGET.md`. The constant is **read by zero PG3-pipeline paths** — CP-SAT adjudicates uniqueness, and the only Dart caller is the dig's gate via a REQUIRED `--dig-node-budget`. ⚠️ **The original framing is kept as the record of why this row existed, and was authored PRE-CP-SAT:** *"NOT trivial; PG0's numbers are its input. Offline the budget's job is 'cut off calls that will not finish so the RUN makes progress', not per-call latency — so it retunes UP, but how far up is open."* **Superseded, not wrong at the time.** ⛔ **The safety net is KEPT — PG2 did not delete it.**
3. ✅ **PG3 — DONE. THE POOL IS BUILT.** Seeded, sharded across processes, writes packs, runs unattended. ⚠️ **Its 6×6 arm draws GIVENS-FREE for all three tiers; its 9×9 arm digs to N=12 for Easy only** (`spike/results/six_by_six_easy.md`). **THE RUN: all six buckets at target — 9×9 easy 5,450 / medium 8,963 / hard 4,443; 6×6 easy 18,108 / medium 43,524 / hard 4,038. Three arms, ~2 h wall at `--concurrency 8` (shard-size 5,000). Across everything: ZERO aborted shards, ZERO CP-SAT cap hits, ZERO contradictions, ZERO id collisions — invariant A never fired in anger.** Phase E: id-uniqueness across all 388 packs PASS, **zero duplicate content across 84,581 records** (65,670 of them at 6×6, the smallest puzzle space — the strongest evidence available that invariant S held); 187 packs listed / 201 reserve; manifest written to gitignored `pool/out/`, git clean.
4. ✅ **PG4 — DONE. ALL EIGHT CHECKS GREEN, NO BAR MOVED. `docs/pg4_result.md` is authoritative; `docs/pg4_prediction.md` (`f9a9c5f`) holds the locked bars it was scored against.** Checks 1/2/5/6/7 over the whole pool (84,581 records, 388 packs) at 0 failures; the two load-bearing checks — 3 (uniqueness via CP-SAT) and 8 (rung correctness) — at 600/600 and 0/600; check 4 (the drift tripwire, the only one whose subject is the PIPELINE) byte-identical across 3 arms / 7 packs. ⭐ **AND IT CAUGHT A REAL DEFECT BEFORE PASSING: check 4's `--plan` refused to replay a shard its selection rule had not chosen** — the rule assumed `bucket → arm`, which PG1 F4 makes false. Fixed at `14e2beb`, and the clean replay afterwards is what confirms the fix. ⚠️ **HONEST SCOPE, from the result doc: check 4 certifies SAMPLED shards (one per arm), not every pack; checks 3/8 are a 600-record sample; five of the eight are structural re-derivations and were called weak evidence IN ADVANCE. A green PG4 is CONFIRMATION, NOT DISCOVERY** — which is what a format validation should be. **Superseded framings kept in the result doc, not here.**

⚠️ **"See the pool-exhaustion block above" in PG1 and "not here" in PG4 both point back at `CLAUDE.md`,
where these rows used to live.** They are left as written rather than rewritten, per the
quote-old-state convention — the pool-exhaustion block is in `CLAUDE.md`'s pre-generation section.
