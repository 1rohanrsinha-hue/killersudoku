# rewarded_lifecycle_result.md - scoring the rewarded-hint + lifecycle prediction (H2 commit 5)

**Scores `docs/rewarded_lifecycle_prediction.md`, locked blind at `85430f0`, against the
implementation across three commits: 5a step 1 (schema, `60be9d9`), 5a step 2 (gameplay,
`a38cc85`), and 5b (the lifecycle backstop, `91150fa`).**

STOP: **THE BARS ARE SCORED AS WRITTEN. NONE WAS MOVED, REWORDED OR RETIRED.** All eleven held.
But "eleven of eleven" is the shape that most invites overreading, so this doc keeps two things
separate that a green scoreboard would blur: the bars that gained real-device evidence this cycle
(S1, S3, S4 - confirmed against real Google test ads, closing the prediction's own "no real ad
renders" carve-out), and the bars that hold only under `flutter test` with named blind spots (L4's
overlay, S5/S6/S7's memory-only round-trip, and the mid-ad backgrounding leg that stays device-owed
and was contaminated on the one attempt).

Gates at scoring time: `flutter analyze` 0, `flutter test` **470 passing, 1 skipped** (the 453
after 5a step 1, 467 after 5a step 2, 470 after 5b).

---

## 0 - Scoreboard

| bar | verdict |
|---|---|
| **S1** button in the reserved slot, greyed on the availability triple | HELD (device-confirmed, real ad) |
| **S2** cap enforced at the mutation, not only the button | HELD |
| **S3** grant increments both counters, `hintsUsed` stays honest | HELD (device-confirmed, real ad) |
| **S4** freeze stops the ticker, unfreeze via `_startTicker` | HELD (device-confirmed, real ad) |
| **S5** schema v3, `hintsGranted` round-trips element-wise | HELD (memory-only) |
| **S6** a pre-v3 save decodes with `hintsGranted` defaulted | HELD |
| **S7** malformed `hintsGranted` is rejected, never coerced | HELD |
| **L4** guard above the `_gameStarted` gate | HELD, and PROVEN DISCRIMINATING |
| **L5** `_resumeAfterRewardedAd` check-and-clear makes the double-fire a no-op | HELD (verified, not rewritten) |
| **L6** the flush stays where the store lives | HELD |
| **L7** the stale prose corrected in the commit that makes it false | HELD |

---

## 1 - THE REAL CONTENT: L4 is proven discriminating, not merely green

STOP: **THE STRONGEST EVIDENCE IN THE RUNG.** L4 predicted that the `_rewardedAdShowing` guard
must sit ABOVE the single `if (!_gameStarted) return;`, unlike Splendid's per-branch gate that lets
its guard sit below the split. The build did not trust three passing tests. It temporarily moved the
guard below the gate and re-ran:

| test | guard ABOVE gate (shipped) | guard BELOW gate (forbidden) |
|---|---|---|
| STARTED game | pass | pass |
| UNSTARTED game | pass | **FAIL** (`Found 0 widgets with text "00:01"`) |

The started-game test alone would have scored the misplacement GREEN. Only the unstarted case sees
it - because only on an unstarted game does the gate's early return intercept a mid-ad `resumed`
before the guard can release the freeze. That is exactly the stranded-clock failure L4 exists to
exclude, and it is now demonstrated rather than asserted. Guard restored, grep confirms guard at
:867 above gate at :871.

This is the anti-gaming spine of L4 closed from both sides: a test exists that fails if the guard is
misplaced, and it was shown to fail.

---

## 2 - The bars that gained real-device evidence, and the carve-out that closed

The prediction's section 3 stated plainly: "Not that any real ad renders ... the suite runs
FakeAdService, which shows nothing." An Android emulator session this cycle (API 36, `Medium_Phone`)
reached a live board and drove the real rewarded path. It does NOT re-score these bars - they remain
`flutter test` bars, held on their tests - but it closes the carve-out with observed fact:

- **S1** - the +1 Hint button was greyed at mount (`rewardedReady` false, no ad banked) and un-greyed
  live when a real Google test rewarded ad filled. Both sides of the availability gate, on device.
- **S3** - watched real ads granted hints; the counter reached 8/6 after two grants, i.e.
  `_hintsRemaining` (8) exceeding `hintBudget` (6) - the exact state where the pre-rewrite
  `hintBudget - _hintsRemaining` would compute negative. The display held coherent, confirming
  `_hintsGranted` tracks the overage.
- **S4** - the clock froze across the real ad (same displayed time before and after the ad) and
  resumed running afterward. The freeze-then-clean-release, on a real ad - the half the prediction
  scoped inspection-only because it lives in `GoogleAdService`, unreachable under `flutter_test`.

Two adjacent prior-commit paths also executed for the first time on device, recorded so the earlier
inspection-only scores read honestly in hindsight (neither re-scores its bar):

- **UMP resolved a real TCF consent string** (`IABTCF_TCString`, `gdprApplies 1`) - the consent-layer
  commit's D3/D4 were scored "no test resolves real UMP"; the path now ran once on device.
- **A3 held on Android** - cold launch, no `IllegalStateException`, no `play-services-ads`
  `APPLICATION_ID` crash. The ad-service A3 was inspection-only ("no Android device has run Killer
  since 30f3602"); a device has now run it. The A3 fix works. (This does not establish the pre-fix
  crash existed - that would need a pre-3d1390f checkout.)

---

## 3 - The bars that held on tests alone, with their blind spots named

### S2 - HELD
A grant driven past the cap moves neither counter; a capped game preloads nothing. Asserted by
driving the grant past the ceiling, not by reading the const - the anti-gaming form S2 required.

### S5 - HELD (memory-only)
`hintsGranted` round-trips through a real `jsonEncode`/`jsonDecode` boundary on a non-zero fixture
(value 3, distinct from `mistakeCount` 2 so a crossed-field decode cannot pass coincidentally);
neighbouring fields undisturbed by the bump. STOP: **this is a memory round-trip, not a
`shared_preferences` device round-trip** - the same NOT-A-BAR the cage-roundtrip prediction carried.
The envelope's device persistence is unexercised.

### S6 - HELD
A v1 and a v2 blob each decode with `hintsGranted` defaulted to 0, not rejected; a resumed pre-v3
game starts with a full cap. The decode gate accepts `1..schemaVersion` unchanged, so the bump
rejects no save.

### S7 - HELD
A malformed `hintsGranted` (string, map, null, double) is discarded via the envelope's `fromJson`
returning null (its `_decode` throws `FormatException`, caught into null - the house pattern, since
`_decode` is private and unreachable). Never coerced, never read as 0. The precondition test proves
the same blob decodes when the value is a real int, so the discard is not vacuous.

### L5 - HELD (verified, not rewritten)
`_resumeAfterRewardedAd`'s opening check-and-clear (`if (!_rewardedAdShowing) return;
_rewardedAdShowing = false;`) from 5a already makes the Android double-fire safe: `onDismissed` and
the `resumed` backstop both land on a normal dismissal, and whichever is second finds the flag
cleared. No change was needed; confirming it rather than rewriting it is the correct response to a
structural bar over working code.

### L6 - HELD
The seen-state flush stays in `SelectionScreen`, whose observer already flushes on `paused`
null-tolerantly and whose own comment records it as the deferred flush wired where the store lives.
No `PrefsSeenStateStore` reference was added to `game_screen.dart`; the deferred-flush comment there
is corrected to say the flush must not be added to that handler. That comment change is L6's whole
code footprint.

### L7 - HELD
Four stale comments corrected: the "Killer has no ads" AD-SEAM block (false since 30f3602), two
cross-rung commit-number ambiguities, and `_rewardedAdShowing`'s "not wired yet" doc. The
`DEFERRED|no ads` grep returns one hit - the quoted superseded text preserved inside its own
correction, per the house convention - reported rather than hidden, and it is not a live stale
claim. CLAUDE.md's ad-model section was deliberately NOT touched; it is the end-of-rung
reconciliation's subject.

---

## 4 - L4's flutter_test blind spot, stated so it is not discovered later

L4's tests assert the ABSENCE of a clock advance and the ABSENCE of a pause on a mid-ad event -
never the PRESENCE of the "Tap to resume" overlay. `_onPause`'s overlay rebuild is not observable
through the raw lifecycle channel under `flutter_test 3.41.2` - the same reason the persistence
group's `paused` row is the suite's one skipped test. So the guard's placement is unit-proven (the
discrimination check, section 1), but the overlay behaviour on a real mid-ad background is not seen
by any test. That leg is device-only.

---

## 5 - Honest scope: what a green suite here does NOT establish

- **Not the mid-ad backgrounding behaviour on Android.** L4/L5 drive the handler directly; no test
  observes a real fullscreen-ad `paused`/`resumed` sequence. The one emulator attempt this cycle
  reached a real board, a real UMP string and two real rewarded grants, then went CONTAMINATED before
  the backgrounding observation: stray taps on the live control row triggered rewarded ads that
  replaced the armed game (board fingerprint changed, activity task t18->t19, hints 8/6), so any
  pause/no-pause reading would have described a different game than the one armed. The observation is
  VOID, not negative. It remains OWED, and the retry hazard is recorded: the ad path is live and a
  stray interaction reaches it, so a retry must wipe app data and pin the game's identity on both
  sides of the transition.
- **Not the envelope's device persistence.** S5/S6/S7 are memory round-trips; `shared_preferences`
  on a device is unexercised.
- **Not that the real SDK fires `onUserEarnedReward` only on genuine completion.** The grant is
  device-confirmed to fire on a completed real ad (section 2), but the reward-vs-dismiss separation
  under early bail-out is the plugin's contract, not re-tested here.
- **Not the sticky-pause UX judgment.** The rewarded path deliberately does not raise the anti-cheat
  overlay; whether that reads correctly to a player is a device/UX matter, not a bar.

---

## 6 - The prediction cycle closes

Both forks stated before the build resolved as predicted: the schema bumped to v3 (Fork 1, the cap
must survive a resume), and the +1 integrated via a second counter with the `:1362` `hintsUsed`
rewrite rather than letting `_hintsRemaining` exceed budget (Fork 2). No bar was moved. The feature
is built across three commits; the mid-ad backgrounding device leg is the one thing this cycle owes
forward.
