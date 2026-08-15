# Lifecycle Observer Split — Prediction (pre-measurement, blind)

**Committed BEFORE commit 3 of the persistence rung is written, and before any
lifecycle test exists.** Pre-registers what the WidgetsBindingObserver split does:
which AppLifecycleState event drives which handler, what each of the three tests
observes, and the two things the observer deliberately does NOT do yet (offset,
flush).

---

## The priors

1. **Splendid's split is `inactive → save`, `paused → pause`, both gated on
   `_gameStarted`** [prior: recon — main.dart:711-735], with `_rewardedAdShowing`
   short-circuiting before either. ⚠️ **The iOS ordering claim — that `inactive`
   precedes `paused` on every background transition, so save fires earliest and
   pause waits for true backgrounding — is stated from Splendid's design
   rationale, NOT measured here.** Android's sequence has historically differed,
   and CLAUDE.md flags Android as the untested platform. No bar below observes
   real event ordering on either platform (see NOT A BAR).

2. **Killer has no ads** [prior: recon 2c — one comment, no dep]. The observer is
   built ad-naive; the `_rewardedAdShowing` short-circuit is NOT ported, but the
   seam is shaped so an `_adShowing`-style guard drops in later, recorded in a
   comment.

3. **Killer's `_onPause`/`_onResume` carry a terminal guard** [prior: recon 1c —
   `if (_completed || _failed) return`]. `_onPause` calls `_stopClock` +
   `setState(_paused = true)`. The lifecycle handler reuses `_onPause`; it does
   not hand-roll a second pause path.

4. **`_persist()` writes plain `_stopwatch.elapsed.inMilliseconds` AND carries its
   own terminal guard** [prior: commit 2 — `_persist`'s first line is
   `if (_completed || _failed) return;`, :1235]. NO offset field exists yet —
   `_elapsedAtRestore` is commit 4's. The backgrounding save writes exactly what
   `_persist` already writes, and writes NOTHING on a won or lost game.

5. **`flush()`'s store lives in SelectionScreen, not GameScreen** [prior: recon
   1e]. The observer does NOT wire flush this commit; it is deferred to commit 5.

---

## THE PREDICTION

### Bar L1 — the event→handler split, asserted per event  (⭐ LOAD-BEARING)

`didChangeAppLifecycleState`, with the game started and NON-TERMINAL:

| event | predicted effect |
|---|---|
| `AppLifecycleState.inactive` | a save is written via `_persist`, whose terminal guard still applies; `_paused` UNCHANGED |
| `AppLifecycleState.paused` | `_onPause()` runs (clock stops, `_paused == true`); NO save |
| `AppLifecycleState.resumed` | neither save nor pause fires from the handler |
| `AppLifecycleState.detached` | neither fires (see risk) |

**Predicted: HOLDS as tabled.** ⚠️ Asserted per event, never in aggregate — a
handler that saved on BOTH inactive and paused would pass a test that only checked
"a save happened after backgrounding". The `inactive` test must assert `_paused`
did NOT flip; the `paused` test must assert NO second save beyond what inactive
already wrote.

⛔ **The inactive row is load-bearing on fixture choice.** Because `_persist`'s
terminal guard means a won/lost game writes nothing — correctly — the fixture MUST
be a live, non-terminal game. A test that backgrounds a finished game and asserts a
save would fail, and fail confusingly. The bar is scored on a live game only.

⛔ **The honest risk: `detached`.** Splendid's split names only inactive/paused;
`detached` falls through to neither. If Killer's handler treats `detached` as a
save trigger, that's a DEVIATION from Splendid, scored as written — not silently
folded in. Predicted: falls through to neither, matching Splendid.

### Bar L2 — the `_gameStarted` guard  (structural)

An observer event on an unstarted game (before first digit / before the game is
live) neither saves nor pauses. **Predicted: HOLDS.** ⚠️ The fixture must fire the
event on a genuinely unstarted game — a started-then-tested fixture would pass a
handler with no guard at all.

### Bar L3 — observer registration is symmetric  (structural)

`addObserver(this)` in `initState`, the mixin on the `with` clause, and
`removeObserver(this)` in `dispose`. **Predicted: HOLDS.**

⭐ **The dispose half is scored BEHAVIOURALLY, not by registry inspection.**
`WidgetsBinding` exposes no public observer list, so `removeObserver` cannot be
asserted directly. It is observable by consequence: dispose the screen (pump a
different widget), then dispatch a lifecycle state — if the observer were still
registered, the disposed `State` would take `setState` and throw. So the bar is
"fire an event after dispose, assert no error", NOT "inspect the registry". The
`addObserver` half plus the `with` clause are structural/source-level.

### ⬜ NOT A BAR

- **The sticky pause on resume is a PREDICTED, INTENDED consequence — not a
  defect.** Because the `resumed` row fires neither handler, returning from
  background leaves the game paused with the overlay up, requiring a manual "Tap
  to resume". This is Splendid's deliberate anti-cheat behaviour and the most
  visible change this commit makes to how the app feels. Recorded here so a future
  reader does not read the sticky pause as a bug the tests missed.
- **No offset.** The save writes plain elapsed; the two-hop clock identity is
  commit 4 (C1/C2/C3). A green here says NOTHING about restore arithmetic.
- **No flush.** Deferred to commit 5; not exercised here.
- **No device verification.** These are `flutter test` bars driving the handler
  DIRECTLY, so no bar here observes real inactive→paused ordering on either
  platform. Real iOS/Android event sequencing is out of scope.
- **No ad-pause behavior.** Killer has no ads; the seam is shaped, not tested.

---

## What each outcome binds

- **L1+L2+L3 hold** → the observer ships; commit 4 (restore + offset) proceeds.
- **L1 fails on the inactive/paused split** → the split is wrong; fix before any
  restore work sits on top of a save that fires on the wrong event.
- **L1 fails on `detached`** → deviation from Splendid; decide whether Killer
  WANTS the deviation before scoring it a bug.

## What would falsify the thesis

Thesis: *Killer copies Splendid's inactive/paused split verbatim, ad-naive, and
the split behaves identically.* Falsified if save and pause cannot be driven by
different events without reintroducing the ad guard, or if the `_gameStarted`
gate cannot be expressed on Killer's state.
