# UPLOAD_GUIDE.md — what to upload into a planning session

**The chat-side planning Claude runs under a hard 20-file upload ceiling.** This file says which
docs to upload for a given work-stream, so a fresh session arrives oriented without spending the
cap on docs that work does not read.

⛔ **IT IS A POINTER DOC AND IT MOVES NOTHING.** Every doc stays exactly where it is. Every one of them
is path-referenced from `CLAUDE.md`, from code, or from both — **and not one of those references is
a Dart import**, so a reorganisation would rot every one of them while `flutter analyze`,
`dart analyze` and the whole test suite stayed green. Splitting `docs/` is high blast radius for no
benefit; this index is the cheap alternative.

⚠️ **THIS SAID "44 of those references" AND THE NUMBER WAS TOO LOW — MEASURED, NOT ESTIMATED, BY THE
CLAUDE.md COMPACTION'S COMMIT 0: `CLAUDE.md` ALONE CARRIES 92** in `.dart` / `.yaml` / `.sh` / `.py`,
before counting references to any other doc. **The count is dropped rather than corrected**, because
a number that must be re-counted on every commit is a stale claim waiting to happen; the ARGUMENT
never depended on the figure. ⛔ **And the rot is not hypothetical: commit 0 found three code
comments already pointing at content that had moved to `engine_history.md`, and nothing in the
toolchain had noticed, because no analyzer and no test reads a comment.**

⚠️ **A LIST IS THE DOCS THAT STREAM ACTUALLY READS — not every doc that mentions it.** The lists are
derived from the reference graph, not from filenames. They are a **floor, not a fence**: if a
question needs a fact from a doc that is not listed, upload it.

This is an index, not a summary. It deliberately does not describe what each doc concludes — a
summary here would be a second copy of every finding, free to drift from the doc it summarises.

---

## ALWAYS

| file | why |
|---|---|
| `CLAUDE.md` | Current state, the invariants, the git/test/device discipline, the Decisions list. **Wins on any conflict with anything below.** ⚠️ It is auto-loaded in Claude Code and **NOT** in chat — in a planning session it must be uploaded explicitly, every time. |

⚠️ `CLAUDE.md` is repeated at the head of every list below **on purpose**, so each list can be
copy-pasted as a complete upload set without cross-referencing this section.

---

## Selection screen / current front — 7 files

The next chunk: choosing a `(geometry, tier)`, guarding the serve, pushing `GameScreen`.

| file | what this stream reads it for |
|---|---|
| `CLAUDE.md` | always |
| `GAME_SCREEN_DESIGN.md` | §5.1–5.2 hand it the availability guard; the one §10 open item it OWNS is the `PoolLoader` lifetime (item 2) — the rest pass through to the settings, stats and on-device-tuning work |
| `STEP8_POOL_LOADER.md` | what `serve` does, the LRS policy, the loader-lifetime question it leaves open |
| `TRANSFER_MANIFEST.md` | the three copy-adapt mechanisms every port from Splendid runs under |
| `PG1_PACK_FORMAT.md` | the stable-id contract the seen-state record depends on |
| `G4_DESIGN.md` | **R6** — dialogs shipped dismiss-only, and terminal navigation was owed to *this* screen. ✅ **DISCHARGED (`c850ae5`): the completion dialog now offers New Game → `popUntil(isFirst)`; R6 is kept there as a superseded record** |
| `AVAILABLE_BUCKETS_DESIGN.md` | the availability-guard API this screen calls — the derived alternative to a static tier list |
| `app_history.md` | ⚠️ **DERIVATION ONLY** — the app-shell rung narrative (scaffold, timer, persistence, applause, stats, the screen-gaps list). Upload only when a rung's history is needed; every live app invariant is in `CLAUDE.md` |

⚠️ **`G4_DESIGN.md` is referenced by no other doc and by nothing in `CLAUDE.md`** — only by
`app/test/screens/game_screen_test.dart`. A session that assembles its reading list from `CLAUDE.md`
alone will not discover it, which is precisely why it is listed here.

---

## Pool top-up / regeneration — 6 files

Appending packs, re-running a bucket, or reproducing the shipped pool from scratch.

| file | what this stream reads it for |
|---|---|
| `CLAUDE.md` | always — including the carry-forward measured rates any top-up must use |
| `POOL_PROVENANCE.md` | the regeneration key: per-arm parameters, verbatim phase A–D commands, pack-header values |
| `pool_history.md` | ⚠️ **DERIVATION ONLY** — the PG1–PG4 gate records and the three run records (Hard-yield, givens sweep, 6×6 confirm). Upload only when a specific gate's or run's derivation is needed; the rules they produced are all in `CLAUDE.md` |
| `PG3_HARNESS.md` | the harness that runs it — arms, waves, sharding, the `SHARD` envelope contract |
| `PG1_PACK_FORMAT.md` | the appendable format and the id scheme a top-up must not renumber |
| `PG2_SOLVER_BUDGET.md` | the budget rules the run operates under, and the three triggers that reopen them |
| `phase3_promote.md` | how a rebuilt pool gets promoted into `app/assets/pool/` |

---

## Engine / solver / tier work — 5 files

Rung ladder, grader, tier table, anything touching the solver.

| file | what this stream reads it for |
|---|---|
| `CLAUDE.md` | always |
| `SOLVER_DESIGN.md` | the paper design for rungs 3–6; §2/§5 are still forward-looking (rung 6 is unbuilt) |
| `PG1_PACK_FORMAT.md` | why tier lives in the id, and what a recalibration would cost |
| `t_calibration_result.md` | the scored close, and **why `TierTable._byRung` is locked** for v1 |
| `engine_history.md` | ⚠️ **DERIVATION ONLY — see the size table below** |

---

## Closed gates — upload ONLY if reopening that gate

**Normally skip all eight.** Each is a prediction or result whose gate has closed; the outcome that
matters is already carried in `CLAUDE.md`. They are kept in git as the scoring record — a bar that
falsified stands as a falsification — not as reading for current work.

`hard_yield_prediction.md` · `givens_sweep.md` · `givens_sweep_prediction.md` ·
`six_by_six_easy_prediction.md` · `pg4_prediction.md` · `pg4_result.md` ·
`t_calibration_prediction.md` · `t_calibration_result.md`

⚠️ **`t_calibration_result.md` appears BOTH here and in the engine list, and that is deliberate.**
It is a closed gate *and* the standing answer to "may I retune `TierTable._byRung`?" — which is a
live question every time engine work touches tiering. **Upload it for engine work; skip its
prediction companion unless the gate is being reopened.**

⛔ **A prediction is never rewritten to match its result.** If one of these is uploaded, it is read
as the record of what was committed blind — not as a description of current state.

---

## Size

| file | size | note |
|---|---|---|
| `engine_history.md` | **~124 KB** | ⚠️ **NOT auto-loaded, may lag, and `CLAUDE.md` wins on any conflict.** It is the derivation layer — *why* a current-state line is what it is. **Upload only when a specific derivation fact is needed**, never as background: it will dominate a session's context on its own. |
| `app_history.md` | ~21 KB | ⚠️ **NOT auto-loaded; `CLAUDE.md` wins on any conflict.** The app-shell rung narrative, relocated out of `CLAUDE.md` by the compaction. Same rule as `engine_history.md`: derivation only, never background. |
| `pool_history.md` | ~15 KB | ⚠️ **NOT auto-loaded; `CLAUDE.md` wins on any conflict.** The PG1–PG4 gate records and the three run records, relocated out of `CLAUDE.md` by the compaction. Derivation only. |
| `CAGE_BOARD_DESIGN.md` | ~40 KB | Board-render work only. Not on any list above; add it when touching the cage layer or invariant #7's untuned constants. |
| `PG3_HARNESS.md` | ~40 KB | Already on the top-up list; large but load-bearing there. |

---

## Not listed above

`CAGE_BOARD_DESIGN.md` and `SOLVER_DESIGN.md` belong to streams that overlap the ones above rather
than forming their own. Add `CAGE_BOARD_DESIGN.md` to any board-render or on-device-tuning session.

No doc in `docs/` is dead — absence from a list means "not read by that stream", never "safe to
delete".
