# SELECTION_SCREEN_DESIGN.md — the screen that chooses a puzzle

**The paper design for the surface a player lands on: how it learns what the pool can serve, how
a tap becomes a served puzzle on a mounted `GameScreen`, and what it deliberately does not do.**
Written before any screen code, and what that code is grounded against. If the implementation
diverges from this doc, one of them is wrong — reconcile before committing.

Read alongside `CLAUDE.md` (the invariants, the discipline, decision 6 — **it wins on any
conflict**), `docs/AVAILABLE_BUCKETS_DESIGN.md` (§8 especially — the guard this screen is the
first consumer of), `docs/GAME_SCREEN_DESIGN.md` (§5.1–5.2 and §10, the screen this one
navigates to), `docs/STEP8_POOL_LOADER.md` (what `serve` promises), and
`docs/TRANSFER_MANIFEST.md` (the copy-adapt mechanisms).

⚠️ **THIS IS A DESIGN DOC, NOT A SCORED PREDICTION.** Like `CAGE_BOARD_DESIGN.md` and
`GAME_SCREEN_DESIGN.md`, it specifies build work rather than a measurement. ⭐ **But unlike
those, it RESTS on one** — §1 is measured ground, taken before the design was drafted precisely
so the async seam would not have to be designed for both branches of an unknown.

⭐ **THE PORT SOURCE IS SPLENDID'S `SelectionScreen` / `_SelectionScreenState`** (its
`app/lib/main.dart`, lines 2627–3264 at `e73e5c3`), read by targeted extraction during recon.
**Copy-adapt under `TRANSFER_MANIFEST.md`'s copy-clean mechanism for the presentation layer, and
copy-as-scaffold for `_onPlay`** — where the guard structure transfers and everything it guards
is replaced.

⚠️ **THIS DOC CITES SPLENDID BY LINE NUMBER, WHICH `CLAUDE.md`'s DOCUMENTATION RULE OTHERWISE
FORBIDS — the exception is deliberate and bounded.** That rule exists because line numbers ROT;
Splendid is a separate repo that is **done and not reopened**, and every citation here is pinned
to `e73e5c3`, so they index a frozen artifact and cannot rot. ⭐ **Every citation nonetheless
names its enclosing symbol as well** — `_onPlay` :2743, never a bare :2743 — so a reader who
distrusts the number can grep the symbol instead. **The pin neutralises the rule's concern; the
symbol is belt-and-braces.** ⛔ **This licenses nothing about THIS repo's files, where the rule
binds unchanged.**

---

## 0 — Scope

**In:** where the loader lives and how long it lives; the mount-time availability resolution and
what renders before it lands; the derived grid-size and difficulty lists; the initial selection;
re-validation when geometry changes; the Play path end to end — re-entrancy, `mounted`, serve,
the solution seam, the push; what is threaded to `GameScreen`; the failure surfaces; the layout
rule that keeps the banner's slot open; the test plan.

⛔ **Out, deliberately, and each is a boundary this design RECORDS rather than absorbs (§10):**
terminal navigation out of a finished game — ✅ **SINCE LANDED (`c850ae5`), see §10 boundary #1**;
the deletion of `main_g3_debug.dart`; the banner
widget itself; the Resume button and in-progress persistence; the settings port; the rules and
statistics screens; auth and `AuthGate`; analytics and `RouteAware`; the ad seam. **Nothing here
licenses building any of those.**

---

## 1 — The measured ground

⛔ **THIS SECTION IS THE DURABLE RECORD OF A MEASUREMENT THAT WOULD OTHERWISE DIE WITH THE
SESSION THAT TOOK IT.** `CLAUDE.md`'s rule is that a handoff is a pointer into a committed file,
never the only copy of anything. The instrument is `app/lib/main_measure.dart` (`74b0a50`), which
is committed for the same reason.

**iOS, physical device, `--profile`, cold. Two samples where two are shown; one where one.**

| # | measurement | result |
|---|---|---|
| M1 | `PrefsSeenStateStore.load()` | **2.4 – 6.0 ms**, no pool assets touched |
| M2 | `availableBuckets()`, fresh loader | **0.9 ms**, **zero packs opened** |
| M3 | first `serve` 6×6-hard, fresh loader | **28.1 and 48.4 ms**, 82 pack reads, 1,080 KiB |
| M4 | first `serve` 9×9-easy, fresh loader | **20.6 ms**, 12 pack reads, 2,442 KiB |
| M5 | second `serve`, same loader, 6×6-hard | **≈ 0 ms**, 1 further pack read |

**Neither axis dominates.** 6×6-hard is the read-count extreme (81 listed packs) and 9×9-easy the
bytes/parse extreme (2.4 MB); both land inside one to three frames.

### 1.1 The three closures this buys

- ✅ **A LOADING SURFACE BETWEEN TAP AND MOUNT: NO.** The whole serve is under 50 ms — there is
  nothing to show progress of. Splendid's `_kLoadingThreshold` race and its `GameLoadingScreen`
  stay NO-PORT, and **now for a measured reason rather than only "Killer does not generate on
  device."**
- ✅ **WHAT RENDERS BEFORE `availableBuckets()` RESOLVES: A FORMALITY.** 0.9 ms is sub-frame. The
  pre-resolve state still has to be *defined* (§4.2) — it is reachable in principle and a widget
  test pumps it — but it is not a designed surface and must not grow into one.
- ✅ **THE LOADER'S LIFETIME: NOT AN OPTIMISATION QUESTION.** M3 − M5 ≈ 28–48 ms is what holding a
  loader across taps saves. `docs/STEP8_POOL_LOADER.md`'s standing instruction — *"measure before
  optimising"* — is **DISCHARGED: measured, do not optimise.** The shape §3 chooses is therefore
  decided on clarity, with no performance stake either way.

### 1.2 The +1 signature — read, not inferred

⚠️ **THE PACK COUNTS ARE `readPack` CALLS, NOT DISTINCT FILES, AND THE ARITHMETIC IS `listed +
1`.** 82 against 81 listed for 6×6-hard; 12 against 11 for 9×9-easy. Confirmed by reading both
call sites: `_buildIndex` reads every listed pack for the `(tier, geometry)`, and `_decode` then
re-opens the one file holding the selected record — `_TierIndex` holds ids and a `(file,
position)` locator and deliberately **no bytes** (F4).

⛔ **THE ALTERNATIVE READING IS RULED OUT:** the shipped 6×6-hard listing did not grow at
promotion. The manifest still lists 81, and the pool total is still 187.

⚠️ **THE +1 IS A CACHE-SERVED READ BUT A GENUINE RE-PARSE.** The bytes come from the
`AssetBundle`'s string cache; the `jsonDecode` runs again. Per-pack size differs sharply — about
13 KB at 6×6-hard against about 203 KB at 9×9-easy — so the re-parse is a real, small share of
M4's 20.6 ms. ⛔ **THIS IS F4 WORKING, NOT A DEFECT.** Never materialising a tier's decoded set is
the whole loading model; re-parsing one pack is its price. **Do not "optimise" it without
understanding what it buys.**

### 1.3 What is NOT measured — stated, not implied

- ⛔ **ANDROID IS MEASURED-OWED.** `CLAUDE.md` is explicit that Android is TESTED, not assumed,
  and I/O cost is precisely the class of thing that diverges. **The design proceeds on the iOS
  numbers** because every one of them clears any threshold a player perceives by roughly 100 ms,
  so even a 3–4× Android penalty stays sub-spinner and none of §1.1's closures flip. **It is a
  debt, not an open question — and it is recorded HERE rather than in a session note precisely
  because that is the kind of debt that evaporates.**
- ⚠️ **M5 IS A 6×6-HARD NUMBER AND DOES NOT GENERALISE UNCHANGED.** The memoised serve still runs
  `_decode`, so it still re-parses one pack — trivial at ~13 KB, **unmeasured at 9×9-easy's ~203
  KB.** The conclusion is unaffected (sub-frame either way); the claim stays honest to what was
  measured. ⛔ **Do not restate M5 as a flat zero.**
- **Nothing here measures the screen.** No widget builds, no navigation, no frame timing. These
  are the loader's I/O and parse costs, which is the hinge the design bends on and **not** the
  same claim as "the tap feels fast."

---

## 2 — The async seam — the recon's hard half

**Two awaits, and they are the whole of it: one at mount for the guard, one per tap for the
serve. No loading surface, no threshold race, no progress screen.**

⛔ **THE GENUINELY NET-NEW THING IS THAT THE SCREEN'S OWN BODY DEPENDS ON AN ASYNC RESULT.**
Splendid's chip list is `static const` and its screen renders completely on frame one; only its
tap handler is async. Killer's grid-size options *and* difficulty chips both come from a
`Future`. **That has no port**, and §4.2 is its answer.

⭐ **BUT THE GUARDS AROUND THE TAP DO PORT, CODE AND REASONING COMMENTS BOTH** — an early recon
framing had them as net-new and that was wrong:

- **`if (_starting) return;`** — Splendid's `_onPlay` (`main.dart`:2743, at `e73e5c3`). Its
  comment is the mechanism and comes over: Dart is single-threaded, so a second tap's callback
  cannot begin until the first yields at its first `await`; **the check plus the `setState`, both
  before that first await, are what actually prevent a double-tap**, independent of whether the
  button has visually re-rendered as disabled.
- **`if (!mounted) return;` after every await, before any `setState` or `context` use** —
  Splendid's `_onPlay` again (:2768 and :2797). ⭐ **Not decoration: the analyzer enforces it.**
  `use_build_context_synchronously` fires on a `Navigator.push(context, …)` after an await, and a
  `State`'s `mounted` guard is what satisfies it. **Correctness and the lint want the same line.**

### 2.1 Mount

```
initState:
  _init()                                  // unawaited; no async initState

_init() async:
  store   = await PrefsSeenStateStore.load()        // M1
  loader  = PoolLoader(source: AssetPackSource(), seen: store)
  buckets = await loader.availableBuckets()         // M2
  if (!mounted) return
  setState { _loader = loader; _buckets = buckets; seed the selection (§4.3) }
```

**The idiom is Splendid's `_reloadSavedGame` (:2721–2725) — kick off in `initState`, `setState`
when it lands, `mounted`-guarded.** ⚠️ **It is a weak precedent for the STAKES and the difference
is the point:** a null `_savedGame` renders a perfectly good Splendid screen (the Resume button is
simply absent), whereas a null bucket Map leaves this screen with nothing to render at all. **The
idiom is right; §4.2 is what covers the gap it does not.**

⛔ **NOT A `FutureBuilder`, and the reasons are structural rather than stylistic.** The codebase
contains no `FutureBuilder` idiom anywhere; the loader has to be held as a field regardless, so a
builder would own nothing; and the loading branch a builder forces into `build` is exactly the
pre-resolve state §1.1 measured as a formality — it would make a 0.9 ms window look like a
designed surface.

⚠️ **NO `WidgetsFlutterBinding.ensureInitialized()` HERE**, unlike `main_g3_debug.dart`. That
harness needs it because its work runs BEFORE `runApp`; this runs in `initState`, after, where
`runApp` has already brought the binding up. Named because the two files will read as
inconsistent otherwise.

⛔ **AND NO TIMEOUT HERE, unlike that harness — the asymmetry is deliberate.** An unbounded await
before `runApp` is the black-screen-before-first-frame hazard, which is why `main_measure.dart`
and `main_g3_debug.dart` both bound theirs. **This screen has already painted.** A wedged platform
channel degrades to "the controls never enable", which §4.2's state already describes, and adding
a timeout would mean designing a timeout-distinct error surface for a failure with no evidence
behind it.

⚠️ **THIS DECISION IS CHALLENGED BY §12 ITEM 10, AND THE POINTER IS BIDIRECTIONAL SO NEITHER END
READS AS SETTLED ALONE.** SET2 put the same `getInstance()` await on the PER-TAP path, where the
degraded state is a permanently disabled Play button rather than controls that never arrive — and
MEASURED that the failure is a HANG rather than a throw, so §6.2's catch cannot cover it.

### 2.2 Mount failure — catch, and fail VISIBLY

**`_init()` is wrapped, and a throw is held in `_initError` and rendered.**

⛔ **THE DEFAULT IS THE WORST OUTCOME, WHICH IS WHY THIS IS DECIDED RATHER THAN LEFT.** An
unhandled error in an unawaited `initState` future does **not** crash the app — it logs to a
console nobody has attached and leaves the screen in its pre-resolve state **forever**. The player
sees a home screen whose controls never arrive, with no signal at all.

**What can throw:** `PrefsSeenStateStore.load()` on a platform-channel failure;
`availableBuckets()` with `FormatException` on a malformed manifest or `PackNotFoundException` if
`assets/pool/manifest.json` is not in the bundle.

⚠️ **EVERY ONE OF THOSE IS A BUILD DEFECT, NOT A RUNTIME CONDITION** — the pool is a bundled
asset, and `app/test/pool/` already guards its presence at build time. **So the surface is
terminal and offers NO RETRY:** retrying a missing asset never succeeds, and a retry button would
promise recovery that cannot happen. It states that the puzzle pool could not be read, and stops.

⛔ **IT IS NOT A DESIGNED ERROR EXPERIENCE AND MUST NOT GROW INTO ONE.** Its whole job is to fail
visibly instead of hanging — the same reasoning `main_g3_debug.dart`'s error path already carries.

### 2.3 The tap

```
_onPlay() async:
  if (_starting) return;                              // _onPlay :2743, verbatim + comment
  buckets = _buckets;  if (buckets == null) return;   // not resolved yet
  config  = _config;   tier = _tier;  if (either null) return;
  if (!(buckets[config]?.contains(tier) ?? false)) return;   // §6, belt-and-braces

  setState(() => _starting = true);                   // before the first await
  try:
    settings = await GameSettingsStore().load()       // SET2 — §5.3, BEFORE serve
    served   = await _loader!.serve(config: config, tier: tier, now: DateTime.now())
    solution = served.puzzle.solution ?? throw StateError(…)      // §5.2
    if (!mounted) return;
    setState(() => _starting = false);
    await Navigator.push(context, MaterialPageRoute(
      settings: const RouteSettings(name: 'game'),
      builder: (_) => GameScreen(puzzle: served.puzzle, solution: solution,
                                 difficulty: tier,
                                 showErrors: settings.showErrors,
                                 mistakeLimit: settings.mistakeLimit,
                                 hintBudget: settings.hintBudget)))
  catch (error):
    if (!mounted) return;
    setState(() => _starting = false);
    show a SnackBar naming the failure                // §6.2
```

⭐ **`load()` GOES FIRST BECAUSE `serve` STAMPS THE SEEN-STATE STORE** — a tap that served and THEN
failed would consume a puzzle out of the tier for nothing. ⚠️ **There is deliberately no `mounted`
check between the two** (§3.1's one-stamp magnitude), **and deliberately no timeout** — §12 item 10.

⭐ **`_starting` CLEARS BEFORE THE PUSH, NOT AFTER — PORTED FROM SPLENDID'S `_onPlay` (:2769,
:2798) AND THE REASON MATTERS.** `Navigator.push`'s future does not complete until the player
comes BACK, so clearing after the await would leave the button disabled for the entire game and
only re-enable it on return. Nothing can re-enter meanwhile — the game screen covers this one.

⛔ **AND THE CLEAR IN THE CATCH IS LOAD-BEARING, NOT TIDINESS: a throw that leaves `_starting`
true BRICKS THE SCREEN.** Play never re-enables, and the player's only recovery is killing the
app. That is the single worst failure this path can produce and it costs one line to prevent.

---

## 3 — Where the loader lives — DECIDED, and flagged for review

⭐ **ONE `PoolLoader`, HELD AS A `State` FIELD: built in `_init()`, used for the guard and for
every serve, dropped when the screen is disposed.**

**The reasoning, visible rather than buried:**

- ⛔ **"PER-TAP, CONSTRUCT-AND-DISCARD" MIS-NAMES THE SHAPE THAT IS ACTUALLY AVAILABLE.** The
  screen must already hold a loader **at mount**, because that is what answers
  `availableBuckets()`. Constructing a *second* loader on each tap while the mount-time one is
  still alive is not simpler than reusing it — it is stranger, and a reader would rightly ask why.
- **It is NOT the homeless long-lived loader.** `CLAUDE.md` records that a longer-lived loader "has
  no home today — there is no DI and no root state object, so the only shapes the codebase contains
  are a module-level global or a `State` field." **This is the second of those two.** No DI, no
  global, no app-lifetime object, no new architecture.
- **The measurement killed the performance stakes in both directions** (§1.1). A repeat game in the
  same tier costs ≈ 0 ms instead of 28–48 ms; the reverse choice would cost 28–48 ms per game. Both
  are acceptable, so this is decided on clarity.
- ⚠️ **`CLAUDE.md` WARNS THAT SPLENDID'S CONSTRUCT-AND-DISCARD REPOSITORY IDIOM "DOES NOT TRANSFER
  TO `PoolLoader` FOR FREE"** — Splendid's repositories are stateless with everything in
  `shared_preferences`, while `PoolLoader` memoises `_packEntries` and `_indexes`. **A `State`
  field is what that warning points at.**

**Residency this implies, bounded:** the manifest entry list, plus one `_TierIndex` per tier the
player actually opens — at most six, in practice one or two. The largest is roughly 5,450 ids
(9×9-easy), about 165 KB of character data, and **no decoded puzzles at any point** (F4).

⚠️ **FLAGGED FOR REVIEW, NOT SLIPPED IN:** this is the one shape decision in the doc that is
genuinely reversible and genuinely arguable. **If review prefers construct-per-tap, the change is
local** — `_init()` keeps a loader only long enough to call `availableBuckets()`, and `_onPlay`
builds its own — and it costs 28–48 ms per game and nothing else.

### 3.1 Disposal, and the flush that is NOT built

**`dispose()` does nothing loader-related.** `PoolLoader` holds no resources needing release.

⛔ **`PrefsSeenStateStore.flush()` IS DELIBERATELY NOT CALLED HERE, AND THE REASON IS THAT IT
WOULD BE DEAD CODE.** This screen is `main.dart`'s `home:` — it is not disposed in normal
operation, so a dispose-time flush would never run at the moment it is needed. **The real home for
a flush is an app-lifecycle handler**, which arrives with in-progress persistence.

⚠️ **AND WHOEVER BUILDS THAT INHERITS A KNOWN ANDROID TRAP, RECORDED HERE SO IT IS NOT
REDISCOVERED:** `CLAUDE.md` states that fullscreen ads present in `google_mobile_ads`' own Android
Activity, so `didChangeAppLifecycleState` fires `paused` **mid-ad on Android only**. Any handler
reacting to `paused` must distinguish "an ad is up" from "the player left." **The worst case
without the flush is losing one stamp — one puzzle may be served twice — which is why this is a
pointer and not a blocker.**

---

## 4 — State, and what renders before the pool answers

### 4.1 The inventory

| holds | name | note |
|---|---|---|
| the loader | `_loader` | `PoolLoader?` — null until `_init()` lands (§3) |
| what the pool can serve | `_buckets` | `Map<GridConfig, Set<Difficulty>>?` — the whole guard |
| the chosen geometry | `_config` | `GridConfig?` — **a config, never an `int` size** |
| the chosen tier | `_tier` | `Difficulty?` |
| the tap-in-flight flag | `_starting` | `bool`, the re-entrancy guard |
| a mount failure | `_initError` | `Object?` (§2.2) |

⛔ **`_config` IS A `GridConfig`, NOT SPLENDID'S `int _gridSize`.** That type change is the whole
of `AVAILABLE_BUCKETS_DESIGN.md` §1.2 landing: the Map is keyed by `GridConfig`, the screen must
hold one to call `serve`, and **the `_gridSize == 9 ? GridConfig.classic9() : GridConfig.six()`
construction Splendid performs at two sites — `_onPlay` (:2744) and `_onResume` (:2897), at
`e73e5c3` — disappears entirely.** Keeping an `int` would reintroduce geometry arithmetic in
widget code, which invariant #4 exists to prevent.

⛔ **DELIBERATELY ABSENT:** `_savedGame` and everything resume (§10), `_seedRng` and every
generation field, `_kLoadingThreshold`, `_subscribedRoute` and the `RouteAware` machinery,
`_scope` and the auth seam.

### 4.2 Before `_buckets` resolves — DEFINED, not designed

**With `_buckets == null` the screen renders its header and NOTHING SELECTABLE: no grid-size
options, no chips, Play present and disabled.**

⭐ **THE HONEST FORM OF THIS IS AN ABSENCE, NOT A SPINNER.** At 0.9 ms after M1's 2.4–6.0 ms, this
state is gone before or during the first frame. **A spinner that appears and vanishes within one
frame is worse than nothing** — it is a flash the player registers as jank. Splendid reasons
identically about its own threshold, avoiding a spinner on the fast path precisely to avoid
flicker.

⛔ **AND IT MUST NOT GROW.** §1.1 closed this as a formality. Any future work that makes this state
richer is optimising a window nobody can see; if it ever needs to be rich, that means the
measurement moved and §1 needs re-taking first.

⚠️ **THE STATE IS STILL REACHABLE AND STILL TESTED** (§9, T1). "Too fast to see" is not "cannot
happen": a cold device, a wedged channel, or a widget test's pumped frame all land in it, and a
state that renders wrongly there would be a real crash rather than a cosmetic one.

### 4.3 The initial selection — SEEDED FROM THE MAP, never guessed

⛔ **`_config` AND `_tier` ARE NULL UNTIL THE MAP RESOLVES, AND ARE SEEDED FROM IT.** Splendid
defaults `_gridSize = 9` and `_difficulty = Difficulty.medium` as field initialisers, which
Killer must not copy: **a default chosen before the Map is in hand presumes an availability
nothing has confirmed.** Since §4.2 renders nothing selectable anyway, there is no window in which
a pre-seeded value would be visible — the default buys nothing and risks a selection the pool
cannot serve.

**Seeding, when the Map lands:**

1. **Geometry:** `GridConfig.classic9()` if it is a key, else the key with the smallest `size`.
   Splendid's default is 9×9 and Killer's flagship is 9×9 — but it is **checked against the Map**
   rather than assumed. ⭐ This is the one place a `GridConfig` is constructed in this screen, and
   it is a **probe against the Map's keys**, never the source of an option.
2. **Tier:** the preference rule below, wanting `Difficulty.medium` — matching Splendid's default.

### 4.4 ⭐ ONE PREFERENCE RULE, STATED ONCE, USED TWICE

```
preferred(available, want) =
    want if available contains want,
    else the member of `available` minimising |index − want.index|,
    ties broken toward the EASIER member (lower index)
```

**It seeds the initial tier (§4.3) and re-validates on a geometry change (§5.2).** One rule, two
call sites — the discipline `STEP8_POOL_LOADER.md`'s ORDERING section applies to its own
comparison rule, for the same reason: two rules that agree until they don't are the defect.

**Ties break toward the easier side** because that is what Splendid's now-dead 6×6 fixup did
(Expert → Hard, a demotion) and because **serving a HARDER puzzle than the player selected is the
worse error** — it is the one direction the player cannot recover from without noticing mid-game.

⛔ **BUT THE CLAMP CANNOT FIRE AGAINST THE SHIPPED POOL, AND NEITHER CAN THE TIE-BREAK — SO
NEITHER IS VALIDATED BY ANYTHING THAT SHIPS.** The six buckets are symmetric: every tier the pool
carries is carried on **both** geometries, so `available` always contains `want` and the rule
returns at its first clause every time. **The minimising branch and its tie-break direction are
reached only by a synthetic manifest** (§9, T4), which is the same caveat §5.2 carries for
re-validation as a whole — restated here because §4.4 is where the *direction* is chosen and a
reader meeting the rule first would otherwise read a shipping behaviour into it.

⚠️ **IT IS THEREFORE CHOSEN ON PRINCIPLE, NOT MEASURED OR OBSERVED.** The reasoning above is the
whole of its justification; no configuration this app ships exercises it. **If a future pool is
ever asymmetric — a tier on one geometry and not the other — this is the clause that decides what
the player gets, and it will be firing for the first time.** ⛔ Do not cite T4 passing as evidence
the direction is *right*: T4 proves the clamp happens, not that easier-on-a-tie is the behaviour a
player wants.

⭐ **`available` IS NEVER EMPTY, AND THAT IS A STRUCTURAL PROPERTY RATHER THAN AN ASSUMPTION ABOUT
THE POOL.** `availableBuckets()` creates a Map key only in the same expression that adds a
difficulty to it — `(buckets[GridConfig(…)] ??= <Difficulty>{}).add(difficulty)` — so **no key can
map to an empty set.** The rule therefore needs no empty branch, and a future reader must know this
holds by construction, not by the shipped six buckets happening to be populated.

---

## 5 — What the screen derives, and what it hands on

### 5.1 The two derived lists

- **Grid-size options — `_buckets.keys`, sorted ascending on `size`.** ⛔ **NOT two hardcoded
  options.** Splendid writes `_SizeOption(size: 6, …)` and `_SizeOption(size: 9, …)` into a `Row`
  literally, inside `_SelectionScreenState.build` (:3090–3108, at `e73e5c3`); building from the
  keys is what stops the screen re-declaring half of what it just derived
  (`AVAILABLE_BUCKETS_DESIGN.md` §8).
  ⚠️ **The `Row` of `Expanded`s is right for the two geometries the pool ships and would read
  badly past about three.** Stated so a third geometry is a layout decision someone makes, not a
  silent cramping.
- **Difficulty chips — `_buckets[_config] ?? const <Difficulty>{}`, sorted on `Difficulty.index`.**
  ⭐ **This single line is what replaces `_difficulties9x9` and `_difficulties6x6`.** The sort is
  the caller's job by design: `Set<Difficulty>` is unordered because the manifest's entry order is
  a build artifact, and `tier_table.dart` documents the enum's ordinal as meaningful
  (easiest → hardest).

**`_SizeOption` and `_DifficultyChip` port from Splendid** (:3189–3225, :3227–3264) — presentation
only. `_SizeOption` takes a `GridConfig` instead of an `int` and labels itself
`'${config.size}×${config.size}'`; `_DifficultyChip` comes over unchanged, capitalising
`difficulty.name`.

### 5.2 Re-validation on a geometry change — what REPLACES the dead fixup

```
_onGridSizeChanged(GridConfig next):
  setState {
    _config = next
    _tier   = preferred(_buckets![next], _tier!)      // §4.4
  }
```

⛔ **SPLENDID'S 6×6-EXPERT FIXUP IS DEAD AND MUST NOT PORT.** `_onGridSizeChanged` (:2727–2734)
demotes a selected Expert to Hard when the player switches to 6×6 — a second expression of a rule
its `_difficulties6x6` list already expressed by omission. **Under a derived list, Expert is never
offered on either geometry, so the fixup has nothing to correct.**

⚠️ **WHAT REPLACES IT IS A DIFFERENT JOB, NOT A RENAME.** The fixup encodes one hardcoded pair;
re-validation asks the Map whether the *current* tier survives the *new* geometry, whatever either
is. **Today's six buckets are symmetric, so this can never fire against the shipped pool** — which
is exactly why it is specified from the API's guarantees and tested against a synthetic manifest
(§9, T4) rather than against the bundle.

### 5.3 What is handed to `GameScreen`

**`puzzle`, `solution`, `difficulty`, and — since SET2 (`be491a5`) — `showErrors`, `mistakeLimit`
and `hintBudget`. Nothing else.**

- ⚠️ **THE TIER IS CALLER-HELD, NOT ROUND-TRIPPED.** `ServedPuzzle` carries `{id, puzzle}` and no
  tier, and `KillerPuzzle` has none either, so the screen re-supplies to `GameScreen` exactly what
  it handed to `serve`. Recorded at `main_g3_debug.dart`'s own header; restated here because it is
  the kind of thing that reads like an oversight.
- ⭐ **THE NON-NULL SOLUTION SEAM MOVES HERE.** `KillerPuzzle.solution` is nullable on the type —
  the generator legitimately produces puzzles without one — while `PoolLoader._decode` requires the
  record's `s` and throws rather than serving a solution-less puzzle. `GAME_SCREEN_DESIGN.md`
  §4.1(iii) puts that discharge at the call site, once, so the screen below carries no
  nullable-solution path. It currently lives in `main_g3_debug.dart`; **this screen is where it
  belongs, and ⛔ not as a bare `!`** — the throw names the violated invariant.
- ✅ **`showErrors`, `mistakeLimit` and `hintBudget` ARE THREADED AS OF SET2 (`be491a5`)** —
  resolved from `GameSettingsStore` in the tap handler and passed to `GameScreen`
  (`GAME_SCREEN_DESIGN.md` §10 items 3 and 4, both now settled). ⛔ **THIS BULLET READ *"ARE NOT
  THREADED"* AND *"BUT NOTHING READS IT"*; both are SUPERSEDED.** The constructor defaults remain,
  and are now reachable only from a caller that omits them — on the product path `_onPlay` always
  supplies resolved values.
  ⭐ **THE RULE THIS BULLET DESCRIBED IS EXACTLY WHAT SET2 BUILT — the anticipation is SATISFIED,
  not deleted:** the values are resolved **HERE**, in the tap handler, and threaded in — **never
  read inside `GameScreen`**, whose fresh-init runs synchronously in `initState` and would race an
  async settings load. Splendid's `_onPlay` states this at :2750–2753 and it is the reason its
  budgets are parameters at all.

---

## 6 — The failure surfaces

### 6.1 What `serve` can throw, and which of them the guard actually prevents

| throw | when | prevented by the chip list? |
|---|---|---|
| `StateError` | the manifest lists no pack for `(geometry, tier)` | ⚠️ **By DISCIPLINE, not by type** |
| `PackNotFoundException` | a LISTED pack is not in the bundle | ❌ **No — "available" means LISTED, not READABLE** |
| `FormatException` | a record is corrupt (`p`/`s`/`id` malformed) | ❌ No |

⛔ **THE GUARD DOES NOT MAKE `serve`'s THROW UNREACHABLE, AND THIS DESIGN MUST NOT CLAIM IT DOES.**
`AVAILABLE_BUCKETS_DESIGN.md` §8 says so at the API: nothing stops a caller passing an unlisted
pair. **The Play-enabled check (§2.3) is belt-and-braces behind the chip list, and cheap** — but
the chips are derived from the same Map, so both guards can only be wrong together, and neither is
a type-level guarantee.

⚠️ **`PackNotFoundException` IS THE ONE THAT IS GENUINELY REACHABLE**, and its cause is a build
defect the exception's own message names: Flutter's directory-form asset entry is non-recursive, so
`assets/pool/` alone ships the manifest and none of the 388 packs. A committed real-bundle test
stands guard over exactly that; this screen is where the failure would surface if it ever slipped.

### 6.2 What the screen does about them — one treatment, deliberately

**Catch, clear `_starting`, show a `SnackBar`. No retry loop, no fallback puzzle.**

⛔ **NO FALLBACK TO A DIFFERENT PUZZLE OR TIER, and this is the load-bearing half.** Silently
serving something else on a corrupt pack **masks a build defect behind a working-looking app** —
the pool would degrade quietly, which is the invisible-drift class this project hunts everywhere
else. **A visible failure on a case that cannot happen in a correct build is the right trade.**

⚠️ **`serve`'s three throws get ONE treatment on purpose.** They differ in cause and not in what the
player can do about them, which is nothing. Distinguishing them in the UI would be inventing three
error experiences for three build defects.

⭐ **SET2 (`be491a5`) ADDS A FOURTH SOURCE UNDER THE SAME TREATMENT, AND ITS THROW SURFACE IS
NARROW.** `GameSettingsStore.load()` is tolerant per field, so corrupt or legacy prefs cost one
default rather than a throw; what remains is `SharedPreferences.getInstance()` failing, and when it
THROWS it lands here like the rest.

⛔ **BUT A CATCH COVERS THROWS, WHICH IS NARROWER THAN "COVERS FAILURE" — MEASURED, NOT REASONED.**
A wedged or absent platform channel makes `getInstance()` **NEITHER RESOLVE NOR THROW**: the tap
parks on the await, `_starting` stays true, Play never re-enables, and **nothing in this section
runs, because there is no exception to catch.** ⚠️ **Do not describe §6.2 as covering a settings
failure** — it covers a settings THROW. **The hang is §12 item 10's subject.**

---

## 7 — Layout, and the slot that is kept open

**Splendid's body structure ports copy-clean:** `AppBackground` → `SafeArea` → `Padding(24)` →
`Column` — header, `GRID SIZE` label, the size row, `DIFFICULTY` label, the chip `Wrap`, `Spacer`,
then full-width Play at the bottom.

⚠️ **AS BUILT, THE `AppBackground` LINK OF THAT CHAIN WAS DEFERRED — AND THE DEFERRAL IS NOW
DISCHARGED.** This section read *"the images are not in this repo and `app/pubspec.yaml` declares
no `assets/wallpapers/` entry"*, so a non-`none` `appWallpaperNotifier` would make
`AppBackground` call `Image.asset` on a missing file. ✅ **`6f8a600` SHIPPED ALL 11 JPGs AND THE
ONE PUBSPEC LINE** — the trap is gone rather than gated. ⛔ **`CLAUDE.md` still wins on conflict,
but it no longer records unshipped assets either**, so that pointer now leads to the inverted
claim, not to a trap.

⛔ **AND THE "FOUR SCREENS REFUSE `AppBackground`" COUNT IS SUPERSEDED — THE LIVE SET IS THREE
SCREENS THAT NOW USE IT.** `settings_screen.dart` was wrapped at `6f8a600`; `game_screen.dart`
and `selection_screen.dart` at `4f36046`. **Only `shell_placeholder_screen.dart` still refuses,
and it is unreferenced dead code** whose deletion `CLAUDE.md` records as deliberately deferred.
⚠️ **The count entered this file at `b63ba07` and was falsified JOINTLY by A1/A2 and A3** — by
neither alone, which is why no single commit message reads as the one that broke it. **The
overlay-style obligation it named did NOT go away:** `AppBackground` supplies the system-bar
style for an AppBar-less screen, which is what these screens gained by being wrapped.

⚠️ **THE COST THIS SECTION PREDICTED DID NOT MATERIALISE, AND THAT IS RECORDED RATHER THAN
DELETED.** It argued the deferral was concrete rather than a preference: `widget_test.dart`
activates `AppWallpaper.beachSunset` and pumps `SudokuApp`, so wrapping this screen would mean
*"a one-line swap plus a test repair"*. ✅ **`4f36046` CHANGED NO TEST FILE** — its diff is two
`lib/` files — **and its message records `widget_test` green at its baseline.** **The deferral
was still reasonable on what was known then; the predicted cost simply was not there.**

⛔ **AND IT DID NOT LAND AS "ONE LATER COMMIT ACROSS THEM ALL".** That intent — the screens kept
identical on this point precisely so they could close together — was overtaken by the rung's
shape: settings closed with the appearance work it belonged to, selection and game followed as
their own reviewed commit. **Two commits, not one, and nothing was lost by the split.**

⛔ **THE HEADER'S ICON ROW DOES NOT PORT AS A ROW OF ICONS — Rules and Statistics do not exist.**
⭐ **SETTINGS PORTS ALONE, as a single trailing gear** (`ff8bf27`): the wordmark takes an
`Expanded` inside a one-action `Row` and the gear sits beside it, matching `game_screen.dart`'s
pause-button vocabulary. **The wordmark and subtitle port as shape; their strings are a product
call, not this design's.**

### 7.1 The banner's structural slot — A COMMENT AND A LAYOUT RULE, NOT A WIDGET

⛔ **NO EMPTY `bottomNavigationBar`, AND NO RESERVED-HEIGHT BOX.** A placeholder that renders
nothing is dead code, and reserving vertical space would show the player a gap for a banner that
does not exist — worse, an anchored/adaptive AdMob banner's height is not knowable in advance, so
any reserved number would be wrong anyway.

**What "reserve the slot" means, and all it means:**

1. **Play stays the LAST child of the body `Column`, with nothing appended below it.**
2. **A comment at the `Scaffold` records where the banner goes and why**, carrying Splendid's two
   reasons verbatim in substance: a banner appended as the Column's last child would be the
   immediate neighbour of the primary button — one thumb-overshoot from an accidental tap, which
   `CLAUDE.md`'s ad rules forbid — and `bottomNavigationBar` does **not** auto-inset, so under
   Flutter's `targetSdk` 36 and Android 15+ enforced edge-to-edge it needs `SafeArea(top: false)`
   or it sits under the gesture pill.

**Zero shipped pixels, and the retrofit the recon warns about does not happen** — because the
layout was never cut in a shape that precludes it.

---

## 8 — Verify by absence

The repo's standing idiom. Each line is greppable against the built screen:

- **No `_difficulties9x9` / `_difficulties6x6`**, and no hardcoded tier list of any name.
- **No `pushReplacement`, no `replace:` parameter** — §10 boundary #6.
- **No `int` grid size**, and no `size == 9 ? … : …` geometry construction.
  ⚠️ `GridConfig.classic9()` appears **exactly once**, in §4.3's seed, as a **probe against the
  Map's keys** — never as the source of an option.
- **No `readManifest` call in `app/lib`'s screen layer** — a second manifest parser beside the
  loader's is what `AVAILABLE_BUCKETS_DESIGN.md` §0 rejected.
- **No `PuzzlePool`, no `generatePuzzleInBackground`, no `compute`, no isolate, no `Random`.**
- **No threshold constant, no `Future.any` race, no loading screen** (§1.1).
- **No `Board.isValidPlacement` / `peersOf` / `isSolved`** — the committed containment grep test
  over `app/lib` already covers this and needs no change.
- **No empty `bottomNavigationBar` and no fixed-height spacer at the foot** (§7.1).
- **No `_savedGame`, no resume branch** (§10 boundary #10).
- **No `FutureBuilder`** (§2.1).

---

## 9 — Test plan

**`flutter test`, widget-level.** ⭐ **The screen takes ONE optional `@visibleForTesting`
constructor parameter: an already-built `PoolLoader`.** When null, it builds the production one in
`_init()`. **This mirrors Splendid's `userScope` seam exactly**, including the annotation, so the
analyzer flags any production call site that ever passes it. A test supplies a loader over
`AssetPackSource(bundle: <fake>)` — the idiom `asset_pack_source_test.dart` already established —
and a four-line in-memory `SeenStateStore`.

| # | test | what it guards |
|---|---|---|
| T1 | pumped but not settled: no chips, no size options, Play disabled, nothing throws | §4.2 — the state is unreachable-in-practice but not unreachable |
| T2 | settled: chips are exactly the Map's set for the seeded geometry, **in `Difficulty.index` order** | §5.1, the derived list and its ordering |
| T3 | a fake manifest with ONE geometry renders ONE size option | §5.1 — options come from keys, not from a literal pair |
| T4 | ⭐ a fake manifest where the second geometry lacks the selected tier: switching **clamps** per §4.4 | §5.2 — the case the shipped symmetric pool cannot exercise |
| T5 | seeding: 9×9 is chosen when present; `medium` when available; the clamp applies when not | §4.3 |
| T6 | ⭐ double-tap Play → **exactly one** `serve` | §2.3 re-entrancy, the guard ported from Splendid's `_onPlay` :2743 (`e73e5c3`) |
| T7 | ⭐ `serve` throws → `_starting` clears, Play is enabled again, a SnackBar shows | §6.2 — the bricked-screen failure |
| T8 | mount throws → the terminal error surface renders; the screen does **not** sit in T1's state | §2.2 |
| T9 | ⭐ Play pushes `GameScreen` **and the selection screen is still beneath it** — popping returns here | §10 boundary #6: `push`, never `pushReplacement` |
| T10 | the tier handed to `GameScreen` is the tier tapped | §5.3, caller-held tier |
| T11 | ⭐ stored NON-DEFAULT settings reach the pushed `GameScreen` **and are consumed** — the status table renders them | §5.3 — SET2's threading, end to end |
| T12 | empty prefs → the pushed `GameScreen` carries the defaults, not zeroes | §5.3 — the silent-zeroing failure |

⛔ **T9 IS NOT A NAVIGATION FORMALITY.** It is a mechanical guard on the push: if the push were
ever changed to `pushReplacement`, the platform back-exit disappears and a finished game becomes
a dead end. **The test fails in that world.**

⚠️ **THIS READ *"the ONLY mechanical guard that the deferral of terminal navigation stays a
deferral"*, AND THE COUNT IS WHAT CHANGED — not just the tense.** Terminal navigation landed at
`c850ae5`, so there is no deferral left to keep; and **T13 (`selection_screen_test.dart`) now
guards the same `push` from the other side** — it drives a served puzzle to a win and asserts
that "New Game" pops back to this screen, which `pushReplacement` would break by leaving
`popUntil(isFirst)` nothing to reach. ⭐ **Two guards on one constraint, for two different
reasons.**

⚠️ **NO REAL-BUNDLE TEST IS ADDED HERE.** `app/test/pool/available_buckets_bundle_test.dart`
already pins the shipped manifest to exactly six buckets and asserts `beginner`/`expert` are absent
on both geometries. **Re-asserting that through the widget layer would be a second copy of a claim
the pool tests own**, and it would be the weaker copy.

---

## 10 — Boundaries — RECORDED, not absorbed

**Four scope calls, settled by Rohan before this design was drafted so the chunk has an edge.**
Each is out, and each is out for a stated reason:

1. ⛔ **TERMINAL NAVIGATION IS ITS OWN STEP.** `GameScreen`'s completion and game-over dialogs are
   dismiss-only; a New Game / back-to-menu route is real work with its own decisions and `G4`
   deferred it here knowing that.
   ⭐ **AND THIS CHUNK IS NOT A DEAD END, WHICH IS WHY THE DEFERRAL IS SAFE:** the moment
   `GameScreen` is *pushed* rather than being `home:`, the platform supplies the exit — Android's
   back gesture, iOS's edge swipe on a `MaterialPageRoute`.
   ⛔ **THE CONSTRAINT THAT FALLS OUT IS ON THIS DESIGN: the push is `Navigator.push`, and
   Splendid's `replace: true` / `pushReplacement` path is DROPPED WITH REASON.** Splendid needs it
   only to swap out its loading screen, which Killer does not have. **Porting it would strand the
   player on a finished board with no route back — turning a deferred nicety into a shipped
   defect.** T9 guards it.

   ✅ **SUPERSEDED — TERMINAL NAVIGATION LANDED AT `c850ae5`, AND THE CONSTRAINT THIS BOUNDARY
   IMPOSED IS STRENGTHENED RATHER THAN RETIRED.** The completion dialog's "New Game" calls
   `popUntil(isFirst)`, which needs a first route that is NOT the game screen — so
   `Navigator.push` is now required by **two** independent reasons, the platform back-exit and
   the New Game action, where this boundary named only the first. ⛔ **The boundary is kept as
   the record of a scope call that was correct when made**; the game-over dialog still offers
   replay and dismiss only.
2. ⛔ **`main_g3_debug.dart`'s DELETION IS ITS OWN COMMIT, SEQUENCED AFTER THIS SCREEN IS
   DEVICE-VERIFIED** — not merely after it lands. That harness is the only thing that has ever put
   a served cage board on a physical device, and **invariant #7's on-device prototype is still
   un-run**: `kLabelInsetRatio` (0.26), the value-font ratio and the spike-derived cage stroke and
   dash constants are all untuned. ⛔ **Do not delete the proven path while the replacement is
   unproven.** The file's own header names this screen as its trigger; the honest reading of that
   trigger is *when the screen actually does the job on a device*.
3. ⛔ **THE BANNER IS A COMMENT AND A LAYOUT RULE, NOT A WIDGET** — §7.1 in full.
4. ⛔ **RESUME IS BLOCKED AND NAMED, WITH NO DEAD BRANCH.** `GameScreen._persist()` is call-wired
   and body-empty, so nothing survives a relaunch and there is nothing to resume *from*. A Resume
   button guarded by a permanently-null field is the silent-no-op hazard, not an instance of
   handling it.

   ⚠️ **AND THE OBVIOUS PRECEDENT POINTS THE OTHER WAY, SO THE ASYMMETRY IS WRITTEN OUT HERE
   RATHER THAN LEFT FOR REVIEW TO RE-LITIGATE.** `GAME_SCREEN_DESIGN.md` §7.2 wired `_persist()`'s
   **call sites** in from day one — but it gave its reason: retrofitting them means revisiting
   **every mutation path**, and a save wired into all but one is a corruption that surfaces only as
   a lost move. **Resume has no such argument.** It is one conditional in `build` plus one handler,
   in one file, addable in a single later edit. **The §7.2 reasoning does not transfer, and that is
   why the two are treated differently.**

---

## 11 — Build steps this design licenses

⛔ **AND NOTHING ELSE.** Each is its own reviewed commit, gated by Rohan on `flutter analyze` 0 and
a green `flutter test`.

| # | commit | contains |
|---|---|---|
| **S1** | the screen chooses | `_init()`, `_buckets`, the derived lists, seeding, re-validation, the leaf widgets, the layout and the banner comment, §2.2's error surface. **Play renders and is disabled.** Tests T1–T5, T8. |
| **S2** | the screen plays | `_onPlay`: the guards, `serve`, the solution seam, the push, §6.2's catch. Tests T6, T7, T9, T10. |
| **S3** | the product path opens | `main.dart`'s `home:` becomes the selection screen. One line, and the moment the shipped app first serves a puzzle. |

**S1/S2 splits at "you can choose" versus "you can start"** — the same reduction in review surface
`G3`/`G4` used, and it puts the async serve path in a diff with no derived-list noise in it.
⚠️ **S1 is not playable and its commit message must say so**, exactly as `G3`'s did.

⭐ **S3 IS DELIBERATELY ALONE.** It is a one-line change carrying the entire semantic weight of
"the app now has a product path to the pool", and it is what boundary #2's device verification is
performed against.

⛔ **NOT licensed by this design:** terminal navigation — ✅ **since landed by its own commit
(`c850ae5`), which is what this exclusion asked for** — the deletion of `main_g3_debug.dart`, the
settings port, the stats port, in-progress persistence and Resume, the ad seam and `BannerAdSlot`,
the rules and statistics screens, auth and `AuthGate`, analytics and `RouteAware`, and any change
to `PoolLoader`, `serve` or `availableBuckets`.

⚠️ **SET2 EDITED FILES THIS DESIGN'S §0 AND §11 EXCLUDE, AND THAT IS RECORDED HERE RATHER THAN LEFT
AS A CONTRADICTION.** The settings port sits on both out-lists, yet SET2 (`be491a5`) changed
`_onPlay` and this doc. **Its authority is `CLAUDE.md` and Rohan's sequencing, not this file** —
`CLAUDE.md` wins on conflict, as the header says. §5.3's own bullet anticipated SET2 by name, so the
tension was internal to this doc from the moment that bullet was written. ⛔ **The out-lists are NOT
retroactively amended:** they record what THIS design licensed, which is still true.

---

## 12 — Open, and what would settle each

1. ⛔ **ANDROID IS MEASURED-OWED** (§1.3). **Settled by:** running `main_measure.dart` on a real
   Android device. **Not blocking** — the iOS margins are large enough that no §1.1 closure flips
   under a 3–4× penalty — but it is a debt, and it is recorded in a committed file for exactly
   that reason.
2. ⚠️ **M5 AT 9×9-EASY IS UNMEASURED** (§1.3). **Settled by:** an `easy9` mode that takes a second
   sample. Nothing depends on it today.
3. ⚠️ **THE LOADER'S SHAPE IS FLAGGED FOR REVIEW** (§3). Decided as a `State` field, reversible
   locally, with the cost of the alternative stated.
4. ⏸ **WHAT PLAY'S DISABLED STATE LOOKS LIKE.** `ElevatedButton` with `onPressed: null` takes the
   theme's disabled treatment; whether that reads well against `AppTheme` is a build-time visual
   call, not a design one.
5. ⏸ **A THIRD GEOMETRY WOULD WANT A DIFFERENT SIZE-OPTION LAYOUT** (§5.1). Nothing plans one.
6. ⚠️ **THE `SeenStateStore` LIFECYCLE FLUSH IS UNBUILT** (§3.1), and whoever builds it inherits the
   Android mid-ad `paused` trap. **Settled by:** the persistence chunk.
7. ⏸ **SERVING ORDER IS GENERATION ORDER.** `STEP8_POOL_LOADER.md` records that the pool serves
   each tier in generation order and that whether it should feel shuffled is a **product** decision,
   not a mechanism change. **This design does not touch it** and nothing here should be read as
   having settled it.
8. ⏸ **ANALYTICS AND `RouteAware`** (§4.1). ⚠️ When they land, the structural reason Splendid needs
   `RouteAware` recurs: it logs itself because its selection screen is `AuthGate`'s child rather
   than a pushed route, so no `NavigatorObserver` sees it. Killer's will be `home:` — same shape,
   same problem, later.
9. ⏸ **LARGE TEXT SCALE**, inherited from `GAME_SCREEN_DESIGN.md` §10 item 6 and unresolved there
   too. This screen's labels are shorter and its layout is a scrollable-free `Column` with a
   `Spacer`, so the failure mode differs — **and neither has been evaluated on a device.**
10. ⛔ **SHOULD §2.1's NO-TIMEOUT DECISION BE REVISITED NOW THAT THE SAME AWAIT SITS ON THE PER-TAP
    PATH? MEASURED, NOT HYPOTHESISED.**

    **What was measured (SET2, `be491a5`):** with no mock store under `flutter_test`,
    `SharedPreferences.getInstance()` **NEITHER RESOLVES NOR THROWS.** `_onPlay` parks on
    `await GameSettingsStore().load()`, `_starting` stays true, and **Play never re-enables** — the
    bricked screen §2.3 calls "the single worst failure this path can produce". T7 came back with
    zero SnackBars, and with that assertion disabled, `play.onPressed == null`.

    ⚠️ **IT IS A MISSING-PLUGIN CONDITION AND IS NOT EVIDENCE OF A DEVICE DEFECT** — on a real build
    the plugin is registered. It establishes the SHAPE of the failure (non-throwing,
    never-completing), not its reachability. ⛔ **Do not restate it as "the app can hang."**

    ⛔ **THE EXPOSURE IS INHERITED, NOT INTRODUCED.** `_init` already awaits the same
    `getInstance()` through `PrefsSeenStateStore.load()`, and **§2.1 chose NO TIMEOUT** there
    because a wedged channel degrades to "the controls never arrive" — §4.2's state. SET2 extends
    that await to the per-tap path, where the degraded state is "Play never re-enables" instead, and
    §2.3's tolerance for that is the opposite. **The two tolerances disagree, and neither was
    written knowing about the other.** ⚠️ **AND §6.2 DOES NOT COVER IT** — a catch covers throws.

    ⛔ **THERE IS NOW A THIRD CALL SITE, AND IT DEGRADES DIFFERENTLY AGAIN.**
    `SettingsScreen.initState` (`ff8bf27`) awaits the same `GameSettingsStore().load()`, and its
    null guard renders a spinner until it resolves — so a wedged channel there is a **PERMANENT
    SPINNER**, a screen that never becomes usable at all. **Three sites AT THAT POINT, three degraded states:**
    mount → the controls never arrive (§4.2); tap → Play never re-enables (§2.3); settings →
    a spinner forever. ⚠️ **It is reachable only by the back gesture**, so unlike the tap it
    strands nothing the player cannot leave — which makes it the mildest of the three and not a
    new argument for a timeout, only a third tolerance the one design pass has to set.

    ⛔ **AND A FOURTH SITE ARRIVED THE SAME WAY — BUT THIS ONE TOOK THE BOUNDED OPTION.**
    `restoreAppearance` (`6f8a600`) awaits the same `GameSettingsStore().load()` before `runApp`,
    and it is the ONE site that could not defer the decision: an unbounded await there is the
    black-screen-before-first-frame hazard, so *"document the hazard instead of fixing it"* was
    never available to it. It is wrapped in `.timeout(kAppearanceRestoreTimeout)` inside a bare
    `catch`, and its degraded state is **the only one of the four that RESOLVES** — both notifiers
    keep their declaration seeds and the app opens light with no wallpaper.

    ⚠️ **SO THE OPTION BELOW IS NO LONGER HYPOTHETICAL — IT IS SHIPPED, AT ONE SITE, AND THE OTHER
    THREE ARE UNCHANGED.** ⛔ **That does NOT settle §2.1:** a forced decision at the one site that
    cannot degrade gracefully is not a ruling for the three that can. **But the design pass now
    inherits a precedent rather than a blank page, and owes an answer to whether it is the pattern
    or the exception.** ⭐ **AND IT CONFIRMS THIS ITEM'S OWN DIAGNOSIS** — the fourth arrived
    exactly as predicted, one site at a time, unaware of the others.

    ⛔ **AND A FIFTH SITE ARRIVED WITH THE STATS RUNG — THE FIRST WHOSE DEGRADED STATE IS ON THE
    WIN PATH.** ST2 (`98bd3ea`) made `GameScreen._checkWin` `async` and await
    `StatsStore.recordGameCompleted`, which reaches the same `getInstance()`. **The completion
    dialog is now DOWNSTREAM of it:** before ST2 a win raised its dialog synchronously; now a
    channel that never resolves means **the player wins and no dialog appears.** ⛔ **ST2 took no
    `.timeout`, deliberately** — this item owns that decision, and taking it at one site is the
    fragmentation the item exists to stop.

    ⚠️ **OBSERVED, NOT HYPOTHESISED — AND STILL NOT A DEVICE CLAIM.** Five existing win tests went
    red on exactly this: the `G4` group carries no mock store, so the write never resolved and no
    dialog appeared. **That is the missing-plugin condition this item already describes**; it
    establishes the SHAPE on the win path, not its reachability on a device.

    ⚠️ **AND IT COST A BAR.** C8's audio-dead test asserted the win COMPLETING as its proof that
    audio could not break the win path; it went red for a reason with nothing to do with audio and
    was re-isolated. It **can no longer catch an `await` on `_playApplause()`**, because that stall
    and this one park the same method identically. `docs/stats_checkwin_async_result.md` scores C8
    FALSIFIED AS WRITTEN, with the property itself preserved.

    **The option, and its cost:** a bounded `load()` falling back to `GameSettings()` defaults — the
    defaults are a perfectly good game, so the fallback itself is cheap. ⛔ **It CONTRADICTS §2.1**
    and is a second design decision rather than a threading concern, which is why SET2 documented
    the hazard instead of fixing it.

    **Settled by:** a design pass deciding for ALL FIVE call sites at once — mount, tap, the
    settings screen, the pre-`runApp` restore and **the win path** — since splitting them is what
    produced the disagreement in the first place, and the third, fourth and fifth all arrived the
    same way: one site at a time, each unaware of the others. ⚠️ **THIS READ "ALL FOUR" UNTIL THE
    STATS RUNG**; the fifth is the win path, and a pass that decided only the original four would
    now miss it.

    ⏸ **THE TRIGGER THAT MAKES IT AMIT'S:** a real device ever exhibiting the hang. The question
    then stops being "should we harden" and becomes "is app-kill recovery on a wedged channel an
    acceptable never-observed edge" — a product risk-tolerance call. ⛔ **It is NOT an open Amit
    item today**; asking him to set a tolerance for a condition no evidence says can occur
    manufactures a decision from nothing.
