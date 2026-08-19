# rewarded_lifecycle_prediction.md - rewarded-hint gameplay + the Android mid-ad lifecycle backstop (H2 commit 5), LOCKED BLIND

**Pre-registered bars for wiring the already-built rewarded service into gameplay. Two commits
under one doc: 5a (the rewarded-hint button, the anti-farm cap, the `_hintsGranted` counter, the
+1 grant, the clock freeze, and the schema v2->v3 bump that persists the cap) and 5b (the
`_rewardedAdShowing` lifecycle backstop that keeps an Android mid-ad pause from being read as the
player leaving, plus the deferred seen-state flush).**

Locked blind at HEAD `25f7dce` (ad service pushed at 3d1390f; its result at 25f7dce). At this HEAD
the rewarded AD PATH is fully implemented in GoogleAdService and wired to NOTHING: `game_screen.dart`
has no `_hintsGranted`, no `_rewardedAdShowing`, no watch-ad handler, no reward grant; the reserved
button slot at `game_screen.dart:2629` is `const Expanded(child: SizedBox.shrink())`; the lifecycle
handler at `game_screen.dart:748-774` carries an `AD-SEAM, DEFERRED` prose comment and no ad guard;
the save envelope is at `schemaVersion = 2` (`saved_game.dart:76`) and carries `hintsRemaining` and
no granted-hint field. Not one line of commit 5 is written.

Read alongside `CLAUDE.md` (the discipline - **it wins on any conflict**), the port source
(Splendid's `main.dart`: `_kMaxRewardedHintsPerGame` :477, `_rewardedAdShowing` :488, `_onRewardEarned`
:588-600, `_onWatchAdForHint` :602-636, `_resumeAfterRewardedAd` :650-665, the lifecycle backstop
:712-736, the hinted analytics derivation :1062), the committed service (`ad_service.dart`:
`showRewardedIfReady({onEarned, onDismissed})` returning `Future<bool>`, :352-...), and the genre
references `docs/clock_restore_prediction.md`, `docs/lifecycle_observer_prediction.md`,
`docs/cage_roundtrip_prediction.md`, and this rung's `docs/consent_layer_prediction.md` /
`docs/ad_service_prediction.md`.

WARNING: **THIS IS A SCORED PREDICTION, NOT A DESIGN. BARS ARE SCORED AS WRITTEN, NEVER MOVED.** A
bar that needs its own test edited to pass is FALSIFIED, not repaired.

---

## 0 - Why this is two commits, and the two forks settled before the build

The recon settled the split rather than a guess: 5a is testable under `flutter test` with
FakeAdService (the button greys, the cap holds, the grant increments, the freeze stops the ticker,
the schema round-trips); 5b's core bar is the Android mid-ad pause, which no `flutter test` harness
can produce - it can only drive the handler directly and assert the code path, exactly as
`lifecycle_observer_prediction.md`'s L1 did. Splitting keeps 5b's inspection-only backstop from being
averaged into 5a's tested bars, the same honesty the consent-layer and ad-service results kept.

**Build order: 5a first, then 5b.** 5a lands the counter, the grant, the freeze and the schema; 5b
threads the lifecycle guard on top. 5b cannot be built first - its guard protects a freeze that does
not exist until 5a.

STOP: **FORK 1 (5a), settled before build - the schema bumps to v3.** The anti-farm cap is
meaningless if it resets on resume: a player could background-and-reopen to refill it. Splendid
persists its grant counter at schema v5 for exactly this reason (its :474). So `_hintsGranted` MUST
persist, which is a v2->v3 bump plus a back-compat default. The gate at `saved_game.dart:221` already
accepts `1..schemaVersion`, so the bump alone rejects no save; the v1/v2 precedent (`isReplay`,
`gameStarted` defaulting when absent) is the pattern the new field follows, defaulting to 0. The
ALTERNATIVE - accept that the cap resets on resume, no schema change - is REJECTED and recorded as
rejected: it reopens the exact background-farming hole the cap exists to close. *If the build ships
without the bump, FORK 1 resolved the rejected way and S5 is scored against that.*

STOP: **FORK 2 (5a), settled before build - the +1 integrates via a second counter, not by letting
`_hintsRemaining` exceed budget.** The recon pinned the blast radius to ONE line:
`game_screen.dart:1188`, `final hintsUsed = widget.hintBudget - _hintsRemaining;`. Incrementing
`_hintsRemaining` past `widget.hintBudget` makes `hintsUsed` NEGATIVE - a corrupt analytics
dimension. The stats/best-time path (`_checkWin` :1218, `StatsStore.recordGameCompleted`) takes no
hint count and is untouched. So the fix mirrors Splendid's :1062: introduce `_hintsGranted`, and
rewrite :1188 to `widget.hintBudget + _hintsGranted - _hintsRemaining`. *If the build instead lets
`_hintsRemaining` exceed budget with :1188 unchanged, S3 is FALSIFIED.*

---

## 1 - The 5a bars (rewarded-hint gameplay + schema)

### S1 - the button lives in the reserved slot and greys on the real availability triple  (structural)

The watch-ad control replaces `const Expanded(child: SizedBox.shrink())` at `game_screen.dart:2629`
(Splendid's third-slot "+1 Hint"). It is disabled (onPressed null) unless ALL hold: `rewardedReady`
is true, `_hintsGranted < _kMaxRewardedHintsPerGame`, and the game is live (`!_completed && !_failed
&& !_paused`). An opt-in offer that no-ops is worse than one never shown - `rewardedReady` gating is
why the service exposes it.

*Falsified if the button ignores `rewardedReady`, if the cap is not in the gate, or if the slot's
three-across geometry (the :2627 height constraint) is broken.*

### S2 - the cap is a named const, enforced at the mutation, not only at the button  (LOAD-BEARING)

`_kMaxRewardedHintsPerGame` is a const (predicted value 2, matching Splendid :477). `_onRewardEarned`
re-checks `if (_hintsGranted >= _kMaxRewardedHintsPerGame) return;` BEFORE incrementing - the ceiling
enforced where the counter is mutated, mirroring `_onHint`'s own redundant `_hintsRemaining <= 0`
guard (the same defense-in-depth `game_screen.dart:1375` carries). The preload is gated on the same
inequality so a capped-out game banks no ad it can never spend (Splendid :570, the resume-path
efficiency note :565-569).

*Falsified if the cap is a bare literal, if the grant path can exceed the cap because only the button
guarded it, or if a capped game still preloads.*

STOP: **ANTI-GAMING - the cap is asserted by driving the grant past it, not by reading the const.** A
test grants up to the cap, attempts one more, and asserts `_hintsGranted` did not move and
`_hintsRemaining` did not gain. A const-value assertion alone is NOT a pass.

### S3 - the +1 grant increments BOTH counters and keeps `hintsUsed` honest  (LOAD-BEARING)

`_hintsGranted` is a new field seeded 0. `_onRewardEarned` increments `_hintsRemaining` AND
`_hintsGranted` together (Splendid :595-598). Line 1188 becomes `final hintsUsed = widget.hintBudget +
_hintsGranted - _hintsRemaining;` so a completion after a granted-and-spent hint logs the true count,
never negative.

*Falsified if only one counter moves; if :1188 is left as `widget.hintBudget - _hintsRemaining`; or if
`hintsUsed` can go negative after a grant.* The grant is called ONLY from inside
`onUserEarnedReward` - never on show, never on dismiss (Splendid :580-583; the service's
`showRewardedIfReady` fires `onEarned` only from `ad.show(onUserEarnedReward:)`). *Also falsified if the
grant is moved to the dismiss path or the show path.*

STOP: **the grant must be tested through a completion.** A test grants a hint, spends it to finish the
board, and asserts the logged `hintsUsed` equals the real hints consumed (a non-negative int), not
just that two counters incremented. The counters moving is necessary; the honest `hintsUsed` is the
point.

### S4 - the clock freeze stops the ticker and the UNFREEZE routes through `_startTicker`  (LOAD-BEARING)

`_onWatchAdForHint` freezes BEFORE dispatch: `_rewardedAdShowing = true`, `_stopwatch.stop()`,
`_ticker?.cancel()`, `_ticker = null` (Splendid :612-615, and matching `_stopClock`'s first three
lines). The unfreeze (`_resumeAfterRewardedAd`) restarts via `_stopwatch.start()` + `_startTicker()` -
NOT a hand-written `Timer.periodic`.

*Falsified if the unfreeze hand-rolls a `Timer.periodic` (Splendid does, at :661-663; Killer's
`_onResume` doc at :789-795 refuses exactly this whole-subtree per-second rebuild, and the rewarded
path must obey the same rule); or if any elapsed read on this path is not `_stopwatch.elapsed +
_elapsedAtRestore` - the four-site invariant at `game_screen.dart:476-479`.*

STOP: **this is the divergence bar. Splendid's `_stopwatch` is `late` and reassignable and its resume
hand-rolls the ticker; Killer's is `final` and factors the ticker. Copying Splendid's :661 verbatim
FALSIFIES S4 even if the displayed clock behaves.**

### S5 - the schema bumps to v3 and `_hintsGranted` round-trips element-wise  (LOAD-BEARING)

`saved_game.dart:76` becomes `schemaVersion = 3`. `SavedGame` gains a `hintsGranted` field (decl,
constructor, `toJson` at the :164-178 map, decode at :261). `_persist` writes it (`game_screen.dart`
near :1961); `_restoreFromSnapshot` reads it (near :629). An in-memory `SavedGame` -> `jsonEncode` ->
`jsonDecode` -> `SavedGame` round-trip reconstructs `hintsGranted` equal to what went in, asserted on
a fixture where `hintsGranted` is NON-ZERO (a zero fixture round-trips through a field that was never
written - the same trap `cage_roundtrip_prediction.md` R1 names for stacks and `paused`).

*Falsified if the round-trip loses or defaults `hintsGranted` from a non-zero fixture; if the encode
is a map-compare rather than a real `jsonEncode`/`jsonDecode` (cage R1's encode-boundary clause); or
if any OTHER envelope field (cages included) fails to round-trip because the bump disturbed it.*

### S6 - a v1/v2 save decodes with `hintsGranted` defaulted, not rejected  (structural)

The decode gate at `saved_game.dart:221` (`version < 1 || version > schemaVersion`) still accepts a
version-1 and version-2 blob after the bump; the absent `hintsGranted` defaults to 0, following the
`isReplay`/`gameStarted` v1-default precedent. A resumed pre-v3 game therefore starts with zero
granted hints and a full cap - correct, not farmable.

*Falsified if a v1 or v2 save is rejected by the gate after the bump; or if the missing field decodes
to anything but 0 (a null or a throw).* This is `consent_layer`'s no-migration spine applied to the
envelope: the stored key is unchanged, old saves still load.

### S7 - malformed `hintsGranted` is rejected by the envelope's own decoder, loudly  (structural)

A `hintsGranted` present but non-int (a string, a map, a negative wrapped as text) is rejected by the
same `_requireInt` path the other scalars use (`saved_game.dart:261`-style), throwing rather than
silently absorbing. Consistent with `cage_roundtrip_prediction.md` R3: a corrupt save fails loud, and
never via an `assert` (stripped in release AOT).

*Falsified if a malformed `hintsGranted` yields a usable `SavedGame` with a coerced or zeroed value
instead of a throw; or if the rejection is an `assert`.*

---

## 2 - The 5b bars (the Android mid-ad lifecycle backstop + the deferred flush)

### L4 - the `_rewardedAdShowing` guard is the FIRST line of the handler, above the `_gameStarted` gate  (LOAD-BEARING)

Killer's handler at `game_screen.dart:748-774` opens with a single `if (!_gameStarted) return;` at
:768 - ABOVE the inactive/paused split, UNLIKE Splendid's per-branch `&& _gameStarted` (:731-734). So
the ad guard CANNOT be pasted where Splendid puts it (:722, below the branches). It must land BEFORE
:768: when `_rewardedAdShowing`, a `resumed` event releases the freeze (`_resumeAfterRewardedAd`) and
every event returns without saving or pausing.

*Falsified if the guard is placed after the `_gameStarted` early-return - in which case a mid-ad
`resumed` on a game that is not yet `_gameStarted` returns at :768 and never releases the freeze,
stranding the clock for the rest of the game (Splendid :638-642 names this as worse than the bug the
path fixes).* This is the port's load-bearing structural divergence and the single most likely place
to get it wrong by pattern-matching Splendid.

STOP: **tested by driving the handler directly.** A test sets `_rewardedAdShowing = true` on an
unstarted game, dispatches `resumed`, and asserts the freeze released (ticker live, `_rewardedAdShowing`
cleared) and NO save/pause fired. A started-game variant asserts the same release. Driving the handler
is the `flutter test` reach; the REAL Android event ordering is not (see honest scope).

### L5 - `_resumeAfterRewardedAd` check-and-clears, so the double-fire is a no-op  (structural)

`_resumeAfterRewardedAd` opens `if (!_rewardedAdShowing) return; _rewardedAdShowing = false;` before
anything else (Splendid :651-652). On Android both `onDismissed` and the `resumed` backstop fire on a
normal dismissal; the check-and-clear makes whichever lands second a guaranteed no-op. It then yields
to any legitimate clock owner: `if (_paused || _completed || _failed) return;` before restarting
(Splendid :658), and restarts via `_startTicker` (S4's rule, same file).

*Falsified if the flag is cleared after the restart work (making the second fire restart a running
stopwatch and leak a ticker); or if a real pause / terminal state is overridden by the release.*

### L6 - the deferred seen-state flush lands where its store lives, not in the game handler  (structural)

The `FLUSH, DEFERRED to commit 5` owed at `game_screen.dart:765-767` is `PrefsSeenStateStore.flush()`
on `paused`. Its store lives in `SelectionScreen`, whose observer (`selection_screen.dart:296-301`)
ALREADY flushes on `paused`, null-tolerantly. So the owed flush is either already satisfied there or
is a one-line confirmation - it is NOT wired into `game_screen`'s handler.

*Falsified if a `PrefsSeenStateStore` reference appears in `game_screen.dart`'s lifecycle handler;
the flush belongs where the store lives (the `lifecycle_observer_prediction.md` L-genre "where code
lives" rule, and `consent_layer` D2's analogue).* If the SelectionScreen flush already covers it, the
`game_screen.dart:765-767` comment is updated to say so and no flush code is added; that comment
update is the whole of L6's code change.

### L7 - the two stale prose claims are corrected in the commit that makes them false  (structural)

`game_screen.dart:761-762` ("Killer has no ads / no google_mobile_ads dep as of commit 3") is false
since 30f3602 and is rewritten to describe the live guard. `CLAUDE.md`'s ad-model section
(:571-580), which still describes the model as a plan, is NOT rewritten here - it is batched into the
end-of-rung docs reconciliation (owed after commit 6), and this bar does not touch it.

*Falsified if the :761-762 comment still claims Killer has no ads after 5b; or if 5b reaches into the
CLAUDE.md ad-model section (that is the reconciliation's job, and moving it here would split that
work across two commits).*

---

## 3 - What is deliberately NOT barred

- **Real ad rendering / real reward callback on a device.** FakeAdService shows nothing; no bar
  mounts a real RewardedAd. The `onUserEarnedReward` wiring is inspection-only in the service (ad_service
  A5's scope), and 5a tests the grant via a fake that calls `onEarned` directly.
- **The frequency cap / exit interstitial.** Killer has no `_maybeShowExitInterstitial` caller
  (Splendid :688-700 has no Killer equivalent); not this commit.
- **iOS ATT / real UMP.** Prior commits, device-owed.
- **Whether `rewardedReady` ever becomes true on a device.** That needs a real ad load; the button's
  greying is tested against a fake's `rewardedReady`, not a real fill.

---

## 4 - Honest scope: what a green suite here does NOT establish, stated before the build

- **Not that the Android mid-ad backstop works on Android.** L4/L5 drive the handler directly under
  `flutter test`; no bar observes a real fullscreen-ad `paused`/`resumed` sequence on an Android
  device. As of this lock, NOTHING has run Killer on Android since 30f3602 - so the backstop is
  inspection-only from birth, the same status A3's launch-crash-prevention carried, and the cheapest
  high-value verification remains an Android device run. A green L4/L5 says the code path is right, not
  that the platform behaves.
- **Not that the schema bump is device-safe.** S5/S6 round-trip through `jsonEncode`/`jsonDecode` in
  memory; they do not exercise `shared_preferences` on a device, and `cage_roundtrip_prediction.md`'s
  own NOT-A-BAR (memory round-trip is not a device round-trip) applies unchanged.
- **Not that the reward is ever actually earned.** The grant is driven by a fake firing `onEarned`;
  whether a real SDK fires it only on genuine completion is the plugin's contract, inspection-only.
- **Not that the sticky-pause feel is right.** The rewarded path deliberately does NOT raise the
  anti-cheat overlay (Splendid :482-487); whether that reads correctly to a player is a device/UX
  judgment, not a bar.

---

## 5 - What each outcome binds  (stated before the result)

- **S1-S7 hold** -> 5a ships; 5b proceeds to thread the guard on top of a real freeze.
- **S3 or S4 fails** -> the counter integration or the clock divergence is wrong; do NOT build 5b on
  top of a broken freeze or a dishonest `hintsUsed`.
- **S5 fails** -> the envelope cannot carry the cap; the schema fork reopens BEFORE 5b, and the cap's
  farmability is reconsidered rather than shipped broken.
- **L4 fails** -> the guard is on the wrong side of the `_gameStarted` gate; fix the placement, not the
  bar - the stranded-clock case is the whole reason L4 exists.
- **L6 needs game-screen flush code** -> the deferred-flush assumption was wrong; scored as written and
  the where-code-lives claim corrected, not folded in silently.

A paired `docs/rewarded_lifecycle_result.md` scores each bar AS WRITTEN, 5a and 5b sectioned, marking
each HELD or FALSIFIED. A green suite is not a pass on its own: S2, S3 and L4 carry anti-gaming clauses
because this change can go green while proving nothing about the cap, the honest count, or the guard
placement.
