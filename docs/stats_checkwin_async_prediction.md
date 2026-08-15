# stats_checkwin_async_prediction.md — the _checkWin async conversion, LOCKED BLIND

**Pre-registered bars for what must remain true when `_checkWin` stops being synchronous.**
Locked blind: the conversion has not been written, no stats call exists in the method, and
`_checkWin` is still `void` at the time this is committed.

Read alongside `CLAUDE.md` (the discipline, and the applause rung's stated reason for the
current shape — **it wins on any conflict**), `docs/GAME_SCREEN_DESIGN.md` (§2.1's mutation
path, §3's win condition, §8.1's scope line) and `docs/STATS_SCREEN_DESIGN.md` (§8's sequence,
which puts this at ST2).

⚠️ **THIS IS A SCORED PREDICTION, NOT A DESIGN**, in the same behavioural genre as
`docs/lifecycle_observer_prediction.md` and P1.

⛔ **THE BARS ARE SCORED AS WRITTEN AND ARE NEVER MOVED.**

---

## 0 — What is being changed, and why it needs a prediction at all

**`_checkWin` becomes `Future<void>` and awaits `recordGameCompleted`, so `isNewBest` is known
before the completion dialog is raised.** That is Splendid's shape, ported.

⛔ **IT RE-OPENS A PROPERTY THE CODE CURRENTLY DEFENDS IN ITS OWN COMMENT.** `_checkWin`'s
comment states that the method is `void` and SYNCHRONOUS and that the once-only property
"depends on it staying that way: an await here would yield between the `_completed` flip and the
dialog." **A change that contradicts a comment written to prevent exactly that change is the
kind that gets a locked prediction rather than a design paragraph.**

⭐ **THESIS: the once-only terminal guard SURVIVES the conversion, because Dart runs an async
function body synchronously up to its first `await`, and the `_completed` flip stays inside that
synchronous prefix.** This is Splendid's own stated reasoning at its `_onDigit` tail, where the
comment records that `_checkWin`'s "synchronous prefix sets `_completed` before it yields, so
the following `_saveGame()`'s completed-guard still suppresses the terminal-move save exactly as
before."

⛔ **FALSIFIED IF THE FLIP MUST MOVE BELOW AN AWAIT FOR ANY REASON.** At that point the guard
stops being structural and becomes a matter of care, and **the correct response is to REJECT the
conversion and fall back to a rejected alternative in §4 — not to patch around it.**

---

## 1 — What is under test

The body of `_checkWin` and its two call sites, plus everything whose correctness currently
rests on that method being synchronous: the terminal guard in `_persist`, the once-only dialog,
the confetti, the applause, and the frozen clock the dialog displays.

## 2 — What is NOT under test

⛔ **Out, and a failure in any of these is scored elsewhere:**

- **The arithmetic** — what a completion stores and returns. That is P1's E1 through E14.
- The store's shape, key and decode posture.
- The envelope's two new fields and its version gate — `STATS_SCREEN_DESIGN.md` §5.3, at ENV.
- The `_persist` save-corruption race and its deep-copy fix, which the persistence rung already
  closed and which this conversion does not touch.

---

## 3 — The bars

⭐ marks load-bearing. All are scored at ST2 unless stated.

### C1 ⭐ — the terminal guard still withholds the save

A winning digit leaves `_persist` having written **NO** save.

⛔ **THE EXISTING NAMED TEST THAT ASSERTS THIS ABSENCE MUST PASS UNCHANGED.** It was written by
the persistence rung against the synchronous shape, and it asserts the absence of the write
rather than the state of the flag. ⚠️ **EDITING THAT TEST TO ACCOMMODATE THE CONVERSION FALSIFIES
THIS BAR** — the whole point is that the conversion is invisible to it.

### C2 ⭐ — exactly one completion dialog per win

No rebuild, no hint, and no subsequent digit raises a second dialog.

**The mechanism, so the bar is checkable rather than merely observed:** `_checkWin`'s own guard
returns early once `_completed` is set, and `_onDigit` refuses input on the same flag — so a
digit entered *during* the await cannot re-enter.

⭐ **THE DISCRIMINATING FIXTURE, NAMED SO THE BAR CANNOT BE SATISFIED VACUOUSLY: A SECOND INPUT
DISPATCHED WHILE THE WRITE IS STILL IN FLIGHT.** Enter the completing digit; then, **before
`recordGameCompleted`'s future resolves**, dispatch a second digit (or a hint). **Assert exactly
one dialog.**

⛔ **WITHOUT AN IN-GAP SECOND INPUT, C2 AND C3 PASS AN IMPLEMENTATION WHOSE GUARD DOES NOTHING.**
Every ordinary win test enters its winning digit and stops, so **nothing ever tests re-entry** —
and a guard that is never exercised is indistinguishable from no guard at all. The gap this bar
is about did not exist before the conversion; **the fixture is the only thing in this document
that opens it deliberately.**

⚠️ **THIS REQUIRES A STORE WHOSE WRITE THE TEST CAN HOLD OPEN** — a completer-gated fake, in the
idiom the persistence rung already used to force its save-corruption window. **A fake that
resolves immediately cannot exercise this bar**, because there is no gap to dispatch into.

### C3 ⭐ — exactly one recordGameCompleted per win

One win produces one write. ⚠️ **Distinct from C2 and not implied by it:** a shape that raised
one dialog while writing twice would pass C2.

**Scored against C2's in-gap fixture**, and for the same reason: without a second input during
the await, nothing can produce a second write to count.

### C4 ⭐ — the synchronous prefix holds the whole terminal transition

**`_completed = true`, `_stopClock()` and the confetti `play()` all execute ABOVE the first
`await`; the `isNewBest` read and the dialog execute below it.**

⭐ **THIS IS THE THESIS AS A BAR.** Every other bar here is downstream of it: C1, C2 and C3 all
hold *because* of this ordering, and if it is violated they fail together.

### C5 — the values the write consumes are captured before the gap

`elapsed`, `difficulty`, `gridSize` and the replay flag are read into **locals before the
await**, not off the fields after it.

⚠️ **NOT STYLE.** A pause or a background transition during the gap can move the clock, and
`_onPlayAgain` can clear the flags — so a field read after the await is a read of a state that
may no longer describe the game that was won. Splendid captures these locals explicitly.

### C6 ⭐ — the mounted guard sits between the await and the dialog

`if (!mounted) return;` after the await and before any `context` use.

⚠️ **CORRECTNESS FIRST, LINT SECOND.** The guard is required because the screen can be disposed
during the gap. `use_build_context_synchronously` is expected to flag its absence as well, which
would make the analyze-0 gate a second net — **but the bar is the guard, not the lint**, and it
is scored by behaviour (a win on a screen torn down mid-write raises nothing and throws nothing).

### C7 — the call sites stay synchronous

Both callers — `_onDigit` and `_onHint` — invoke `_checkWin` as `unawaited(...)`, and **neither
becomes `async`**.

⛔ **`await _checkWin()` AT A CALL SITE IS A FAILURE OF THIS BAR EVEN THOUGH IT WOULD "WORK".**
It would push `_onDigit`'s remaining tail — the terminal checks and `_persist()` — past an async
gap, reordering a sequence `GAME_SCREEN_DESIGN.md` §2.1 fixes and the persistence rung depends
on.

### C8 ⭐ — the applause is never awaited on this path

`_playApplause()` stays `unawaited`.

⛔ **UNDER `flutter_test` THE AUDIO PLUGIN IS UNREGISTERED AND `play` NEVER RESOLVES.** A future
that never completes, awaited anywhere on this path, **hangs the suite rather than failing it** —
the worst failure shape available here, because a hang reports nothing about its cause. **The
named audio-dead win test must still pass.**

⚠️ **THIS BAR IS WHY THE CONVERSION IS RISKIER THAN IT LOOKS:** the method is being changed from
one that cannot await into one that does, and there is already a pending-forever future sitting
in it.

### C9 — the confetti is unmoved

It still fires on the winning frame, from the synchronous prefix, and its reduce-motion gate
stays **at the mount** — absent from the tree rather than mounted and inert.

⚠️ Pre-registered because the conversion invites tidying the terminal block, and moving the
`play()` below the await would delay the burst by a network-free but real prefs round trip.

### C10 — the frozen clock still reads the winning move

The dialog displays the time `_stopClock` flushed, not a later value.

**The mechanism:** `_stopClock` runs in the synchronous prefix and writes the final elapsed into
the notifier; the dialog reads that value once rather than listening. ⚠️ **If `_stopClock` moved
below the await, the displayed time would include the write's duration** — small, real, and
exactly the kind of drift that is invisible in a test and wrong on a device.

---

## 4 — The rejected alternatives, recorded so they are not re-proposed

Both were available when Q5 was decided, and both remain the correct fallback **if the thesis is
falsified**:

- **Fire the write `unawaited` and show no best-time line.** Keeps `_checkWin` synchronous
  entirely. Costs the "New best time!" feedback, which is ST3's whole content.
- **Fire the write `unawaited`, then update the dialog when it lands.** Keeps the method
  synchronous and preserves the feedback, at the cost of a dialog that changes after it is
  raised, plus a second `mounted`-guarded `setState` against a dialog route.

⛔ **NEITHER IS A PATCH ON A FAILED CONVERSION — EACH IS A DIFFERENT SHAPE.** If C4 fails, the
response is to take one of these, not to move the flip and keep going.

---

## 5 — What a wrong conversion looks like

- **Two completion dialogs**, or one dialog over a board that accepted another digit — the flip
  moved below the await (C4, C2).
- **A won board offered as Resume on the next launch** — the terminal guard lost (C1).
- **A dialog reading "New best time!" on a run that stored nothing** — the dialog raised before
  the write landed. ⚠️ **This is where P1's E5 and this doc meet**, and a failure here should be
  scored against BOTH: E5 for the disagreement, C4 for the ordering that caused it.
- **The suite hanging rather than failing** — something on the path awaited the applause (C8).
- **A time in the dialog that is a beat slow** — `_stopClock` moved below the await (C10).
- **An exception after a screen teardown mid-write** — the mounted guard missing (C6).

---

## 6 — Scoring discipline

- Each bar is **HELD**, **FALSIFIED**, or **NOT SCORED**, with the reason recorded beside it.
- ⛔ **A bar is never rewritten to match what happened.**
- ⚠️ **C1 is scored by running the EXISTING test unmodified.** If that test needed editing, C1 is
  FALSIFIED regardless of whether the edited version passes.
- ⚠️ **C2 and C3 are NOT SCORED unless the in-gap fixture exists.** A pass without a second input
  dispatched during the await is a vacuous pass and must be recorded as NOT SCORED rather than
  HELD.
- ⚠️ **A hang is a FALSIFICATION of C8, not an inconclusive run.** A suite that does not
  terminate has told you something.
- The result is written to `docs/stats_checkwin_async_result.md`; this file stays as the record
  of what was predicted.
