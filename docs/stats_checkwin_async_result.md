# stats_checkwin_async_result.md — scoring P2, the _checkWin async conversion

**The scored result of `docs/stats_checkwin_async_prediction.md`, locked blind at `136f924`
before any of this code existed.** This file is authoritative for what was scored; the
prediction stays as the record of what was predicted.

⛔ **THE BARS WERE SCORED AS WRITTEN AND NONE WAS MOVED.** One is FALSIFIED, and it is recorded
as falsified even though the property it was protecting survives — because a bar whose test had
to change is falsified regardless of whether the changed version passes, which is P2 §6's own
rule.

---

## 0 — The headline

⭐ **THE THESIS HELD.** The once-only terminal guard survived the conversion, structurally: Dart
runs an async body synchronously to its first `await`, the `_completed` flip stayed in that
prefix, and the four in-gap bars proved it against a write held open on purpose.

⛔ **AND THE CONVERSION INTRODUCED SOMETHING P2 NEVER BARRED: the completion dialog is now
downstream of `SharedPreferences.getInstance()`.** Before ST2 a win raised its dialog
synchronously. Now the dialog waits on the stats write, so a channel that never resolves means
**the player wins and no dialog appears.** This is not a scored bar — no bar covers it — and it
is flagged to `SELECTION_SCREEN_DESIGN.md` §12 item 10 as part of that item's four-call-site
decision. ⛔ **ST2 deliberately did NOT add a `.timeout`**: item 10 says the bounding decision is
owed for all four `getInstance()` call sites at once, and taking it at one site is the
fragmentation that item exists to stop.

⚠️ **HONEST SCOPE ON THAT FINDING.** Item 10 is explicit that the never-resolving `getInstance()`
is a MISSING-PLUGIN condition and **not** evidence of a device defect — *"do not restate it as
'the app can hang'"*. What ST2 establishes is that the SHAPE now sits on the win path. **It does
not establish reachability on a device.**

---

## 1 — The scoreboard

| bar | verdict | how |
|---|---|---|
| **C1** — the terminal guard still withholds the save | ✅ **HELD** | the existing `a WINNING move does not persist` test passed **unmodified** |
| **C2** — exactly one completion dialog | ✅ **HELD** | in-gap fixture |
| **C3** — exactly one `recordGameCompleted` | ✅ **HELD** | in-gap fixture |
| **C4** — the synchronous prefix holds the terminal transition | ✅ **HELD** | in-gap fixture: no dialog while parked, flip already applied |
| **C5** — locals captured before the await | ⚠️ **HELD BY INSPECTION** | not testable — see §3 |
| **C6** — the mounted guard between await and dialog | ✅ **HELD** | teardown-during-the-gap test |
| **C7** — call sites stay synchronous | ⚠️ **HELD BY INSPECTION** | grep of both sites — see §3 |
| **C8** — the applause is never awaited | ⛔ **FALSIFIED AS WRITTEN** | its test had to be re-isolated — see §2 |
| **C9** — the confetti is unmoved | ✅ **HELD** | existing confetti tests passed unmodified |
| **C10** — the dialog reads the flushed time | ⚠️ **HELD BY INSPECTION** | not testable — see §3 |

---

## 2 — C8, and why it is FALSIFIED rather than repaired

**The bar read: "`_playApplause()` stays `unawaited` … the named audio-dead win test must still
pass."**

✅ **THE PROPERTY HOLDS.** `_playApplause()` has exactly one call site and it is
`unawaited(_playApplause())`. The suite does not hang; it failed cleanly. Nothing on the new
async path awaits the applause.

⛔ **THE BAR AS WRITTEN DOES NOT.** The named test asserted the win COMPLETING —
`find.text('Puzzle solved')` — as its proof that audio could not break the win. After the
conversion that assertion went red **for a reason with nothing to do with audio**: the dialog now
waits on the stats write, and the G4 group carries no mock prefs, so the write never resolved.

⛔ **MOCKING PREFS WAS AVAILABLE AND WAS DECLINED.** It would have turned the test green while
leaving it unable to distinguish an audio regression from any other stall on the win path — a
test that passes for the wrong reason, which is worse than one that fails for a visible one.

⭐ **WHAT WAS DONE INSTEAD: the test was RE-ISOLATED onto the audio property alone**, asserting a
completed `pumpAndSettle` (the self-renewing-frame-callback hazard), a null `takeException` (the
swallow), and the terminal transition having run — the last proven through `_onDigit`'s head
guard refusing a second digit, which holds while the stats write is still parked because
`_completed` is set in the synchronous prefix. **It takes no mock prefs and asserts no dialog.**

⛔ **AND IT LOST REAL COVERAGE, WHICH IS THE HONEST COST AND THE REASON THE VERDICT IS
FALSIFIED.** The old test could catch an `await` on `_playApplause()` at the call site; the new
one cannot, because that stall and the stats stall park the same method with the same outward
symptoms and nothing observable runs between them. **The coverage was lost to the conversion, not
to the rewrite.** `unawaited(_playApplause())` is now held by inspection instead.

---

## 3 — The three bars scored by inspection, and why no test covers them

⛔ **RECORDED SO A GREEN SUITE IS NOT READ AS HAVING TESTED THEM.** Each was flagged as
unscoreable-by-test in the plan, before the code was written, rather than downgraded afterwards.

- **C5 — locals before the await.** The observable that would distinguish it is a clock change
  during the gap, and `_onPause` refuses once `_completed` is set, so there is nothing to
  perturb. **Inspection:** `elapsed`, `gridSize`, `difficulty` and `isReplay` are `final` locals
  assigned above the `await`.
- **C7 — call sites stay synchronous.** No `unawaited_futures` lint is enabled, so nothing
  mechanical catches a bare call. **Inspection:** a literal grep returns exactly two call sites,
  both `unawaited(_checkWin())`, and the declarations remain `void _onDigit(int digit)` and
  `void _onHint()`. C1 passing unmodified covers the consequence but not the shape.
- **C10 — the dialog reads the flushed time.** Under `flutter_test` a real `Stopwatch` does not
  move with fake time, so a post-await read renders the same string either way. **Inspection:**
  `_stopClock()` runs in the prefix and its last statement flushes `_elapsed`; the dialog reads
  `_elapsed.value` once rather than listening.

---

## 4 — What the in-gap fixture actually proved

⭐ **C2, C3 AND C4 REST ON A SECOND INPUT DISPATCHED WHILE THE WRITE WAS HELD OPEN**, which is
the fixture P2 required by name. Without it they would have passed against an implementation
whose guard did nothing, because every ordinary win test enters its winning digit and stops.

⚠️ **THE FIXTURE GATES `setValue` ON THE STATS KEY, NOT `_ParkingStore`'s `getAll()`.** By the
time `_checkWin` runs, `_persist` has already resolved `SharedPreferences.getInstance()` and the
instance is memoised, so parking the resolution would not have parked the stats write and the
three bars would have been silently NOT SCORED. **The gate is also armed LATE**, because
`recordGameStarted` writes the same key and a gate armed at construction would have parked it.

**What it showed:** while the write was parked, no dialog was up and the terminal flip had
already applied; a second digit and a hint dispatched into the gap produced no second write and
no second dialog; after release, exactly one dialog and exactly one write.

---

## 5 — Superseded by measurement

⛔ **THE DESIGN'S ST3 ROW IS SUPERSEDED, AND THE CAUSE WAS MEASURED RATHER THAN ASSUMED.**
`docs/STATS_SCREEN_DESIGN.md` §8 scheduled `_isNewBestTime` and the completion dialog's
"New best time!" line as their own commit after ST2. A throwaway probe — a field assigned and
never read, `flutter analyze`, then reverted — returned
`warning • The value of the field '_isNewBestTime' isn't used • unused_field`, so ST2 could not
ship the writer without the reader and hold the analyze-0 gate. **`// ignore: unused_field` was
available and was declined.** The line landed with ST2; the design's §8 ST3 row is history.
