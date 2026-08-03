# t_calibration_result.md — the scored run

**The companion to `docs/t_calibration_prediction.md` (locked at `b237b4d`).** That document fixed
three bars; this one scores against them.

⭐ **ALL THREE PASSED. NO BAR WAS MOVED, WIDENED, OR ADDED.** The prediction is the authority on
what each bar says; where this document restates one, the locked text wins.

Read alongside `CLAUDE.md` (the invariants and the pre-generation decision), `docs/SOLVER_DESIGN.md`
§2/§5 (the ladder and the tunable table), and `docs/PG1_PACK_FORMAT.md` (why tier-in-the-id makes a
recalibration expensive).

---

## Scoreboard

| bar | kind | bar (`b237b4d`) | measured | |
|---|---|---|---|---|
| **D** | tripwire | 0 disagreements, three sub-checks, exactly 0 | **0 / 0 / 0** of 25,940 | ✅ PASS |
| **A** | weak / structural | six listed buckets, non-empty, target order | **6 of 6 populated** | ✅ PASS |
| **B** | ⭐ **load-bearing** | both rungs adjacent to each shipping cut populated | **4 of 4 rungs populated** | ✅ PASS |
| — | band occupancy | ⚠️ **not a bar** | 6×6-Hard {5,6} → {5} | 🔍 DIAGNOSTIC |

**Scored over 25,940 listed records across 187 listed packs.**

### What a green means, by kind — the prediction's own classification, kept

- **ONE TRIPWIRE — D.** It asks only whether the pool agrees with itself and with the current
  table. A green means nothing drifted between build time and now. ⚠️ **A red would not have been a
  T score at all** — it would have meant something edited the table under a built pool, and the
  locked doc says so.
- **ONE WEAK/STRUCTURAL FLOOR — A.** PG3 already finalized all six buckets at target; this largely
  re-asserts what the build established. ⚠️ **Labelled weak in advance**, exactly as PG4 labelled
  its five structural checks.
- **ONE LOAD-BEARING — B.** The only bar of the three that could have failed on its own. **This is
  the run's real content.**

---

## The bars, in detail

### BAR D — drift tripwire. Bar: exactly 0, three ways.

| sub-check | disagreements |
|---|---|
| 1. pack's declared tier == `tierFor(record.r, config)` | **0 / 25,940** |
| 2. record id's tier segment == pack's tier | **0 / 25,940** |
| 3. pack header (`packId`/`tier`/`boxRows`/`boxCols`/`count`) == manifest entry | **0 / 25,940** |

Sub-check 3 additionally compared each pack's declared `count` against its actual record count —
0 disagreements across all 187 listed packs.

⚠️ **SUB-CHECK 2'S ID PARSE IS MEASUREMENT-ONLY, AS THE LOCKED DOC REQUIRES.** `pack_format.dart`
states the id has no parser by design and must never be decomposed in production. The scorer splits
the id once to read its tier segment; **this must never harden into a shipped parser.** The loader
keys seen-state on the id as an opaque string, and that stays true.

### BAR A — health floor (weak/structural). Bar: six buckets, non-empty, target order.

| bucket | listed records | listed packs |
|---|---|---|
| 9×9-easy | 5,450 | 11 |
| 9×9-medium | 4,140 | 20 |
| 9×9-hard | 4,011 | 48 |
| 6×6-easy | 4,151 | 19 |
| 6×6-medium | 4,150 | 8 |
| 6×6-hard | 4,038 | 81 |

All six present in the manifest, none degenerate, every one at or above the 4,000 target order.

### BAR B — cut-point separation, adjacent-rung (⭐ THE LOAD-BEARING BAR)

| cut point | rung immediately below | rung immediately above | |
|---|---|---|---|
| **2/3** — Easy \| Medium | r2 — 9,601 records | r3 — 3,418 records | ✅ |
| **4/5** — Medium \| Hard | r4 — 4,872 records | r5 — 8,049 records | ✅ |

Both shipping cuts have populated rungs immediately on either side. Every boundary the pool ships
is exercised by real records rather than merely declared by the table.

⭐ **THE CUTS WERE DERIVED FROM THE TABLE, NOT HARDCODED.** The scorer walks rungs 0..6 and takes a
cut wherever adjacent rungs map to different tiers *and both tiers ship* — yielding 2/3 and 4/5. Had
the table moved, the cuts scored would have moved with it, so the scorer cannot smuggle in the
answer it is meant to test.

⚠️ **THIS BAR COULD HAVE FAILED, AND THE FAILURE MODE IS THE ONE THE LOCKED DOC NAMED.** 9×9-Medium
is 12.3% rung 3. Had it been 0% — plausible, since the split inverts by geometry and 6×6-Medium runs
the other way at 70.1% rung 3 — the Medium-adjacent side of the 2/3 cut would have been empty while
the Medium bucket stayed full at 4,140 records and **Bar A stayed green.** That contingency is the
whole reason B is scored at adjacent-rung granularity rather than band granularity, and it did not
occur.

---

## 🔍 Diagnostics — ⛔ NOT BARS

Reported because they were measured, and for no other reason. Neither scores anything; neither
blocks the lock.

**Band occupancy** — the clause the prediction deliberately demoted out of Bar B:

| bucket | declared band | populated | |
|---|---|---|---|
| 9×9-easy | {2} | {2} | — |
| 9×9-medium | {3,4} | {3,4} | — |
| 9×9-hard | {5} | {5} | — |
| 6×6-easy | {2} | {2} | — |
| 6×6-medium | {3,4} | {3,4} | — |
| **6×6-hard** | **{5,6}** | **{5}** | ← band wider than the pool fills |

The 6×6-Hard gap is a consequence of two settled facts — Expert unreachable, rung 6 unbuilt — and,
per the prediction's cost section, **closing it is not an available edit**: `_capFor` sets a cap
*tier*, not a band, and dropping key 6 from `_byRung` would collapse the deferred-Expert slot.

**Per-bucket rung histogram** (listed):

| bucket | histogram |
|---|---|
| 9×9-easy | r2: 5,450 (100.0%) |
| 9×9-medium | r3: 510 (12.3%) · r4: 3,630 (87.7%) |
| 9×9-hard | r5: 4,011 (100.0%) |
| 6×6-easy | r2: 4,151 (100.0%) |
| 6×6-medium | r3: 2,908 (70.1%) · r4: 1,242 (29.9%) |
| 6×6-hard | r5: 4,038 (100.0%) |

Pool-wide rung values present: **{2, 3, 4, 5}**. No r=6, no r=0/1 — Expert and Beginner correctly
absent. **These figures reproduce the prediction's histogram table exactly**, which is the expected
result: the same records, read the same way.

---

## Run mechanics

**The instrument is `spike/t_score.py`** — read-only, Python, no dependencies. It lives in `spike/`
rather than `engine/tool/` because that directory is Dart-only and CLAUDE.md reserves `dart` command
invocation to Rohan's terminal.

**⭐ PRE-FLIGHT: THE TRANSCRIPTION SELF-VERIFIES AGAINST SOURCE.** `tierFor` is transcribed in the
scorer rather than called through a Dart build. **A drift checker running against a drifted
transcription is worthless**, so before scoring anything the tool parses
`engine/lib/src/tier_table.dart` and aborts unless the parsed `_byRung`, the `?? Difficulty.hard`
fallback, and `_capFor` all match its constants exactly. It printed the verified table on this run.
⚠️ **An abort is not a bar failure** — it means nothing was scored.

**⛔ WHAT DID NOT RUN, DELIBERATELY:**

- **NO REGRADE.** T reads the **baked** `r` off each record — the `r` field written by
  `PackRecord.toJson`, the same field `pool_loader.dart` reads. `Grader` was never invoked, and the
  `p` and `s` payloads were never decoded. **T reads what is baked; it does not re-derive it.**
  Re-deriving `r` is check 8's job and PG4 already did it.
- **NO CP-SAT.** Uniqueness is not T's question. PG4 settled it at 600/600.
- **NO WRITES ANYWHERE UNDER `pool/out`.** No manifest rewrite, no shard replay. ⚠️ **There is no
  write-hazard tier here, unlike PG4 checks 4/6/7** — T has no tool that could mutate the artifact
  under validation, so the scratch-root discipline those checks needed does not apply. Verified
  after the run: nothing under `pool/out` was modified.

---

## ⚠️ Honest scope — what a green T does NOT say

- **This is CONFIRMATION, NOT DISCOVERY, and the prediction said so before the run.** The histogram
  had already been read; the pool was already built; every record already carried its `r`. The
  locked document is explicit that it "does not predict an unknown distribution." **A green here
  means the pool's tier labels are the ones the current table assigns — it does not mean a
  distribution was discovered.**
- ⛔ **T DOES NOT ESTABLISH THAT THE TIERS FEEL RIGHT, AND THIS WAS FORESEEN.**
  `docs/engine_history.md` recorded the caution well before this run: rung 4 "may not be settleable
  from a rung histogram at all, since the histogram says how many puzzles land on rung 4, not
  whether they *feel* Medium." **That remains true and unaddressed.** B establishes that every
  boundary is *exercised by the data*, which is a structural property. **It is not playtesting, and
  no bar here is a substitute for it.**
- **LISTED ONLY — the reserve was scored out.** 25,940 records across 187 listed packs. The pool
  also holds 201 reserve packs / 58,641 records, excluded because they do not ship in the initial
  manifest. ⚠️ **The reserve is not out of scope forever: it ships under the SAME TABLE on a
  Model-Y top-up**, so this lock binds it too, and its rung mix differs slightly from listed.
- **Bar A is weak by construction** and was labelled so in advance; it cannot fail without something
  having gone wrong upstream of T.
- **Bar D checks self-consistency, not correctness of `r`.** It proves the pool agrees with the
  table. It does not prove any individual `r` was graded correctly — that was PG4 check 8, on a
  600-record sample.
- **The cross-geometry asymmetry is unresolved by design.** A 9×9 Medium (87.7% rung 4) and a 6×6
  Medium (70.1% rung 3) carry the same label at different internal difficulty. The prediction
  records this as an **observed, deliberately accepted** property with a ship-as-is decision. **This
  run measured it again and changed nothing about it.**

---

## What this binds

**Per `b237b4d`, all three green means the current `TierTable._byRung` IS the shipping calibration.
T's prediction is CONFIRMED and the table is LOCKED. No boundary moves, no id churn, no
re-derivation. T CLOSES.**

⛔ **THE NEXT GATE IS PROMOTION TO `app/`.** The fixed order stands and this run advances it by one:

```
generate [DONE] → validate/PG4 [DONE] → calibrate T [DONE, this document] → promote to app/ → ship
```

**What the lock actually buys:** the coordinate id `(gridSize, tier, genSeed, index)` cannot now
move underneath a promoted pool. Tier is baked into that id, so a post-promotion `_byRung`
recalibration would renumber puzzles across tiers and stale the client's `{puzzleId → lastServedAt}`
record — the LRS-corruption path. **That path is closed by deciding not to move the table, which is
what this document does.** ⚠️ **The prediction's cost section stands as the record of what a future
recalibration WOULD cost** — the three value-pinning test sites, the ~99.4% id churn, the manifest
`fileHash` rewrite — and is not retired by the lock; it is what a post-v1 re-tier would have to pay.

⚠️ **ONE STALE POINTER, NOT FIXED HERE.** `docs/engine_history.md`'s register still carries T as
"gated on whatever ends up making the pool buildable, or removed entirely under external sourcing —
not decided." That was written before PG0's answer landed and is now false in both clauses. **Flagged
rather than edited**, so the fix lands in its own reviewed docs touch rather than being folded into a
result document.
