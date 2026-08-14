# Clock Restore Arithmetic — Prediction (pre-measurement, blind)

**Committed BEFORE the restore path is written.** Pre-registers the three clock claims the
persistence rung turns on. The clock is the field most likely to be restored *plausibly but
wrongly* — a wrong elapsed time looks like a working resume and corrupts every best time
that is ever built on top of it.

---

## The priors

1. **Killer's `_stopwatch` is `final` WITH AN INITIALIZER** [prior: recon —
   `game_screen.dart`, `final Stopwatch _stopwatch = Stopwatch();`], where Splendid's is
   `late Stopwatch` and its restore REASSIGNS it [prior:
   `sudoku-app/app/lib/main.dart` — declaration `late Stopwatch _stopwatch;`, restore
   `_stopwatch = Stopwatch();`]. **Splendid's restore line is uncopyable into Killer.**

2. **Killer has NO offset field.** Splendid carries `Duration _elapsedAtRestore =
   Duration.zero;` and writes `elapsedMs: (_stopwatch.elapsed + _elapsedAtRestore)
   .inMilliseconds` at save [prior: `main.dart` `_saveGame`]. Killer has no such field and
   no `elapsedMs` anywhere [prior: recon — full `_stopwatch`/`_ticker`/`_elapsed` grep].

3. **Killer already mutates the stopwatch in place** — `_restartClock()` does
   `..stop() ..reset() ..start()` [prior: `game_screen.dart`]. **This is why the `final`
   survives:** the offset-field route needs no reassignment.

4. **Three existing sites read the clock into the notifier** — `_startTicker`, `_stopClock`
   and `_restartClock` [prior: recon]. Any offset must be added at all three or the
   displayed time and the saved time disagree.

5. **Splendid documents a pre-existing bug on exactly this path** — its reset zeroes
   `_elapsedAtRestore` with the comment that without it *"resetting a resumed game restarts
   the clock at the restored elapsed time instead of zero"* [prior: `main.dart`, reset
   path]. **Killer inherits the hazard the moment it inherits the field.** C2 exists
   because this bug is already known to be reachable in the source we are porting from.

6. **`_onResume` carries a terminal guard and calls `setState`** [prior: recon —
   `if (_completed || _failed) return; … setState(…)`], neither of which is correct on an
   `initState` restore path. Splendid's restore consequently starts its ticker inline under
   `if (!snap.paused)` rather than calling its own resume handler.

---

## THE PREDICTION

### Bar C1 — the save/restore arithmetic is an identity  *(⭐ LOAD-BEARING)*

`elapsedMs` written at save equals `(_stopwatch.elapsed + _elapsedAtRestore)`, and a
restore that seeds `_elapsedAtRestore = Duration(milliseconds: snap.elapsedMs)` with a
freshly-zeroed stopwatch yields a displayed elapsed equal to the saved value.

Predicted to hold ACROSS A SECOND HOP: save → restore → save again must preserve the total,
not merely the first leg. ⚠️ **A single-hop test cannot distinguish "the offset is added"
from "the offset replaces the stopwatch"** — both give the right answer once. **The bar is
the two-hop identity.**

⛔ **THE FIXTURE PRESCRIPTION, NOT MERELY A SCORING CAVEAT: THE TWO-HOP TEST STOPS THE
STOPWATCH BEFORE EACH COMPARISON.** A running `Stopwatch` is a wall clock, so a comparison
taken against a live clock is flaky BY CONSTRUCTION — and flaky in the direction that reads
as a rounding bug rather than as a test defect. Stopping before each of the two comparisons
is part of what this test IS. **A test that omits it is not this bar run badly; it is a
different and weaker bar, and must not be scored as this one.**

**THE PRIMARY BAR IS EXACT EQUALITY UNDER A STOPPED CLOCK. Predicted: HOLDS.**

⛔ **TOLERANCE IS NOT LICENSED UP FRONT.** A tolerance form is admissible ONLY IF the
implementation turns out to FORCE a running-clock comparison — that is, only if the fixture
prescription above proves unachievable against the shipped code. In that case, and only
then, the bar is scored *held-with-tolerance*, with the reason it could not be run as
written recorded alongside the score. ⚠️ **Reaching for a tolerance because exact equality
came back RED is re-scoring, not fallback.**

### Bar C2 — `_restartClock` zeroing the offset prevents inherited time  *(⭐ LOAD-BEARING)*

After restore-then-replay, elapsed reads **zero**, not the restored value. The mechanism is
`_restartClock` zeroing `_elapsedAtRestore` alongside its existing
`..stop() ..reset() ..start()` and its `_elapsed.value = Duration.zero` flush.

**Predicted: HOLDS — but ONLY IF the zeroing line is written**, and prior 5 says the
equivalent line is a bug Splendid had to fix. **This bar is predicted to FAIL against an
implementation that ports `_elapsedAtRestore` without touching `_restartClock`**, which is
the most likely way to write it: the offset field and the replay path are in different
regions of the file and nothing links them.

⛔ **The sequence must be RESTORE-THEN-REPLAY, not replay alone.** A replay from a fresh
game has a zero offset already and passes trivially — that fixture would score the bar
green while testing nothing. **This is the single easiest way to get a false pass in the
whole rung.**

⭐ **AND THAT FIXTURE EXERCISES BOTH PARKED DECISIONS AT ONCE — RECORDED HERE SO THE TWO
STAY COUPLED IN THE RECORD.** Replay-vs-clear is RESOLVED TO CLEAR, so the replay path that
zeroes `_elapsedAtRestore` is also the path that CLEARS the save. A restore-then-replay
fixture therefore exercises the offset-zeroing AND the clear in one sequence. ⚠️ **They are
two separable claims sharing one fixture, not one claim** — if it goes red, establish WHICH
of the two moved before fixing anything.

### Bar C3 — the `!snap.paused` ticker gate  *(structural)*

Reaching the restore by **setting fields directly, NOT via `_onResume`**: the ticker is
non-null iff the save was unpaused, and `_paused` matches the saved value in both cases.
Both branches asserted — a saved-paused restore leaves `_ticker` null and the clock frozen
at the restored value; a saved-unpaused restore has a live ticker.

**Predicted: HOLDS.**

⭐ **The "not via `_onResume`" clause is a claim about the TEST, and it is deliberate**
(prior 6): `_onResume`'s terminal guard and `setState` make it wrong for an `initState`
path, so a test that drove resume through it would be exercising a path production does not
take. ⚠️ **If the implementation DOES call `_onResume` from the restore, C3 is scored
FALSIFIED even if the observable clock behaviour is right** — the bar is about the path, and
a bar cannot be re-read after the result.

### ⬜ NOT A BAR

- **Nothing here measures wall-clock ACCURACY** — that the clock advances at one second per
  second is `Timer.periodic`'s job and is not in scope.
- **Nothing here establishes lifecycle behaviour.** Whether elapsed survives a real
  backgrounding needs `WidgetsBindingObserver`, which is a different commit. ⛔ **A green
  C1–C3 does NOT mean "resume preserves the timer on a device."**
- **No device verification.** These are `flutter test` bars. Per CLAUDE.md's status-marker
  rule: analyzer-and-suite green is not device-verified, and Android is untested.

---

## What each outcome BINDS

- **C1–C3 hold** → the offset-field route is confirmed and `_stopwatch` stays `final`. The
  `late Stopwatch` unsealing is then formally declined, with a measurement behind it.
- **C1 fails** → the arithmetic is wrong at the seam; do not wire the lifecycle handler on
  top of it.
- **C2 fails** → expected-failure mode per prior 5; the fix is one line in `_restartClock`,
  and the bar having PREDICTED it is the value delivered. ⚠️ **Check the clear before
  concluding the offset moved** — the shared fixture above covers both.
- **C3 fails via `_onResume`** → the restore is on the wrong path; fix the path, not the
  bar.

## What would falsify the thesis

The thesis is *"Killer can restore the clock WITHOUT unsealing `final _stopwatch`, by
adding Splendid's offset field and zeroing it on replay."* Falsified if the offset route
cannot express a correct two-hop total, or if any of the three notifier-writing sites
(`_startTicker`, `_stopClock`, `_restartClock`) cannot be made consistent without
reassigning the stopwatch. **In that case the honest outcome is to unseal `_stopwatch` to
`late Stopwatch` and say the prediction was wrong** — not to redefine the thesis around
whatever the code ended up doing.
