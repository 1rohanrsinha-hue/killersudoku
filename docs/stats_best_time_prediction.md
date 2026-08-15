# stats_best_time_prediction.md — the best-time and eligibility arithmetic, LOCKED BLIND

**Pre-registered bars for what the stats rung's arithmetic must do, written BEFORE any stats
code exists.** Locked blind: no store, no `read`, no `recordGameStarted`, no
`recordGameCompleted`, and no call site has been written at the time this is committed.

Read alongside `CLAUDE.md` (the stats model, and the hints clause this rung corrects — **it wins
on any conflict**), `docs/STATS_SCREEN_DESIGN.md` (the design these bars score, especially §1's
ported rules, §2.5's API and §5's envelope), and `docs/GAME_SCREEN_DESIGN.md` §4.3 (the
mistake/conflict split, which the loss bar depends on).

⚠️ **THIS IS A SCORED PREDICTION, NOT A DESIGN.** It follows
`docs/lifecycle_observer_prediction.md`'s genre — BEHAVIOURAL bars locked blind — rather than
`docs/pg4_prediction.md`'s numeric one. There is nothing to measure here; there is something to
be wrong about.

⛔ **THE BARS ARE SCORED AS WRITTEN AND ARE NEVER MOVED.** This project has falsified bars before
and kept them falsified — the Hard-yield run's B1c/B2b/B2c, and the givens sweep's B1a, whose
favourable endpoints-only reading was available and declined. **A bar that turns out to be
awkward is a finding, not a drafting error.** If an implementation is good and a bar still fails,
the bar fails.

---

## 0 — The thesis, and what falsifies it

⭐ **THESIS: the eligibility arithmetic is Splendid's, unchanged, and a REPLAY is the only thing
that suppresses a best time.**

**Falsified if either holds:**

1. **A stored `bestTimeSecs` ever disagrees with the `isNewBest` that was returned alongside it**
   — in either direction. This is the property the whole shape exists to guarantee, and it is
   guaranteed structurally rather than by care: the return is decided in the same expression
   that decides the stored value.
2. **A non-replay completion fails to compete for the best time** — for any reason, including a
   hint, a resume, a mistake short of the limit, or a pause.

⚠️ **THE THESIS IS ABOUT ARITHMETIC AND GATING, NOT ABOUT WHEN THE WRITE RUNS.** Whether
`_checkWin` awaits the write, and whether the once-only `_completed` guard survives becoming
async, is prediction doc 2's subject. **Do not score a doc-2 failure against a bar here, and do
not rescue a bar here with a doc-2 result.**

---

## 1 — What is under test

- `StatsRecord`'s fields and its derived `successPercent`.
- The store's `recordGameStarted` and `recordGameCompleted`, including the
  `eligibleForBestTime` parameter and the returned `isNewBest`.
- The **call-site gating**: which game outcomes reach which write, and with what
  `eligibleForBestTime` value.
- `_isReplay`'s two write sites (`_onPlayAgain` and `_restoreFromSnapshot`) as INPUTS to that
  gating.
- The tolerant decode's effect on arithmetic — what a corrupt record counts as.

## 2 — What is NOT under test

⛔ **Out, and a failure in any of these is scored elsewhere or nowhere:**

- The `_checkWin` async conversion and the once-only guard — **prediction doc 2**.
- The screen's rendering, row derivation and ordering — `STATS_SCREEN_DESIGN.md` §3 and §7.
- The envelope's decode table and its two discriminating cases — `STATS_SCREEN_DESIGN.md` §5.3,
  scored at ENV. ⚠️ **E10 and E11 DEPEND on ENV having landed correctly, but do not score it** —
  they score what the arithmetic does GIVEN an honest restore.
- Key naming, store shape, and the static-vs-instance call — settled in the design, not
  falsifiable.

---

## 3 — The bars

**Scored at:** `ST1` = store unit tests; `ST2` = the write wired to the game screen; `ST3` = the
best-time feedback commit. ⭐ marks load-bearing.

### E1 ⭐ — a first completion sets the record

A completion of a `(gridSize, tier)` with **no prior record** stores `bestTimeSecs =
elapsed.inSeconds`, increments `gamesCompleted` to 1, and returns `isNewBest == true`.
*Scored at ST1.*

### E2 — a slower completion competes and loses

A completion slower than the stored best leaves `bestTimeSecs` **unchanged**, returns
`isNewBest == false`, and **still increments `gamesCompleted`**. ⚠️ The second half is the one an
implementation gets wrong: losing the best-time race must not suppress the completion count.
*Scored at ST1.*

### E3 ⭐ — a faster completion takes the record

A completion faster than the stored best **replaces** `bestTimeSecs` and returns `true`.
*Scored at ST1.*

### E3b — an EQUAL time is not a new best

A completion whose `inSeconds` **equals** the stored best leaves it unchanged and returns
`false`. ⛔ **The condition is strict `<`, and a re-implementation relaxing it to `<=` is the
exact failure this sub-bar exists to catch** — it would report a new best on every repeat of a
tied time and write a record identical to the one already there. *Scored at ST1, with E3.*

### E4 ⭐ — a replay records the completion and never the record

A completion with `eligibleForBestTime: false` increments `gamesCompleted`, leaves
`bestTimeSecs` **unchanged even when it is FASTER than the stored best**, and returns `false`.

⭐ **THE "EVEN WHEN FASTER" CLAUSE IS THE WHOLE BAR.** A suppression that only holds for slower
replays is indistinguishable from no suppression at all, because a slower run would not have
taken the record anyway. *Scored at ST1.*

### E5 ⭐ — isNewBest is computed where the value is written

**There is exactly ONE site that assigns `bestTimeSecs`, and it is the same expression that
decides the returned `isNewBest`.**

⛔ **SCORED BY ABSENCE AS WELL AS BY BEHAVIOUR: no second best-time comparison exists anywhere in
`app/lib`.** A caller that re-derives "was this a new best?" by comparing against a record it
read separately would pass every other bar here and still be the defect this property exists to
prevent — a "New best time!" label that disagrees with what was stored. *Behaviour at ST1;
absence re-checked at ST3, once the label has a consumer.*

### E6 — a hinted completion is scored identically to an unhinted one

A completion of a game in which hints were used is stored and returned exactly as the same
completion without hints.

⛔ **FALSIFIER, GREPPABLE: any read of `_hintsRemaining`, `hintBudget` or a derived hints-used
value on the stats write path.** This is `CLAUDE.md`'s stale clause being corrected in code —
every completion competes, hinted or not, one best time, no asterisk. *Scored at ST2.*

### E7 — a replay's first digit records a new start, and the BUTTON does not

After `_onPlayAgain`, the **first digit** entered records a `started`, so a replayed-and-completed
game reads `gamesStarted + 1` and `gamesCompleted + 1` against its pre-replay values.

⭐ **THE DISCRIMINATING FIXTURE, NAMED SO THE BAR CANNOT BE SATISFIED VACUOUSLY: AN IMMEDIATELY
ABANDONED REPLAY.** Press "Play this again", enter **no digit at all**, then leave the screen.
**No new `started` is recorded.**

⛔ **WITHOUT THAT FIXTURE E7 WOULD PASS AN IMPLEMENTATION THAT ARMED `started` ON THE BUTTON
PRESS**, because every other case here enters a digit eventually and could not tell the two
triggers apart. The fixture is the only thing in this document that distinguishes
*first-digit-entered* from *reset-pressed*, and `CLAUDE.md`'s stats model names the first
explicitly: a game counts as started on the first digit entered, **not** on opening the puzzle.

⚠️ **THIS IS ALSO WHY `_gameStarted = false` ON REPLAY IS LOAD-BEARING** and not incidental
bookkeeping: it re-arms the once-per-game gate so a real replay counts, while the fixture above
proves an abandoned one does not. *Scored at ST2.*

### E8 — a loss writes nothing

Reaching the mistake limit leaves `gamesStarted`, `gamesCompleted` and `bestTimeSecs` all
unchanged from their values before the losing digit.

⛔ **AND THE ABSENCE IS THE ASSERTION.** The bar is not "the loss is recorded as a loss" — there
is no such field. Losing is captured only by `gamesStarted` having incremented earlier while
`gamesCompleted` did not. *Scored at ST2.*

### E9 — an abandoned game counts against success

A game started and never finished leaves `gamesCompleted` unchanged, so `successPercent` is
strictly below 100. *Scored at ST1 (arithmetic) and ST2 (the started write actually firing).*

### E10 ⭐ — a notes-only game, backgrounded and resumed, is counted correctly

**Enter only pencil marks; background (which persists a save); resume; then play to completion.
The record reads `gamesStarted == 1` and `gamesCompleted == 1`.**

⭐ **SCORED AS INTENDED BEHAVIOUR, WHICH IS ONLY TRUE BECAUSE THE ENVELOPE RESTORES
`gameStarted` HONESTLY.** Under the forced `_gameStarted = true` this path produced a completion
with **no** start — `gamesCompleted` exceeding `gamesStarted`, and a table row showing "—" for
Played beside a real Best Time. **This bar is the reason `gameStarted` is persisted at all**, and
if it fails, the envelope is wrong rather than the arithmetic. *Scored at ST2, and it presumes
ENV.*

### E11 ⭐ — a resumed replay stays ineligible

**Lose; replay; enter digits; background; resume; complete faster than the stored best. The
record does NOT change, and `isNewBest` is `false`.**

⭐ **A LIVE BAR, SCOREABLE, BECAUSE `isReplay` RIDES THE ENVELOPE.** Without that field this is
the resumed-replay hole Splendid closed at its own v4: the replay flag would die at the
background boundary and the resumed run would be scored as a fresh game. **The bar is what proves
`_isReplay`'s second write site is real** rather than a field that is written and never read
back. *Scored at ST2, and it presumes ENV.*

### E12 — corrupt and absent both read as zero, and neither throws

A missing key and a malformed stored value each decode to
`StatsRecord(gamesStarted: 0, gamesCompleted: 0)` with a null `bestTimeSecs`, and a completion
written **over** a corrupt record succeeds rather than throwing.

⚠️ **THE SECOND HALF IS THE ONE WORTH TESTING.** Reading a corrupt record as zero is easy; the
failure shape is a write path that reads-modifies-writes and propagates the decode failure
instead of starting from zero. *Scored at ST1.*

### E13 — best times are stored in TRUNCATED seconds

`bestTimeSecs` is `elapsed.inSeconds`, so a 59,900 ms solve stores **59**, not 60.

⚠️ **PRE-REGISTERED SO IT IS NOT "IMPROVED" LATER.** Rounding would be defensible in isolation
and would make every future stored time incomparable with every already-stored one, with nothing
to signal the change. *Scored at ST1.*

### E14 — successPercent is null, never zero, at no activity

With `gamesStarted == 0`, `successPercent` returns **null**, and the row renders `—` rather than
`0%`.

⚠️ **NULL AND ZERO MEAN DIFFERENT THINGS HERE** — "never played" against "played and never
finished" — and collapsing them would show a discouraging 0% on a tier the player has not
touched. *Arithmetic at ST1; rendering at ST4.*

---

## 4 — What a wrong implementation looks like

Pre-registered so a failure is recognised rather than debugged:

- **A "New best time!" label on a run that stored nothing** — E5 broken; the caller re-derived
  the comparison instead of using the returned value.
- **A replay quietly taking the record** — E4 broken outright, or E11 broken only after a
  background/resume cycle, which is the harder half to notice.
- **`gamesCompleted` exceeding `gamesStarted`** — E10 broken; visible as a success percentage
  above 100, or as a Best Time on a row reading "—" for Played.
- **A `started` on every replay button press** — E7's fixture broken; visible as a success
  percentage that falls every time the player looks at a lost board and leaves.
- **A tied time reported as a new best on every repeat** — E3b broken.
- **A hinted solve silently declining to compete** — E6 broken; the stale `CLAUDE.md` clause
  implemented instead of the corrected one.
- **A loss decrementing, or writing, anything** — E8 broken.

---

## 5 — Scoring discipline

- Each bar is **HELD**, **FALSIFIED**, or **NOT SCORED**, and the reason is recorded beside it.
- ⛔ **A bar is never rewritten to match what happened.** If the implementation is right and the
  bar is wrong, the bar is FALSIFIED and the finding is that the prediction was wrong — which is
  information, and is the reason for locking it blind.
- ⛔ **A partially-satisfied bar is FALSIFIED, not half-held**, unless it was written with
  explicitly separable clauses (only E3/E3b are).
- ⚠️ **E10 and E11 presume ENV landed correctly.** If either fails, the FIRST question is whether
  the envelope round-trips its two new fields — not whether the arithmetic is wrong. **Scored
  against the arithmetic either way**, with the cause recorded.
- The result is written to `docs/stats_best_time_result.md`, which is authoritative for what was
  scored; this file stays as the record of what was predicted.
