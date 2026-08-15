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

*Moved from `CLAUDE.md` in commit 3a. The scaffold's four commits, the settings-store narrative,
and the four `41449cf` observations — the last of which `CLAUDE.md` had already marked "HISTORICAL,
NOT CURRENT STATE" in place.*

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
