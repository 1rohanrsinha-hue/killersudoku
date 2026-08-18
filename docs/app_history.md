# app_history.md — the app-shell rung narrative

⚠️ **RELOCATED HISTORY, NOT NEW WRITING.** Everything below §1 moved out of `CLAUDE.md`'s
*"Flutter app build status"* section, **verbatim**, starting with commit 3a of the CLAUDE.md
compaction. Nothing was rewritten and nothing was deleted.

⛔ **`CLAUDE.md` WINS ON ANY CONFLICT.** This file is the DERIVATION layer — what was built, in what
order, and what each rung observed as it landed. **The live app invariants those rungs left behind
STAYED in `CLAUDE.md` and are deliberately NOT duplicated here**, because a constraint with two
homes is free to drift. Among them: the mistake-channel / conflict-channel separation, the
never-a-`setState` tick, the `_stopClock` reuse prohibition, the four reads of restored elapsed
time, the `ctx:`-on-`play()` Android fix, the two `assets/pool/` pubspec entries, the
`availableBuckets` listed-not-readable caveat, the pre-`runApp` bounded-await rule, and the
storage-key-never-ordinal wallpaper property.

**If you need a constraint, read `CLAUDE.md`. This file tells you how it got there.**

⚠️ **NOT AUTO-LOADED.** Claude Code auto-loads `CLAUDE.md` and never this file. Upload it only when
a specific rung's history is needed — see `docs/UPLOAD_GUIDE.md`.

---

## 1. The shell scaffold and the engine wiring

*Moved from `CLAUDE.md` in commit 3a and extended in the regrowth pass (RG2). ⚠️ **This note read
that it holds "the scaffold's four commits", and it did not** — the four scaffold bullets stayed in
`CLAUDE.md` because each carries a live rule, and only their build record came here at RG2. What
§1 actually holds: the commit pairing (§1.1), the settings-store narrative (§1.2), the four
`41449cf` observations (§1.3), the `widget_test` post-mortem (§1.4), and the scaffold-era build
record below.*

**THE SCAFFOLD'S BUILD RECORD** — *moved from `CLAUDE.md` §22 in the regrowth pass (RG2), verbatim.*

⭐ **PHASE 4 IS UNDERWAY. ITS FIRST STEP — THE SHELL SCAFFOLD — IS DONE, AND A PLAYABLE GAME SCREEN NOW SITS ON TOP OF IT (recorded below).** `flutter create` output, iOS+Android only (linux/macos/windows/web pruned to match Splendid), with the counter app now replaced. Four reviewed commits, `flutter analyze` 0 and `flutter test` 25/25 at each ⚠️ **— 25 is the SUITE SIZE AT SCAFFOLD TIME, a historical gate for those four commits and NOT a current number.**

**The ten `ColorScheme` roles, and the miscount that rode in from the recon** (`app_theme.dart`, `9b74fed`): `primary`, `onPrimary`, `surface`, `onSurface`, `onSurfaceVariant`, `outline`, `outlineVariant`, `surfaceContainerHigh`, `surfaceContainerHighest`, `surfaceTint`. ⚠️ **COUNTED BY HAND AND IT CAME BACK TEN, NOT THE "ELEVEN" THE RECON AND THIS COMMIT'S OWN MESSAGE BOTH CLAIMED** — the miscount rode in from the recon and was propagated unchecked into `9b74fed`'s commit message, where it stands uncorrectable. The enumeration there is right and only the number is wrong (`surfaceContainerHigh/Highest` reads as one slash-form and is two).

**The wallpaper trap, as it stood before `6f8a600`** (`app_background.dart`, `263116d`): the bullet read *"THE WALLPAPER JPGs ARE NOT SHIPPED AND THE PUBSPEC DECLARES NO `assets/wallpapers/` ENTRY"*, and called the missing-asset throw a *"latent trap, not a live bug"* on the ground that nothing could reach it. ⛔ **ITS THREE PREMISES ARE ALL FALSE NOW:** the images ship under `app/assets/wallpapers/`, `app/pubspec.yaml` declares the directory, and `SettingsScreen`'s wallpaper picker writes `appWallpaperNotifier` directly — so the GAMEPLAY-ONLY clause about `ff8bf27` is superseded too. **The placeholder screen was a throwaway** (`bec9c6e`).

**The pre-`runApp` omissions, as first written** (`main.dart`, `e7904c7`): ⚠️ **THE AUDIO-SESSION OMISSION IS NOW BY DESIGN RATHER THAN BY DEFERRAL, AND THAT CHANGED AT COMMIT 4** — Splendid's own session config IS an unbounded await and was deliberately not ported. ⭐ **THE FIREBASE HALF OF THAT LIST LANDED AT A1, AND `home:` IS NOW `AuthGate`.** The line read *"`home:` is **NOT** `AuthGate` (still true — it is now `SelectionScreen`)"*; A4 made it the gate, and there was then no rules screen. ⛔ **THE SETTINGS SURFACE IS NO LONGER GAMEPLAY-ONLY — `6f8a600` ADDED THE APPEARANCE AND WALLPAPER SECTIONS**, so `ff8bf27`'s gameplay-only shape is history, not current state.

**The appearance deferral, and how it discharged itself:** ⭐ **THE DEFERRAL'S OWN STATED REASON IS WHAT DISCHARGED IT — THE AWAIT IS BOUNDED, NOT ACCEPTED.** Appearance was excluded because restoring it means an await before `runApp`, the black-screen-before-first-frame hazard. ⭐ **AND THE CONSTRAINT IS NO LONGER ONLY INHERITED — IT HAS BEEN EXERCISED:** `restoreAppearance` (`6f8a600`) is this app's first pre-`runApp` await. **Splendid's pre-`runApp` sequence itself is still unported; what landed first is the discipline.** The degraded path's seeds are byte-for-byte the configuration verified on a physical iPhone at `d9c05be`.

**What `main_restore_test.dart`'s R1 group pins, and what it does not:** ✅ a stored appearance reaching both notifiers through the REAL store — no injected loader, the real keys, the real `fromStorageKey` conversion — plus the TOTALITY claim, an unrecognised key resolving to `none` rather than throwing while the sibling `darkMode` survives it. ⚠️ **AND `fromStorageKey` IS EXERCISED FOR EXACTLY TWO OF THE TWELVE MEMBERS** — `starryLake` via the literal `'starry_lake'`, and `none` twice over (nothing stored, and an unrecognised key).

### 1.1 The commit pairing

⚠️ **THE TWO FILES OF THE LAST COMMIT WERE PAIRED BY THE GATE, NOT BY CONVENIENCE:** the old `widget_test` names `MyApp`, which the rewrite deletes, and the test cannot be updated first because `SudokuApp` does not exist until then. Splitting them leaves `flutter test` RED at an intermediate commit.

### 1.2 The settings store, and the appearance gap it closed

⚠️ **THIS BLOCK OPENED *"A REAL BEHAVIOURAL GAP … theme and wallpaper are seeded from DEFAULTS, so every launch starts light with no wallpaper"* — AND `6f8a600` CLOSED IT.** Splendid awaits `SettingsRepository().load()` in `main()` and restores the player's choice; Killer now does too. ⭐ **A SETTINGS STORE NOW EXISTS — `GameSettingsStore` (`app/lib/settings/game_settings_store.dart`, SET1 `54d5479`) — AND IT WAS GAMEPLAY-ONLY AT SET1:** `showErrors`, `timerVisible`, `sameNumberHighlight`, `mistakeLimit` and `hintBudget`, over `shared_preferences`, with a tolerant per-field decode. ✅ **AND SET2 (`be491a5`) IS THE READER** — `SelectionScreen._onPlay` resolves the store at the tap and threads all five into `GameScreen`, so a served game runs on the STORED settings; the constructor defaults now bind only a caller that omits them, which on the product path is nobody. ⭐ **AND APPEARANCE HAS A STORE TOO NOW — FIVE FIELDS BECAME SEVEN** (`darkMode`, `wallpaper`; keys `killer_setting_dark_mode` / `killer_setting_wallpaper`), **which retires this block's *"APPEARANCE HAS NO STORE AT ALL"* clause and its *"the wallpaper JPGs are not shipped at all"* rider together.**

⛔ **ONE CLAUSE OF THAT PARAGRAPH STAYED IN `CLAUDE.md` AND IS NOT REPEATED ABOVE** — the
storage-key-never-ordinal property, which is a live constraint on appending a wallpaper rather than
a record of what was built.

### 1.3 The four `41449cf` observations

⚠️ **`CLAUDE.md` INTRODUCED THESE AS *"OBSERVATIONS ABOUT `41449cf` AS IT LANDED — HISTORICAL, NOT
CURRENT STATE"*, and two of them read as present tense while having gone false by Phase 3.** They
are kept because what that build observed is still the evidence for the rule it was testing. **Do
not read any bullet here as a claim about the app today.**

- **Verified by EXECUTION, not resolution.** As landed, `app/lib/main.dart` imported `package:killer_engine/engine.dart` and `_MyHomePageState.initState` constructed `GridConfig.classic9()` and `debugPrint`ed its `regionSum`. **`initState`, NOT `main()`, deliberately:** `widget_test` pumped `MyApp` but never called `main`, so a call in `main()` would COMPILE under `flutter test` and never RUN. Gates: `flutter pub get` resolved, `dart analyze` 0 (an unused import would have linted), `flutter test` green with `regionSum=45` printed mid-test.
- ⚠️ **THE WIRING PROOF IS GONE (`e7904c7`), AND ITS RECORDED TRIGGER HAD NOT FIRED — SAID PLAINLY RATHER THAN QUIETLY DROPPED.** This bullet read *"a THROWAWAY — removed when the real board screen lands"*, and at that point no board had landed yet — the removal ran AHEAD of its own trigger. ⭐ **The trigger has since fired: `GameScreen` is built (below).** **The removal was FORCED, not chosen:** the proof lived inside `_MyHomePageState`, so there is no way to keep it without keeping the entire counter app the shell skeleton replaces. ✅ **AND IT COST NOTHING, because the claim it carried was superseded two commits earlier:** `AssetPackSource` implements `PackSource` and `PrefsSeenStateStore` implements `SeenStateStore`, both from `package:killer_engine/engine.dart`, both under passing tests — **two tested implementations are a strictly stronger link proof than a `debugPrint`.** ⚠️ **The counter smoke test it refers to no longer exists either**; `widget_test` now pumps `SudokuApp` and asserts theme selection.
- **The iOS build ran, per the pubspec rule — and produced NO `Podfile.lock`.** At `41449cf` the app had zero plugins, and a pure-Dart path dependency adds nothing for CocoaPods, so the build skipped the pod step entirely; `project.pbxproj` was not dirtied. **Observed, not assumed** — which is the whole point of the rule, and the rule earned its keep by showing the mechanism was genuinely unreachable rather than merely untriggered. ⚠️ **NO LONGER TRUE OF THE APP: `shared_preferences` arrived at Phase 3 step 3 (`507ef34`), carries native iOS code, and generated `app/ios/Podfile.lock` for the first time** — see the engine block, where that gate is recorded as passing. ⭐ **AND COMMIT 4 STEP 1 (`b56acbe`) IS THE SECOND DATA POINT, AND THE CONTRASTING ONE — RECORDED BESIDE THE OBSERVATION ABOVE RATHER THAN OVER IT, because that observation was correctly SCORED at `41449cf` and stays the record of what a pure-Dart path dependency costs CocoaPods (nothing).** `audioplayers` is FEDERATED: the package itself carries no `ios/` or `android/` directory, so "does the package have native code" is the wrong question — it declares a `flutter: plugin:` block naming `audioplayers_darwin`, and THAT carries the native code. The build moved `Podfile.lock` by exactly one pod, `audioplayers_darwin`, with `path_provider` (a transitive dep) producing **no pod and no registrant line** — predicted from Splendid's artifacts and then observed here, pods 2 → 3. ⚠️ **`PODFILE CHECKSUM` did NOT move, and that is correct**: it checksums the `Podfile` text, which was never edited, not the resolved pod set.
- ✅ **PG1 decision D3 CONFIRMED AGAINST THE RESOLVED LOCK:** `app/pubspec.lock` gained exactly one entry (`killer_engine`, `source: path`) and **no transitive additions — `crypto` did not cross over.** `app/` depends on the engine by path and does not inherit its dev-deps, so at `41449cf` the shipped app's dependency footprint was unchanged. ⚠️ **It has changed SINCE, and not by inheritance:** `shared_preferences` was added directly at Phase 3 step 3. **D3's claim was about what crossing the path boundary costs, and that still holds** — the engine's dev-deps have never come with it.

### 1.4 The `widget_test` post-mortem, and the prediction it falsified

*Moved from `CLAUDE.md` §22 in the regrowth pass (RG2), verbatim. ⛔ **What stayed there** is the signedIn leg being the one branch the suite structurally cannot exercise, and the `tearDown` trap.*

⭐ **`widget_test` STILL PUMPS `SudokuApp` DIRECTLY AFTER `AuthGate` LANDED — THIS FILE PREDICTED OTHERWISE AND THE PREDICTION WAS TOO PESSIMISTIC.** It read: *"Killer has no auth root yet, so the honest launch test is available **today**. ⚠️ **It stops being available the moment `AuthGate` lands** — expect this file to need Splendid's workaround then. **Known future cost, not a regression.**"* ⛔ **A4 did not collect that cost, and the reason is specific rather than lucky:** `authStatusNotifier` seeds at `AuthStatus.unknown` and only `initAuthState()` moves it — which `main()` calls and no test does — so at `unknown` the gate renders `_AuthSplash`, a bare `AppBackground` that touches **no Firebase at all**. `SudokuApp` therefore mounts with nothing faked, and the five theme tests are **byte-unchanged**. The "boot reaches a working chooser" assertion moved to a DIRECT `SelectionScreen` pump — Splendid's workaround, applied to **one test** rather than the whole file.

**The file is now NINE tests, not six** (the pre-A4 six, with one split into four). ⚠️ **A PROFILE DOCUMENT — IDENTITY, NOT GAME STATE.** Killer ports the account system and reads a profile the same way; it does **not** follow that anything the player plays leaves the device (decision 6). The pre-A4 six tests were: the skeleton builds; light/dark occupy their own slots; `themeMode` follows the notifier while the slots stay put; an active wallpaper fills BOTH slots and pins dark; the override beats an explicit contrary choice; and **clearing the wallpaper RESTORES light/dark — a one-way transition would pass every other test and strand the player in wallpaper mode.**

---

## 2. The timer rung

*Moved from `CLAUDE.md` in commit 3b. ⛔ **The rung's BEHAVIOUR stayed there** — the clock starting
on mount and deliberately disagreeing with `_gameStarted`, the absent hour rollover, the terminal
freeze in both `_checkWin` and `_checkLoss`, what pause does and does not gate, the never-a-`setState`
tick, `_startTicker` being shared by `initState` and `_onResume`, and the `_stopClock` reuse
prohibition. What moved is the commit story and the test ledger.*

### 2.1 The three commits

`16bbecf` wrapped the board in a single-child `Stack` (inside the `AspectRatio`, under the `ClipRRect`) purely as an attach point; `9600053` added the clock; `112804b` added pause and the board-hiding overlay.

### 2.2 The tests landed in a separate rung, and the suite ledger

⛔ **THE RUNG'S TESTS LANDED IN A SEPARATE RUNG — `8f5f5e7` added three (suite 217 → 220); the green suite at the three timer commits below proved only that nothing broke, which is why the tests came after.** All three commits ran `flutter analyze` 0 and the suite green at **217**, and **217 is the count from BEFORE the rung: no test was added or changed at any of the three.** The tick isolation, the overlay's cover and one input block are now **exercised by `8f5f5e7`'s three tests**; the format, the terminal freeze and the resume tick remain **reasoned and analyzer-checked, not exercised.** ✅ **What the suite DID hold is the board-size gate: `kBoardSideAtSE` reported 319.0 × 319.0 exact at every commit**, which is real evidence for one narrow claim — the `Stack` and the header additions did not move the board — and evidence for nothing else. ✅ **THE OWED TEST RUNG LANDED: `8f5f5e7` before resume, as required. Current suite 260 (measured), from `8f5f5e7` +3, `5f82d37` +3 for replay, `51399bd` +4 for the display settings, `ff8bf27` +8 for the settings screen and its gear, `6f8a600` +13 for the appearance rung, `91c9194` +2 for the budget-menu fix, `4f36046` **+0** — it changed no test file — `821f66b` +4 for the wallpaper-ink group, `c850ae5` +2 for T13 — the win dialog's New Game and its elapsed time, `d48f3fb` +3 for the celebration layer, and `f2a1019` +1 for the named audio-dead win test. ⚠️ **260 IS READ OFF THE `f2a1019` GATE RUN, NOT SUMMED FROM THIS LEDGER** — the ledger explains the moves, it does not establish the total, which is the distinction `821f66b`'s message got wrong.**

⚠️ **THE "260" ABOVE IS A FROZEN LEDGER TOTAL, NOT THE CURRENT SUITE SIZE** — the suite is 353
passing and 1 skipped as of `593a8fe`. The ledger is kept for what it explains (which commit moved
the count and by how much), never as a total to read forward. **That rule stayed in `CLAUDE.md`.**

### 2.3 The `821f66b` suite-count correction

⚠️ **AND `821f66b`'s MESSAGE STATES *"Suite 235 -> 239"*, WHICH IS WRONG IN BOTH NUMBERS AND IS NOW UNCORRECTABLE IN THE IMMUTABLE LOG.** Its baseline was read off THIS FILE, which still said 235 — a count three commits stale — rather than off the commit trail, where `6f8a600` had already recorded 235 → 248 and `91c9194` 248 → 250. **The real move was 250 → 254.** ⛔ **THE COUNT OF NEW TESTS IN THAT MESSAGE IS RIGHT AND ONLY THE TOTALS ARE WRONG** — four tests were added and four is what the `wallpaper ink` group holds. **Same handling as `9b74fed`'s eleven-vs-ten roles: the correction lives here, the message stands as written.** ⛔ **THE CAUSE IS THE DEFECT CLASS THIS FILE NAMES AS ITS WIDEST SURFACE — a stale claim in prose, read forward into a new artefact as if it were current.** **A suite count in a commit message is MEASURED at that commit; it is never derived from CLAUDE.md's, because CLAUDE.md's is exactly what goes stale between reconciles.**

⛔ **THE RULE IN THAT LAST SENTENCE IS LIVE AND STAYED IN `CLAUDE.md`**, restated at the stats-rung
gate number. Only the `821f66b` incident itself moved here.

---

## 3. The persistence rung

*Moved from `CLAUDE.md` in commit 3b. ⛔ **Every live persistence invariant stayed there** — the
envelope nesting `KillerPuzzle.toJson()` so invariant #5 is type-enforced, the two independent
schema versions, `_gameStarted` never having gated persistence, the synchronous deep copy that
closes the save-corruption race, `_restartClock` zeroing `_elapsedAtRestore`, the clock restored
without unsealing `final _stopwatch`, the four reads of restored elapsed, and both owed items. What
moved is the commit story, the quoted old state, and the scored bars.*

### 3.1 The five commits

`e01b9bf` the envelope (`SavedGame`/`SavedSnapshot` + `SavedGameStore`), `6a2fefe` `_persist` wired, `89ec202` the lifecycle observer, `92ea3e4` restore + the clock offset, `92ca067` the Resume affordance + the flush.

### 3.2 The sentence the rung falsified

✅ **NO LONGER IN-SESSION ONLY — THE PERSISTENCE RUNG FALSIFIED EVERY CLAUSE OF THIS SENTENCE, AND IT IS REWRITTEN RATHER THAN STRUCK BECAUSE IT NAMED EXACTLY WHAT WOULD CLOSE IT.** It read *"Elapsed is **NOT persisted**, `_paused` is **NOT persisted**, `_persist()` is **still body-empty**, and **`WidgetsBindingObserver` is still not mixed in** … Killer has no save at all yet. **Both land with resume, not here.**"* ⭐ **THEY LANDED WITH RESUME, EXACTLY AS PREDICTED.**

### 3.3 The nine locked bars, as scored

⭐ **NINE BARS WERE LOCKED BEFORE ANY CODE EXISTED AND THEN SCORED AS WRITTEN** (`docs/cage_roundtrip_prediction.md` `71f3e40`, `docs/clock_restore_prediction.md` `854e388`, `docs/lifecycle_observer_prediction.md` `b840224`). **R1/R2/R3, C1/C2/C3 and L3 HELD. L1 is PARTIAL** — its `inactive` row holds, its `paused` row is SKIPPED. ⛔ **L2 IS FALSIFIED AS WRITTEN AND IS RECORDED AS SUCH, NOT QUIETLY REPHRASED:** it predicted a notes-only game *"neither saves nor pauses"*, and the notes branch tails into `_persist` like every other mutating path. A note saves. The rewritten test scores the surviving half, that the handler adds nothing on an unstarted game, by pinning the stored bytes across both events.

### 3.4 The three defects the bars caught

⭐ **THREE REAL DEFECTS WERE CAUGHT BY BARS LOCKED IN ADVANCE, WHICH IS THE WHOLE RETURN ON THE DISCIPLINE.** (1) A **save-corruption race**: the unawaited save handed LIVE `_board`/`_notes`/snapshot references across an await boundary, so a deferred `jsonEncode` could serialise a board a later move had mutated — **defeating the terminal guard**, since an in-flight save from the previous move could write the WON board that the winning move's own `_persist` had correctly declined to write. Fixed by deep-copying every mutable layer synchronously, and certified by a parking `SharedPreferencesStorePlatform` that holds `getInstance()` open to force the window. (2) **C2's zeroing** — `_restartClock` must zero `_elapsedAtRestore`, or a replay of a RESUMED game restarts at the restored time; Splendid documents the identical line as a bug it had to fix. (3) **L2's false premise**, above.

⛔ **THE TWO RULES THOSE DEFECTS ESTABLISHED — the synchronous deep copy, and `_restartClock`
zeroing the offset — STAYED IN `CLAUDE.md` as live invariants.** This section is the record of how
they were found, not the statement of the rules.

### 3.5 The rung's gate number, and the stats-store row it also owed

*Moved from `CLAUDE.md` §25 in the regrowth pass (RG2), verbatim.*

The rung's own gate read **305 passing, 1 skipped**, `flutter analyze` 0, across commits 1–5 — a number measured AT that rung, which does not track forward. Alongside the iOS-simulator check it owed a second item, since closed: ✅ **A STATS STORE — CLOSED BY THE STATS RUNG.** That row read *"`elapsedMs` now survives a backgrounding and a resume, but nothing writes a STAT, so 'best completion time per level+size' is still unreachable."* `StatsStore` exists (ST1, `6959f9f`) and `_checkWin` writes through it (ST2, `98bd3ea`), so a best time per (grid size, tier) is recorded, and the statistics screen renders it. ⛔ **It was kept as a closed row rather than deleted** — it is the reason the persistence rung stopped where it did.

---

## 4. The applause rung

*Moved from `CLAUDE.md` in commit 4. ⛔ **The rung's LIVE decisions stayed there** — the
`ctx:`-on-`play()` Android correctness fix, `respectSilence` as the mute-switch mechanism, audio
being unable to throw into the win, the lazily-built player, the absence of an in-app toggle, and
the standing "never been heard on a device" open item.*

### 4.1 The two commits and the asset

`b56acbe` landed the dependency and the asset INERT (`audioplayers: ^6.7.1`, Splendid's exact `applause.mp3` copied byte-identical at md5 `d38d19364e9222a777bf1a58468b1a82`, ~3 s, declared with ONE directory-form entry because `assets/sounds/` is flat); `f2a1019` wired it.

### 4.2 The probe that set the shape

⚠️ **THE PROBE IS THE REASON THIS SHAPE IS WHAT IT IS, AND IT COST THREE ROUNDS: v1 measured its own `await` rather than production's `unawaited` and deadlocked; v2 revealed the Android ordering hazard; only v3 ran the shipping shape green.** It was deleted after, per confetti-probe discipline — nothing of it entered the repo.

---

## 5. The stats rung

*Moved from `CLAUDE.md` in commit 4. ⛔ **Every live stats rule stayed there** — the store's key
scheme (this note read *"the static device-global key"*, which **A5 superseded**: `StatsStore` and
`SavedGameStore` are uid-carrying instances, while `GameSettingsStore` and `PrefsSeenStateStore`
stay device-global), the corrupt-read-as-zero behaviour, `recordGameCompleted` deciding the stored
best and `isNewBest` in one expression, the rows derived from `availableBuckets()`, the envelope's
two new fields and its relaxed version gate, and the win-path coupling flagged to
`SELECTION_SCREEN_DESIGN.md` §12 item 10.*

### 5.1 The commits, and the ST3 that does not exist

⭐ **THE STATS RUNG — THE STORE, THE WRITE, THE SCREEN AND THE ENTRY POINT, IN FIVE CODE COMMITS, WITH THE DESIGN AND BOTH PREDICTION DOCS COMMITTED FIRST.** `docs/STATS_SCREEN_DESIGN.md` (`71234ba`) is the design; `docs/stats_best_time_prediction.md` (`d5d285f`, bars E1–E14) and `docs/stats_checkwin_async_prediction.md` (`136f924`, bars C1–C10) were locked BLIND before any stats code existed, and `docs/stats_checkwin_async_result.md` scores the second. Then: **ENV** (`d202b52`) the envelope, **ST1** (`6959f9f`) the store, **ST2** (`98bd3ea`) the write, **ST4** (`2c6ed47`) the screen, **ST5** (`a02d7c2`) the entry point. ⛔ **ST3 DOES NOT EXIST — IT WAS ABSORBED INTO ST2**, because a `_isNewBestTime` that ST2 assigns and only a later commit reads is a field nothing reads, which `unused_field` reports as a warning; **measured with a throwaway probe, and `// ignore:` was declined.** `docs/STATS_SCREEN_DESIGN.md` §8's ST3 row is superseded.

### 5.2 The locked bar the async conversion cost

⚠️ **AND IT COST A LOCKED BAR: C8 IS FALSIFIED AS WRITTEN, WITH THE PROPERTY PRESERVED.** `_playApplause()` is still `unawaited` at its one call site — but C8's named audio-dead test asserted the win COMPLETING as its proof, and that went red for a reason with nothing to do with audio. **Mocking prefs to green it was available and was DECLINED**; the test was re-isolated onto the audio property alone and **can no longer catch an `await` on `_playApplause()`**, because that stall and the stats stall park the same method identically. **The coverage was lost to the conversion, not to the rewrite.**

### 5.3 The uid conversion, and the rung's gate number

*Moved from `CLAUDE.md` §25 in the regrowth pass (RG2), verbatim.*

The `StatsStore` entry read *"`StatsStore` is STATIC with a DEVICE-GLOBAL key … because Killer has no auth; at auth it becomes a uid-carrying instance as Splendid's is"* — auth landed, and A5 is that conversion.

The rung's gate read `flutter analyze` 0 and **349 passing, 1 skipped** at ST5. ⚠️ **349 was ST5's GATE NUMBER, NOT a running total — the suite stood at 353 passing, 1 skipped as of `593a8fe`** (the polish-phase dialog-card fix, +4). ⛔ **The RULE that distinction established stayed in `CLAUDE.md`.**

---

## 6. The screen-gaps list, and how it was falsified

*Moved from `CLAUDE.md` in commit 4. This is the "what the screen still does not do" list and the
pause paragraph, both of which had become mostly a chain of records of their own falsification.*
⛔ **What stayed in `CLAUDE.md` is every item still OWED or still TRUE** — the game-over dialog's
missing new-game exit, the absence of ads and the deliberate cut of haptics, the
`SingleTickerProviderStateMixin` still scoped to `_shakeController` alone, no game-state type
holding an elapsed value, pause being anchored in no design doc, what the lifecycle observer does
on each leg, the unscored `paused` bar, and the Android fires-mid-ad trap.

### 6.1 The gaps list, as it stood before the persistence and stats rungs

⚠️ **THIS CLAUSE HAS BEEN FALSIFIED TWICE AND IS NOW SCOPED TO ONE DIALOG RATHER THAN BOTH:** it read "no new-game OR BACK navigation", `913f15b` narrowed it to "no new-game navigation" once the UNGATED close button proved back-nav already worked through `Navigator.maybePop`, and `c850ae5` took the win dialog's half.

⭐ **THIS READ *"`_persist()` is CALL-WIRED AND BODY-EMPTY, so nothing auto-saves and resume does not work"* — THE PERSISTENCE RUNG RETIRED IT: `_persist()` has a body, every mutating path autosaves, and RESUME WORKS.**

⚠️ **SUPERSEDED — THIS LIST OPENED "there is no timer" AND CARRIED A WHOLE SENTENCE OFF IT:** *"**"NO TIMER" MEANS NO TRACKING, NOT MERELY NO CLOCK ON SCREEN** — verified against source: `game_screen.dart` carries no stopwatch, ticker or elapsed field."* **All three of those nouns now exist** (`_stopwatch`, `_ticker`, `_elapsed`).

⭐ **AND THE STATS HALF CLOSED TOO.** The list read *"`_persist()` is still body-empty and nothing
writes a stat, so what is owed is now PERSISTENCE plus a stats store"*. Persistence landed, then
the stats rung landed, and a best time per (grid size, tier) is recorded.

### 6.2 The pause paragraph, as it stood before the timer and persistence rungs

⛔ **PAUSE IS BUILT — AND THIS PARAGRAPH SAID THE OPPOSITE UNTIL THE TIMER RUNG.** It read *"**PAUSE IS AN ABSENCE, NOT AN ORPHAN** … There is no `_paused`, no overlay and no handler anywhere in `app/lib`"*, and **all three of those now exist** (`_paused`, `_pauseOverlay`, `_onPause`/`_onResume`). The absence-vs-orphan distinction it drew is kept as the record of a question that is now moot, not as current state.

⚠️ **THIS READ *"the concept's only home in the design docs is `docs/GAME_SCREEN_DESIGN.md` §1.3 (among the deliberately-absent fields) and §8.1 (excluded from the chunk)"*, AND THAT ENUMERATION WAS BOTH STALE AND INCOMPLETE:** §1.3 listed `_paused` / `_stopwatch` / `_ticker` as absent until the timer rung shipped them and this commit deleted the entry; §8.1 was narrowed to the LIFECYCLE trigger at `df55d56`; and it never counted §0's own out-of-scope list, which names pause as well. ⛔ **IT IS STATED AS A PROPERTY NOW RATHER THAN AS A LIST OF SITES, because the list is the part that went stale.**

✅ **THE OBSERVER IS BUILT, AND ALL THREE THINGS IT WAS OWED TO ARE NOW DONE.** This read *"`WidgetsBindingObserver` is **still** deliberately not mixed in … so `didChangeAppLifecycleState` never fires"*, and listed the **LIFECYCLE AUTO-PAUSE**, **autosave-on-background** and **`PrefsSeenStateStore.flush()`** as the three things waiting on it.

---

## 7. The auth rung (A1 to A6)

*(CLAUDE.md carries the live rules and the current state. This note read *"including what is still HELD"*, which **D1 (`9261e7f`) superseded** — account deletion shipped, and the only thing still open in that rung is face 4, `privacy.html:98`, which is Amit's and not held work. This section is the narrative: the commits, the findings the rung produced about its own process, and — from §7.8 — the discharged and superseded framings moved out of CLAUDE.md in the regrowth pass.)*

### 7.1 The commits

| step | SHA | what landed |
|---|---|---|
| A1 | `af7a96e` | Firebase init, the debug emulator attach, `initAuthState`, `auth_state.dart`. Killer registered into Splendid's existing project `sudoku-b934f` as two additional apps. |
| A2 | `cc83bda` | `auth_service.dart`, `user_scope.dart`, `profile_service.dart`, against the SHARED `users/{uid}` collection, plus the `signupApp` marker. |
| A3 | `feb5a82` | `login_screen.dart`, `welcome_screen.dart`, `app_identity.dart`. Fraunces dropped; the wordmark routed through `kAppDisplayName`. |
| A4 | `ab090be` | `auth_gate.dart` and its four inner screens; `home:` became `AuthGate`; `widget_test` 6 tests became 9. |
| A5 | `836be45` / `656c83e` / `d137fa3` | the uid scope seam: prediction locked blind, implementation, result doc. |
| A6 | `9af7afe` | settings ACCOUNT section (Email row, Log out), `_ActionTile`, `_InfoTile`, `StatsStore.clearAll`. Delete flow HELD. |
| D1 | `9261e7f` | the delete flow: `Delete Account` tile, `_TypedDeleteDialog`, `_ReauthDialog`, `_deleteAccount`. One file plus its test. Closed A6's held item. |

### 7.2 Two forced adaptations worth remembering

**`auth_state.dart` moved from A2 into A1**, because `main()` calls `initAuthState()` and A1's scope was the Firebase init plus that call. It imports only `firebase_auth` and `foundation`, so it was never gated on the shared-collection question that held A2.

**`cloud_firestore` landed in A1 rather than A2**, because the ported emulator attach calls `useFirestoreEmulator`. Deferring it would have cost a second pubspec commit and a second iOS build.

### 7.3 The A5 three-strike finding

Every measurement of A5's test surface came back too small, three times, and each correction came from a scripted sweep rather than from re-reading. The prediction under-counted test-body edits (7 assumed passive, 34 real, which falsified P1). The implementation under-counted mount sites (5 inventoried, 8 live). And neither count could have caught the third class: 3 tests carrying 4 stale key literals that passed while exercising nothing, because absent and corrupt both read as the zero record. Scored in full in `docs/auth_scope_seam_result.md`.

### 7.4 A6's three rounds on one seam, and why round 3 was a different kind of mistake

A6's `accountEmail` seam took three gate runs to settle, and the rounds were not the same error repeated:

- **Round 1** missed the navigation-reached mount: a test tapping the gear mounts `SettingsScreen` through a production push, which no construction-site grep lists.
- **Round 2** was the same class, corrected by counting mount PATHS instead of construction SITES.
- **Round 3 was not an enumeration failure at all.** The fix threaded the email from `SelectionScreen.initState`, which made a screen resolve an identity it never displays, stores or reads, purely to hand to a push that may never happen. That broke a launch test with nothing to do with settings. **A complete sweep would not have caught it**, because the defect was the layer the fix was applied at, not a site the sweep missed.

The resolution moved into the gear's builder and `SelectionScreen` dropped the field entirely. `widget_test` needed no change: it passed because production stopped doing the wrong thing.

### 7.5 The deletion-website recon

Splendid's `web-deletion/` is a self-contained static page pinned to `sudoku-b934f`, deleting the Firestore doc then the Auth user, client-side, with no Cloud Functions anywhere in that repo. Because Killer shares the project and the collection, **it already handles Killer accounts with zero mechanism change**. Two facts that reshaped the decision: the URL AdMob actually references is `/privacy.html`, NOT the deletion page; and the deletion URL is registered nowhere yet, since nothing has been submitted to either store. So editing the page's content costs a `firebase deploy` and no re-registration.

### 7.6 D1 — the delete flow, and what the gate caught

The service layer was already there and unused: `AuthService.reauthenticate` / `.deleteAccount` came over verbatim at A2, `ProfileService.deleteProfile` with it, and A6 added `StatsStore.clearAll` for exactly this caller. So D1 was **one product file** — `settings_screen.dart` — plus its test, and touched no service.

**The gate caught a real defect, and it was in the test harness rather than the product.** Six failures, all `Found 0 widgets with text "Delete Account"`: the new tile fell below the built extent of the lazily-building `ListView` on `pumpSettings`' 1600pt surface. **The estimate that set that surface was mine and was wrong by ~420px.** The fix was measured rather than re-estimated — laid out on an over-tall surface, the delete tile's bottom sits at **1687.7**, content ends at ~1696, and the surface moved to **1900**. Two details worth carrying:

- **`Log out` passed while `Delete Account` failed**, though both sat past 1600 — the default 250px `cacheExtent` built one and not the other. A cut-off can therefore land *between two adjacent rows* and read as a missing widget rather than an unbuilt one.
- The measurement instrument was a throwaway test file, read once and deleted before the gate ran, so it never entered the index.

### 7.7 The web page rewrite, and the entity

The page was rewritten IN PLACE (option (a) of face 3) rather than forked to a Killer-branded path: five branded strings, the success-state install line, and the README. Splendid repo `17ac1d3`, deployed to `sudoku-b934f.web.app`. `privacy.html` rode the deploy untouched and byte-identical (SHA-verified against the local file); the JS was not touched at all, because nothing in it names an app.

**The wordmark check is the part worth remembering, for its method more than its result.** `.brand` went from 15 characters to 31 at 3px letter-spacing, and the first headless screenshots looked catastrophically clipped. ⛔ **That was an artefact: Chrome headless clamps its layout viewport at 500px, so `--window-size=360` produced a 360px-wide *crop of a 500px layout*.** It was caught only because the page's own probe printed `document.documentElement.clientWidth`. Rendering inside an **iframe of exact width** forces a true viewport, and the real numbers showed no overflow at either 360 or 320 — `docScrollWidth == viewport` both times.

What the true render did show was a bad break: `KILLER SUDOKU + SPLENDID / SUDOKU`, orphaning a word out of a product name. **`&nbsp;` inside each app name** leaves the `+` as the only break opportunity, giving `KILLER SUDOKU + / SPLENDID SUDOKU` — same characters on screen, neither name split.

**The publisher was confirmed mid-flight, and the order matters:** the in-app dialog shipped at D1 naming **no** company, with a comment and two `findsNothing` guards forbidding one, because CLAUDE.md then recorded an unresolved contradiction. The confirmation — *The Golden Girl, LLC*, both store accounts created under it, witnessed — arrived after the page edit was drafted, so the name landed on the web page first and in the app one commit later. **The `Golden Girl` guard was inverted rather than deleted; the `Sarus` guard stands.** Each surface names the entity exactly once, in its lede.

### 7.8 The discharged and superseded framings

*Moved from `CLAUDE.md` §26 in the regrowth pass (RG1), verbatim. ⛔ **Every live auth rule stayed there** — `requireAuth` as a single named const, the gate swapping its child rather than pushing, email verification detected by `reload()` and never a listener, `firebase_options.dart` being generated, the uid-keyed stores against device-global settings and seen-state, the prohibition on `profile_service.dart` growing a game-state field, the `signupApp` undercount, both delete-ordering rules, two-clears-not-three, the one-manual-iOS-run scope, face 4 still being Amit's, and the fact that Killer needs its in-app flow regardless. What moved is the quote-and-retract narration around them.*

⚠️ **THE HEADER'S SUPERSEDED FRAMING.** The section header read *"⛔ ACCOUNT DELETION IS HELD"*, with the body: *"⛔ READ THOSE TWO CLAUSES TOGETHER. THIS IS NOT 'AUTH COMPLETE'. … In-app account deletion does NOT [ship], and it is store-mandatory. The rung is auth live, deletion held."* **D1 (`9261e7f`) built it**, so the store-mandatory gap that clause existed to flag is closed.

⚠️ **THE DISCHARGED DEVICE-VERIFICATION CAVEAT, VERBATIM AS IT STOOD AT `155e60d`, WHERE IT WAS TRUE:** *"⛔ WHAT IS STILL TRUE, AND IS NOT A FORMALITY: NOTHING IN D1 HAS RUN ON A DEVICE. `flutter analyze` 0 and the suite green at 368 passing / 1 skipped, and the orchestrator past `AuthService().currentUser` is unreachable under `flutter_test` — the uid capture, the doc-before-Auth order, the two local clears, the SnackBar branch and the `popUntil` are verified BY INSPECTION ONLY. ⚠️ A green suite does not cover the deletion. ⏸ OWED: one end-to-end run against a THROWAWAY account on a device, confirming in the Firebase console that both the `users/{uid}` doc and the Auth user are gone — a success screen is not by itself proof."* ⭐ **THAT OWED RUN HAPPENED. It was performed exactly as specified, console-confirmed rather than screen-confirmed, and the caveat is DISCHARGED rather than waived.** ⛔ **What did NOT move is the honest scope of that run** — one manual run, one iOS device, one throwaway account, Android untested, failure branches unexercised — which stayed in `CLAUDE.md` because it bounds a claim rather than recording one.

⚠️ **THE FOUR-FACE BUNDLE'S ORIGINAL FRAMING.** The bundle was introduced as *"⏸ HELD — IN-APP ACCOUNT DELETION, PENDING AMIT. ONE DECISION WITH FOUR FACES; answering it answers all four"*. ⛔ **The lesson that framing produced — that "answering one answers all four" did not hold, because faces 1–3 shipped together while face 4 stayed exactly where it was — stayed in `CLAUDE.md`**, since it governs how a future bundle is written.

**Face 1, the parenthetical it carried:** *(Was: "Correct for one shared account, but a product call.")*

**Face 2, the shipping detail:** the in-app dialog copy shipped at D1 (`9261e7f`); the entity sentence landed with the reconcile that followed.

**Face 3, the rewrite mechanics and the declined alternative:** the alternative (d), a Killer-branded page at a new path, was declined in favour of rewriting in place. ⚠️ **Editing content cost one `firebase deploy --only hosting` and NO re-registration, exactly as the recon predicted** — and the deploy ships `public/` whole, so `privacy.html` re-published byte-identical (SHA-verified against the local file, untouched).

⚠️ **THE ORDERING RULES' FORECAST FRAMING.** The two delete-ordering rules were written before the flow existed, as *"AND WHEN THE DELETE FLOW IS BUILT:"* — D1 built it, and the rules were satisfied in code rather than rewritten. A second clause there read *"Both hold in `_deleteAccount` today BY INSPECTION, not by test."* ⭐ **The iOS device run made that evidence mixed rather than inspection-only**, and the standing-check sentence it qualified stayed in `CLAUDE.md`.

---

## 8. The polish rung (P1 to P6)

*(CLAUDE.md carries the live rules — the two suppressors, the settings split, the reset divergence, the measurement kinds. This section is the narrative: the commits, and what the rung found out about its own method.)*

### 8.1 The commits

| step | SHA | what landed |
|---|---|---|
| P1 | `d8100da` | `_checkWin`/`_checkLoss` clear the save. The stale-save-after-terminal bug. |
| P1.5 | `37ffc6d` | repaired `replay clears the save`, which P1 had made vacuous. |
| P2 | `43c12e8` | resume button shows geometry and tier; `Difficulty.label` extracted. |
| P3 | `7cced62` | the how-to-play rules screen, eight sections, reached from Settings. |
| P4a | `ad8126b` | `inGame`, frozen budgets, the notice, the CURRENT GAME section. No caller. |
| P4b | `fe56be1` | the game-header gear; three display settings go live; `accountEmail`. |
| P4c | `f8fc5bd` | reset, sharing `_restartAttempt` with replay. The eligibility divergence. |
| P5 | `89b3b04` | Fraunces bundled and applied to three display strings. |
| P6 | `8df0b9d` | fresh-install default wallpaper `none` -> `charcoal_ribbon`. |

### 8.2 P1 was a real data bug, and the belief that hid it was in CLAUDE.md

`_persist`'s terminal guard was described — in the file and in the team's heads — as what keeps a won board out of Resume. It is half of that. The guard stops the terminal MOVE saving; the previous move's save survived untouched, so a completed game left a resumable position one move from its end. **Splendid clears in both terminal paths; Killer had ported everything except those two lines.** The fix was two lines and the recon that found it was three greps.

**The test that "covered" it could not have caught it, and said so in its own comment.** Its fixture had one blank, so the winning tap was the first move: nothing was ever written, and `isNull` passed for the wrong reason. Every suppression bar the rung added afterwards asserts a precondition first.

### 8.3 P1.5 — a fix can make a passing test vacuous, silently

Once the loss cleared the save, `replay clears the save` reached its assertion with the store already empty: it passed whether or not the replay cleared anything, so **deleting the line it guarded would have left it green.** The repair re-seeds a real save at replay time. ⚠️ **It also exposed a production fact worth keeping: after P1, `_onPlayAgain`'s clear is unreachable-as-a-real-clear** — both terminal routes clear first, and `_onDigit` refuses to mutate afterwards. P4c's reset restored its reachability.

### 8.4 The measurement discipline, and where it broke

The rung measured rather than estimated three times, and **got a fourth badly wrong in a way worth recording**:

- ✅ **P1's harness fault.** A new tile fell outside a lazily-built `ListView` and six tests failed. The surface height was then set from a real render (delete tile bottom **1687.7**, surface **1900**), not an estimate — the estimate that caused it was wrong by ~420pt. ⭐ Detail worth carrying: `Log out` passed while `Delete Account` failed though both sat past the old bound, because the 250px `cacheExtent` built one and not the other. **A cut can land between two adjacent rows and read as a missing widget.**
- ✅ **P2's resume button.** Text slots 264pt at 360 and 224pt at 320; the one-line label needs 316.5–358.7pt; `FittedBox` would shrink it to 13.1pt. Stacked fits at 47 of 56pt.
- ✅ **P4b's `kBoardSideAtSE`.** 319.0 before and after the 40pt-wider header.
- ⛔ **THE ONE THAT WAS WRONG: the wordmark.** An earlier pass measured `'Killer Sudoku'` at **367.3pt** and concluded the wordmark is scaled on every phone, dropping to 13.4pt at 320 — and that conclusion was used to place the rules entry point. **`flutter test` substitutes a fallback font whose glyphs are perfect squares of the font size**, so the number was `13 × 28` and nothing else; a Fraunces-vs-default ratio came back exactly `1.000`, which is what exposed it. The real SF width is **187.1pt** and the wordmark fits unscaled at 360.

⭐ **THE RULE THAT FALLS OUT: `flutter_test` renders LAYOUT BOXES honestly and GLYPH WIDTHS not at all.** The three sound measurements are all box measurements; the wrong one was a glyph measurement. Real font metrics need `FontLoader` with an actual TTF, or a device.

⚠️ **P3's decision survived its own bad premise.** The rules entry went to Settings rather than the header partly because of the fictional number. It is still the right call — but for the plain reason that the header holds two actions and Splendid's holds three, not because a third button would crush anything.

### 8.5 P4's shape: three commits, and a flag whose name had to be argued

Splitting P4 into settings-side / gear / reset let each land green with the next one's caller absent — P4a's parameters had no caller for a commit, which is what made the freeze reviewable on its own.

**The reset flag took two attempts to name.** Splendid fuses two effects into `asReplay`; Killer's decision splits them (ineligible like a replay, started-preserving unlike one), so a parameter called `asReplay` would have read `asReplay: false` at a call site whose body sets `_isReplay = true`. It became `rearmStarted`, naming the started gate — **and the brief's polarity for it was inverted twice before the call sites read true.**

### 8.6 Two fixture errors the tests caught, both from assuming rather than reading

A hint on a one-blank board **wins the game**, which disabled the gear and failed a settings test for an unrelated reason. And the status table renders `2/3`, not `2 / 3`. Neither was a code defect; both were assumptions about surfaces that were three greps away.

### 8.7 P5/P6 — what the suite structurally cannot prove

`wordmark_font_test.dart` pins that each display string ASKS for Fraunces. **It cannot prove the TTF is bundled**: a mis-declared asset falls back silently and leaves the whole suite green. Likewise P6's default is invisible on any device that has already stored a wallpaper. ⭐ **The on-device look (Rohan, iOS) covered both plus the rules screen's prose over a wallpaper, and read cleanly — observation, not coverage.** ⚠️ **A `fonts:` block moves no pod**, so `Podfile.lock` was verified unchanged rather than assumed: the pubspec-touch rule's mechanism cannot fire on an asset-only change.

---

## 9. The cage board and the game screen — the build record

*Moved from `CLAUDE.md` §22 in the regrowth pass (RG2), verbatim. ⛔ **What stayed there** — the board-step numbering being PROSE-ANCHORED with no document to check it against, invariant #7's constants being validated on iOS and NOT unqualified, monetisation as the only undesigned item, cloud sync being out of scope rather than undesigned, the confetti's reduce-motion absence, and the no-monolith leaf-widget rule.*

### 9.1 The board renderer, step by step

⭐ **THE CAGE BOARD IS DESIGNED AND ITS BUILD HAS STARTED.** `docs/CAGE_BOARD_DESIGN.md` (`ea1700e`) is the paper design, grounded on the spike `spike/cage_perimeter/` (`49fa783`). ⭐ **The board renderer is built through step 2b:** perimeter geometry (step 1, `a1c0583`), the ported render substrate (step 2a, `e641e2e`), and the cage layer — borders, sum labels, two-channel conflict (step 2b, `707cf9c`). **The cage board widget is built and under test, and the suite is green at every commit — a standing gate, not a number that rots.** ⭐ **A SCREEN NOW MOUNTS IT: `GameScreen` is built**, so the cage board has a real surface and *"the `GameScreen` that hosts the widget is shell work"* is retired as done.

**What board step 3 verifiably landed:** cage-aware input and the channel-A shake came with the mutation path, and channel B (the cage-total border) landed in step 2b.

**The on-device prototype:** a served cage board was inspected on one physical iPhone (iOS 26.6, release build): cage outlines, dashed borders and sum-label placement all rendered correctly at real pixel density.

### 9.2 The items that came off the not-yet-designed list

⭐ **THE RULES/HOW-TO-PLAY SURFACE IS BUILT (P3, `7cced62`) — this read *"the rest is still NOT designed and must not be read as a settled plan: the rules/how-to-play surface, and monetisation."*** ⭐ **AUTH HAS COME OFF THIS LIST — it read "auth (accounts + email verification)" and is now BUILT (A1 to A6, `af7a96e`…`9af7afe`), ⭐ WITH THE DELETE FLOW LANDED AT D1 (`9261e7f`).** ⚠️ **A clause here read *"with the delete flow HELD"* — a SECOND site carrying that claim, found by sweeping for it rather than by reading the rung block alone.** ⭐ **THE SELECTION SCREEN HAS COME OFF THAT LIST — designed (`docs/SELECTION_SCREEN_DESIGN.md`) and BUILT (S1a through S3, `d9c05be`), and it is the consumer `PoolLoader.availableBuckets()` (`a8ae856`) previously lacked.**

### 9.3 The settings-screen design doc, as a prediction fulfilled

⚠️ **THE SETTINGS SCREEN SHIPPED WITHOUT A DESIGN DOC — `ff8bf27`, GAMEPLAY SECTION ONLY — AND THE DOC THIS BLOCK PREDICTED HAS SINCE LANDED.** It read *"THERE IS NO `docs/SETTINGS_SCREEN_DESIGN.md`"*. ⭐ **THE FORECAST WAS EXACT, AND THE DOC QUOTES IT BACK IN ITS OWN HEADER** — *"it is where the APPEARANCE section would land when that rung is picked up, because that half is the one carrying real decisions."* **This is a prediction FULFILLED, not a claim that drifted.**

### 9.4 The game screen's feature inventory, as built

`app/lib/screens/game_screen.dart` mounts `SudokuGrid` on a served puzzle and owns the whole input path. ⭐ **The GAME-OVER dialog carries an in-place REPLAY action (`5f82d37`)** that restarts the served puzzle from its starting position without generating, serving or navigating, while the **COMPLETION dialog LEADS OUT — "New Game" pops to `SelectionScreen` via `popUntil(isFirst)` — and shows the final elapsed time; it STAYED DISMISS-ONLY until `c850ae5`**. ⭐ **SINCE `d48f3fb`, A WIN CONFETTI BURST** — mounted as the last child of a page-level `Stack` wrapping the `Scaffold` body, above the page content and outside the board's `ClipRRect`. ⭐ **SINCE COMMIT 4 (`b56acbe` + `f2a1019`), APPLAUSE ON THE WIN** — a ~3 s clip fired `unawaited` beside the confetti, from a player built lazily at the first win.

### 9.5 The drift incident, the `e641e2e` message, and two measurements

*Moved from `CLAUDE.md` §25 in the regrowth pass (RG2), verbatim. ⛔ **What stayed there** — the paired-`docs(claude):` rule the drift sharpened, the comment-aware §6.7 grep property (relocated inside CLAUDE.md to the classic-solver-containment section, where it belongs), the `availableBuckets` listed-not-readable contract, and the settled one-loader shape.*

⛔ **AND THIS BLOCK HAD DRIFTED NINE COMMITS BEHIND THE WORK BEFORE `0f27c4a` — every app commit from the leaf widgets through G4 landed with its own reviewed `feat(app):` message, and not one of them reached CLAUDE.md, which went on saying *"no screen mounts it yet"* while the screen was built, playing and ending.**

⚠️ **NOTE ON `e641e2e`'s MESSAGE: it said §6.7's containment grep comes back clean.** ✅ **The CODE was clean then and now** — `_repeatsInUnit` calls `unitPeersOf` only, never `Board.isValidPlacement`, from port time. ⛔ **But the LITERAL grep flags `grid_painter.dart`'s doc comment, which NAMES `Board.isValidPlacement` to explain why the seam excludes it** — so the message's literal-grep claim was false when written (immutable now).

**The `availableBuckets` entry's superseded framing:** it read *"the selection screen's difficulty list is the ONLY guard"* and *"an open design question, not a copy"* — both were falsified by `a8ae856`.

**The `PoolLoader` lifetime measurement:** §1.1's closure is that **holding a loader across taps saves M3 − M5 ≈ 28–48 ms** and that the whole serve is under 50 ms — clearing any threshold a player perceives either way.

**The device-verification caveat the boot path outgrew,** verbatim as it stood: *"⛔ THE DEVICE VERIFICATION PREDATES AUTH AND IS NOT RE-EARNED BY IT: 'boots to the selection screen and plays a served puzzle — verified on one physical iPhone, iOS 26.6, release build; Android untested' was measured at `d9c05be`, before `AuthGate` sat in front of it. Nothing in the A1 to A6 rung has run on a device, so the boot path as it ships TODAY — Firebase init, gate, login screen — is untested on hardware."* ⛔ **The re-earning it demanded is what happened: the gate was verified WITH auth in front of it, not by inheriting `d9c05be`'s result.** `main_g3_debug.dart`'s removal was gated on that device verification rather than on the screen merely landing.
