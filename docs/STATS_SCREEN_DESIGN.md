# STATS_SCREEN_DESIGN.md — the stats port

**The paper design for the rung that records what the player has done and shows it back: what the
store holds and how it is keyed, where the tier rows come from, how the surface is reached, and
the two envelope fields the best-time gate cannot work without.** Written before any stats code,
and what that code is grounded against. If the implementation diverges from this doc, one of them
is wrong — reconcile before committing.

Read alongside `CLAUDE.md` (the invariants, the stats model, the git and device discipline —
**it wins on any conflict**), `docs/GAME_SCREEN_DESIGN.md` (§10 item 5, the open item this rung
fills, and §4.3's mistake/conflict split), `docs/AVAILABLE_BUCKETS_DESIGN.md` (§8, the no-drift
rule §2 turns on), `docs/SELECTION_SCREEN_DESIGN.md` (§3's one-loader decision and §5.1's
ordering rules, both restated here rather than re-invented), and `docs/TRANSFER_MANIFEST.md`
(the copy-adapt mechanisms).

⚠️ **THIS IS A DESIGN DOC, NOT A SCORED PREDICTION.** Like `CAGE_BOARD_DESIGN.md`,
`GAME_SCREEN_DESIGN.md` and `SELECTION_SCREEN_DESIGN.md`, it specifies build work rather than a
measurement. **The falsifiable bars for this rung live in two separate prediction docs** — the
best-time arithmetic and the `_checkWin` async conversion — which are locked blind before ST2.

⭐ **THE PORT SOURCE IS SPLENDID'S `stats_repository.dart` AND `stats_screen.dart`, plus the
call sites in its `main.dart`** — `_onDigit`'s first-digit gate, `_checkWin`, `_onResetGame` and
`_restoreFromSnapshot` — all read in full during recon at `e73e5c3`. ⛔ **Cited BY SYMBOL ONLY.**
`SELECTION_SCREEN_DESIGN.md` took a bounded exception to `CLAUDE.md`'s no-line-numbers rule for
pinned Splendid citations; **this doc does not need it and does not take it.**

---

## 0 — Scope

**In:** the ported rules and the one stale `CLAUDE.md` clause they correct; the store's shape,
key and API, including the one departure from the port source's API; the derived tier rows and
how the loader reaches the screen; the entry point and the comment it narrows; the two
`SavedGame` fields the best-time gate requires, the honest restore that comes with them, and the
version-gate change they force; verify-by-absence; the test plan; the commit sequence.

⛔ **Out, deliberately, and each is out for a stated reason:**

- **The best-time arithmetic itself** — what competes, when a best is stored, how replay
  suppresses it. That is prediction doc 1, whose bars are locked before ST2.
- **The `_checkWin` async conversion** — prediction doc 2. It re-opens a guard that
  `game_screen.dart` currently defends in its own comment, so it gets pre-registered bars rather
  than a design paragraph.
- **The table's presentation.** Splendid's `_GridSection` / `_TableHeader` / `_HeaderCell` /
  `_TableRow` come over copy-clean. Nothing about them is a decision.
- **`clearAll` and account deletion** — no caller exists. It lands with auth (decision 6).
- **The rules screen**, which this rung does not bring.
- **Analytics and the ad seam.** Splendid's `_checkWin` interleaves both; the port is a filter.

**Nothing here licenses building any of those.**

---

## 1 — What this rung is: a faithful port, and what that costs

**Match Splendid exactly; adapt only where Killer's types force it; decide every forced
adaptation in advance rather than at build time.** That rule is what the whole doc is organised
around, and the places it bends are named individually below rather than left to the diff.

**The ported rules, stated once so no later section has to restate them:**

- **Every completion competes for a best time, hinted or not.** ONE best time, no asterisk, no
  hint-free record.
- **A loss writes nothing.** Losing and abandoning are captured implicitly: `gamesStarted`
  increments, `gamesCompleted` does not, so success falls.
- **A replay is the only suppressor.** It records the completion and can never set the record.

⚠️ **THIS FALSIFIES ONE CLAUSE OF `CLAUDE.md`'s STATS MODEL, AND EXACTLY ONE.** That section
reads *"Helper-assisted games (combination helper) COUNT toward best time … Only explicit HINTS
disqualify a record."* ⛔ **Only the second clause is corrected**, in this rung's paired
`docs(claude):` commit. **The helper clause is INERT, NOT STALE** — the combination helper is
unbuilt and out of v1 — and correcting it would be an overreach that claims a decision nobody
made. ⭐ The hints clause predates Amit's request, which Splendid's shipped code already
reflects in `recordGameCompleted`'s own comment; **this rung follows the code, not the stale
line.**

⚠️ **SPLENDID SHIPS ZERO TESTS FOR STATS.** Its `app/test/` holds no reference to
`StatsRepository` or `StatsRecord` — the directory contains only its persisted-state, pool and
widget tests. ⛔ **The entire test surface here is WRITE-FRESH**, and it is the one part of this
rung with nothing to copy. Stated up front because "faithful port" otherwise implies the tests
come too.

---

## 2 — The store

### 2.1 The record

`StatsRecord` ports copy-clean: `gamesStarted`, `gamesCompleted`, a **nullable** `bestTimeSecs`
(null = no completion recorded yet), compact `{s, c, b}` JSON keys with `b` omitted when null, a
`copyWith` carrying an explicit `clearBestTime` flag so null stays expressible, and a derived
`successPercent` that is **null rather than zero** when `gamesStarted == 0`.

⚠️ **`bestTimeSecs` IS TRUNCATED SECONDS** (`elapsed.inSeconds`), so a 59.9 s solve stores 59.
Ported as-is; stated here so it is not "improved" into rounding later, which would make every
stored time incomparable with every future one.

### 2.2 The key, and the discipline that outlives it

**`killer_stats_{gridSize}_{difficultyName}` — DEVICE-GLOBAL. No uid segment, no guest
sentinel.**

Splendid namespaces by uid (`sudoku_stats_{uid}_{size}_{tier}`) because stats there are
account-owned. **Killer has no auth**, so there is no uid to scope by, and `SavedGameStore`
already set this precedent explicitly: its own header records that Splendid draws the line at
*"stats and active-game are per-uid; settings, pool and ad-frequency are device-global"*, and
that Killer's saved game is device-global for want of a uid. **This key follows it.**

⛔ **EVERY READ AND WRITE ROUTES THROUGH ONE `_key` FUNCTION, EVEN THOUGH THERE IS NO NAMESPACE
TO MISS TODAY.** Splendid's reason is that no path can then drift out of the namespace; Killer's
reason is forward-looking and just as real — **it is what makes the later `clearAll` and the
later uid migration one-site edits instead of a sweep.** A store that inlines its key strings is
a store that has to be re-read when auth lands.

⏸ **AT AUTH, THIS MIGRATES OR IS DISCARDED**, per Splendid's own comment that pre-namespacing
keys were deliberately not migrated because pre-launch data is throwaway. **Not built toward,
recorded so the decision is not re-derived.**

### 2.3 The shape — STATIC, matching `SavedGameStore`

**A static store, not an instance.** Splendid's is `const StatsRepository(this.uid)` — an
instance, construct-and-discard — and the constructor argument is the uid. **With no uid there
is nothing to construct WITH**, so an instance would be ceremony around nothing, which is
precisely the reasoning `SavedGameStore`'s header already committed to for the same condition.

⏸ **AT AUTH IT BECOMES A uid-CARRYING INSTANCE, matching Splendid.** Recorded so the static
shape is read as a consequence of having no auth rather than as a preference that would have to
be re-argued.

### 2.4 The decode posture — corrupt yields a ZERO RECORD, and nothing is removed

**A corrupt or absent stored value decodes to `StatsRecord(gamesStarted: 0, gamesCompleted: 0)`.
The key is NOT removed.** Splendid's posture, ported.

⛔ **THIS DIVERGES FROM `SavedGameStore`'s CORRUPT→CLEAR, AND THE DIVERGENCE IS DELIBERATE
RATHER THAN AN INCONSISTENCY.** The two failures differ in kind:

- **A corrupt saved game is UNUSABLE and re-fails on every launch forever**, so `SavedGameStore`
  clears it — there is nothing recoverable in it and leaving it costs a permanent failure.
- **A corrupt stats record is a COUNTER, and the next write overwrites the key anyway.** Reading
  it as zero costs the player some history; removing it costs the same history plus a write.

**Stated explicitly because a reader comparing the two stores side by side would otherwise read
this as one of them being wrong.**

### 2.5 The API — the ONE departure from the port source

⭐ **`getStatsForAll()` DOES NOT SURVIVE, AND ITS ABSENCE IS THE POINT.** Splendid's repository
hardcodes its enumeration internally — five tiers for 9×9, four for 6×6, written as two `const`
lists inside the method. **Killer derives its rows from `PoolLoader.availableBuckets()` (§3), so
the enumeration lives in the CALLER and the store ships only the primitive:**

**`read(int gridSize, Difficulty difficulty) → Future<StatsRecord>`**, looped by the screen.

⛔ **AND NOT A `readAll(Map<GridConfig, Set<Difficulty>>)` CONVENIENCE.** That would put the
caller's enumeration straight back inside the store in a second shape — half of what deriving
the rows moved out — and `read` is the primitive that such a convenience, and the future
`clearAll`, would both compose from anyway.

⛔ **WHY DERIVED AND NOT HARDCODED, recorded because it is a deliberate departure from a
faithful port:** `AVAILABLE_BUCKETS_DESIGN.md` §8's no-drift rule governs. A hardcoded tier list
in the stats screen would be **the second definition of what the pool holds, free to drift from
the pool** — which is the exact defect that rule exists to prevent, and which `SelectionScreen`
already avoids by deriving both of its lists. **Killer's no-drift rule outranks fidelity to
Splendid here, and this is the only place in the rung where it does.**

**Writes** port unchanged in name and signature:
`recordGameStarted(gridSize, difficulty)` and
`recordGameCompleted(gridSize, difficulty, elapsed, {bool eligibleForBestTime = true}) →
Future<bool>`, the latter returning whether **this** completion set a new best.

⭐ **THE isNewBest-COMPUTED-WHERE-WRITTEN PROPERTY PORTS WITH IT, AND IT IS LOAD-BEARING.**
Splendid computes the return in the same expression that decides the stored value, so a caller's
"New best time!" label **cannot disagree with what was actually stored.** Prediction doc 1 bars
it, including by absence: there must be no second best-time comparison anywhere in `app/lib`.

---

## 3 — The screen, and how the loader reaches it

### 3.1 The shape — the screen takes a `PoolLoader` and owns its own future

**`StatisticsScreen` receives a `PoolLoader`, calls `availableBuckets()` itself, and holds the
result as a `late final` future consumed by a `FutureBuilder`** — which is Splendid's own shape
for this screen, where `initState` captures `_statsFuture` and `build` is a `FutureBuilder` over
it. The future is a composition: resolve the buckets, then `read` one record per
`(config.size, tier)`.

**Two alternatives were available and both are recorded so neither is re-proposed:**

- ⛔ **Threading `SelectionScreen`'s already-resolved `_buckets` Map.** It is null until `_init`
  lands, so the stats action would have to be **gated on `_buckets != null`** — departing from
  the gear's documented *"UNGATED BY `_buckets`, UNLIKE PLAY"* precedent, and adding a null
  branch to buy nothing.
- ⛔ **A screen-owned loader.** Contradicts `SELECTION_SCREEN_DESIGN.md` §3's one-loader
  decision outright.

⭐ **THE COST IS MEASURED, NOT ASSUMED.** `SELECTION_SCREEN_DESIGN.md` §1's M2 puts
`availableBuckets()` at **0.9 ms opening ZERO packs** — it reads the manifest the loader has
already parsed and memoised — so a second call on a loader that has been alive since mount is
free, and the screen stays ungated. ⚠️ **ANDROID IS MEASURED-OWED**, inherited unchanged from
that design's §1.3.

### 3.2 Ordering — restated, never re-invented

**Geometries ascending on `size`; tiers on `Difficulty.index`.** These are `SELECTION_SCREEN_
DESIGN.md` §5.1's rules verbatim.

⛔ **RESTATED HERE ON PURPOSE: TWO SCREENS NOW DERIVE LISTS FROM ONE MAP, AND A SECOND ORDERING
RULE WOULD BE THE DRIFT** the derivation exists to prevent. `Set<Difficulty>` is unordered
because the manifest's entry order is a build artifact, and `tier_table.dart` documents the
enum's ordinal as meaningful (easiest → hardest) — so the sort is the caller's job at both call
sites, by the same rule.

⚠️ **READING `config.size` TO BUILD A KEY IS NOT THE `int` GRID SIZE `SELECTION_SCREEN_DESIGN.md`
§4.1 FORBIDS.** That rule bans **constructing geometry** from an int — the
`size == 9 ? classic9() : six()` shape — because invariant #4 exists to keep geometry arithmetic
out of widget code. Reading a resolved `GridConfig`'s own `size` for a string key constructs
nothing. **Stated so it is not "corrected" into something worse later.**

### 3.3 Presentation — copy-clean

`_GridSection`, `_TableHeader`, `_HeaderCell` and `_TableRow` port unchanged in structure:
columns **Difficulty | Played | Success | Best Time**, `—` in every cell with no data, rows with
no activity in `cs.outline`, and a non-null best time in `cs.primary` semibold.

The screen wraps in `AppBackground` with an explicit `systemOverlayStyle` derived through
`appOverlayStyle(darkBackground: darkBackgroundFor(...))` — the treatment Splendid's stats screen
already carries **and** the obligation `SELECTION_SCREEN_DESIGN.md` §7 records for an AppBar-less
or transparent-AppBar screen in this repo.

⚠️ **WHAT DERIVED ROWS CHANGE THAT SPLENDID'S HARDCODED ONES DID NOT: Beginner and Expert NEVER
RENDER.** The pool lists no packs for either on either geometry, so neither is a key in the Map,
so neither becomes a row. **That is the correct behaviour and it is also a real difference from
the port source's output**, which always drew nine rows.

⏸ **AND ONE CASE IT CREATES, UNREACHABLE TODAY AND RECORDED SO IT IS NOT A DISCOVERY LATER:** a
record whose tier the pool no longer carries would be **invisible but not deleted**. It cannot
happen against the shipped six symmetric buckets — every served and every resumed tier is one of
them — but a future asymmetric or re-tiered pool would surface it.

---

## 4 — The entry point

**A second header action on `SelectionScreen`: `bar_chart_rounded`, placed BEFORE the gear**,
which is Splendid's own order (its header row runs Rules, Statistics, Settings).

**The vocabulary is matched field for field to the gear already there** — `cs.onSurfaceVariant`,
`iconSize: 24`, `EdgeInsets.zero`, a 40×40 `BoxConstraints`, a tooltip, and `Navigator.push` with
`RouteSettings(name: 'statistics')`. That gear in turn matches `game_screen.dart`'s pause button,
so this is the third member of one vocabulary rather than a new one.

**Ungated by `_buckets` and ungated by `_starting`**, matching the gear, which §3.1's shape is
what makes possible.

⚠️ **THE WORDMARK'S `Expanded` + `FittedBox` NOW SHARES ITS ROW WITH A SECOND ACTION.** The
`FittedBox`'s stated job is scaling a long wordmark down on a narrow phone, which is the
mechanism that absorbs the lost width — ⛔ **but that is REASONING, and the check is owed on a
device.** It is recorded here as owed rather than asserted, and it is not a gate on the commit.

⛔ **THE HEADER COMMENT IS NARROWED IN THE SAME DIFF, NEVER DELETED.** It currently reads that
*"Rules and Statistics do not exist here"*, and this rung falsifies **half** of it: Statistics
now exists, **Rules still does not.** ⛔ **Keep the Rules half.** Deleting the whole comment
would discard a live constraint to fix a stale one — the failure mode `CLAUDE.md` names as its
widest surface, arriving here in miniature.

⛔ **RULES DOES NOT ARRIVE WITH THIS RUNG**, and nothing here licenses it.

---

## 5 — The envelope: two fields, and the version gate they force

**`SavedGame` gains `isReplay` and `gameStarted`. This is ITS OWN REVIEWED COMMIT, before ST2.**

### 5.1 `isReplay` — the gap Splendid closed at its v4

**Without it, the resumed-replay hole reopens in Killer:** lose → "Play this again" → enter a few
digits (which writes a save) → background → Resume → win. That completion would be scored as a
fresh game and **could take a best time on a board the player has already seen.**

⭐ **`_isReplay` THEREFORE HAS TWO LEGITIMATE WRITE SITES, NOT ONE — MATCHING SPLENDID, WHOSE OWN
FIELD COMMENT NAMES THE SECOND AS SUCH.** The reset path sets it; the restore path restores it.
**A design that says "one assignment site" is describing Splendid before its v4** and would ship
the hole.

⛔ **`_onPlayAgain`'s COMMENT SAYING `_isReplay` IS NOT PORTED IS FALSIFIED BY THIS RUNG AND IS
CORRECTED IN THE SAME DIFF.** Its stated ground — *"Killer has no stats to bar it from"* — was
true when written and is what this rung removes.

### 5.2 `gameStarted` — restored honestly, and what that gives up

**`_restoreFromSnapshot`'s forced `_gameStarted = true` becomes `snap.gameStarted`.**

**Without it, a completion can be recorded with no start:** open a puzzle → enter only pencil
marks → background. `_persist` is **not** gated on `_gameStarted` — the persistence rung's L2 bar
was falsified precisely on this point, *a note saves* — so a save exists with no digit ever
placed. On Resume the forced `true` means the first-digit gate never fires, so the game completes
having never been counted as started. **`gamesCompleted` then exceeds `gamesStarted`**, and the
table renders it visibly: `successPercent` above 100, or in the single-game case a row showing
**"—" for Played beside a real Best Time**.

⛔ **THE FORCED LINE HAD A REAL REASON AND IS NOT BEING DISCARDED CARELESSLY.** It exists so the
lifecycle handler's `_gameStarted` gate keeps autosaving a resumed game. Dropping it means **a
game backgrounded before its first digit now resumes with `gameStarted` false.**

⚠️ **MEASURE, DO NOT ASSUME.** Because `_persist` is not gated on `_gameStarted`, a subsequent
mutation *should* still autosave — but that is reasoning about the same field whose behaviour
this change alters. **A test resumes a notes-only save and asserts that a subsequent mutation
still writes.** ⛔ **If it does not, STOP AND REPORT BEFORE ST2** rather than working around it.

⛔ **REJECTED, RECORDED: moving the started-write off the first-digit gate.** That gate arms
`_gameStarted`, keys the autosave, and is Splendid's own started-stat site; relocating the write
means re-reasoning all of it to avoid adding one persisted bool.

### 5.3 The version gate — a THIRD change to `saved_game.dart`, and it was not free

⛔ **READ BEFORE WRITING THIS SECTION, AND IT CHANGED THE PLAN: THE ENVELOPE'S VERSION CHECK IS
STRICT EQUALITY.** `_decode` reads `v` and throws `FormatException` unless it equals
`schemaVersion`. **So bumping the version to 2 rejects every v1 save before a single field is
decoded** — `fromJson` catches, returns null, and `SavedGameStore.load()` then **removes the
key.** The tolerant defaults would be unreachable and old saves would be silently deleted, which
is the outcome the migration ruling exists to prevent.

**The bump therefore carries three changes, not two: the two fields, plus a relaxation of the
gate to accept KNOWN-OLDER versions while still rejecting unknown and newer ones.**

**The resulting decode:**

| stored `v` | `isReplay` / `gameStarted` | on absence |
|---|---|---|
| **1** (pre-rung) | not expected | **defaults: `false` / `true`** |
| **2** (this bump) | **required**, decoded through the throwing `_requireBool` | **throws** |
| anything else | — | **throws**, as today |

⭐ **THE DEFAULTS ARE THE HONEST RECONSTRUCTION OF WHAT AN OLD SAVE ALREADY MEANT, WHICH IS WHY
THIS IS NOT A GUESS.** A pre-rung save was not a replay — no replay could be flagged — and
`gameStarted: true` **is** today's forced-restore behaviour, so a v1 save decoded this way
resumes exactly as it does now. **Rejecting old saves would discard a live in-progress board to
avoid writing two values that are already correct.**

⚠️ **THE RELAXATION NARROWS THIS FILE'S OWN "TWO GATES, EACH FAILING LOUDLY" NOTE, AND THAT IS
DELIBERATE.** It still fails loudly on an unknown version, on a NEWER version (an app reading a
save from a future build), and on a v2 save that has lost a field. **What it stops doing is
failing on a version it knows how to read.** ⛔ Do not read this as licence to soften the
envelope's other throws; the inner engine boundary is untouched.

⭐ **AND THIS IS WHY THE DISCRIMINATING TEST IS TWO CASES, NOT ONE.** A **v1** envelope with both
keys absent must decode to `(false, true)` **without throwing** — that is the tolerant path, and
"new saves round-trip" would never exercise it. A **v2** envelope missing either key must still
**throw** — that is what keeps a corrupt new save loud. **Either case alone proves the wrong
half.**

---

## 6 — Verify by absence

Each line is greppable against the built rung:

- **No hardcoded tier list of any name** in the stats screen — no `_difficulties9x9` /
  `_difficulties6x6` analogue, and no literal `Difficulty.beginner … expert` sequence.
- **No `getStatsForAll`** — the enumeration is the caller's (§2.5).
- **No `readAll`** or other Map-taking store method.
- **No second best-time comparison anywhere in `app/lib`** — the `<` against a stored best exists
  once, where the value is written.
- **No uid segment and no guest sentinel** in the key; **no `firebase_auth` import**.
- **No read of `_hintsRemaining` or `hintBudget` on the stats write path** — every completion
  competes (§1).
- **No stats write in `_stopClock`** — its own comment forbids exactly this by name, because it
  would fire on every pause, silently.
- **No stats write in `_checkLoss`.**
- **No second `PoolLoader` construction** — the screen receives one (§3.1).
- **No `readManifest` call in the screen layer** — the loader owns the only parser.

---

## 7 — Test plan

**`flutter test` throughout.** ⚠️ **Nothing is inherited: the port source has no stats tests
(§1).**

**Store.** Prediction doc 1's bars, as unit tests over `SharedPreferences.setMockInitialValues`
— the idiom the persistence and settings suites already use, which gives a test full control of
the stored bytes with no injection seam.

**Screen.** Rows derive from a fake manifest rather than the bundle; ordering by geometry and by
`Difficulty.index`; the shipped six buckets produce **no Beginner and no Expert row**; a zero
record renders `—` in every data cell; a stored best time renders.

**Entry point.** The push happens and the route is named `'statistics'`; the action is enabled
**before** the pool has answered.

**Envelope.** Both new fields round-trip at v2; **the two discriminating cases of §5.3**; and the
resume-autosave test of §5.2.

⛔ **A REAL-BUNDLE TEST IS NOT ADDED HERE.** `app/test/pool/available_buckets_bundle_test.dart`
already pins the shipped manifest to six buckets and asserts `beginner` / `expert` are absent on
both geometries. **Re-asserting that through the stats layer would be a second, weaker copy of a
claim the pool tests own.**

---

## 8 — Build steps this design licenses

⛔ **AND NOTHING ELSE.** Each is its own reviewed commit, gated by Rohan on `flutter analyze` 0
and a green suite. ⛔ **ST2 MAY NOT START BEFORE BOTH PREDICTION DOCS ARE COMMITTED.**

| # | commit | contains | depends on |
|---|---|---|---|
| **P1 / P2** | the two prediction docs | doc 1 (best-time arithmetic) and doc 2 (`_checkWin` async), locked blind | this doc |
| **ENV** | the envelope bump | `isReplay` + `gameStarted` on `SavedGame`, the §5.3 version-gate relaxation, honest restore, the §5.2 resume-autosave test and §5.3's two discriminating cases | — |
| **ST1** | the store | `StatsRecord`, the static store, `_key`, `read`, both writes. **No callers.** | ENV (not strictly, but it keeps the envelope out of ST2's diff) |
| **ST2** | the write | `recordGameStarted` at the existing first-digit gate; `recordGameCompleted` in `_checkWin` under doc 2's conversion; `_isReplay` reintroduced with both write sites. ⛔ `_checkLoss` and `_stopClock` untouched. | P1, P2, ENV, ST1 |
| **ST3** | ⛔ **SUPERSEDED — ABSORBED INTO ST2** | `_isNewBestTime` and the dialog's line shipped WITH the write. A field ST2 assigns and only a later commit reads is never read, which `unused_field` reports as a warning — MEASURED with a throwaway probe, not assumed, and `// ignore:` was declined. See `docs/stats_checkwin_async_result.md` §5. | — |
| **ST4** | the screen | `StatisticsScreen` and its leaf widgets. **No entry point yet.** | ST1 |
| **ST5** | the entry point | the second header action, and the §4 comment narrowing **in the same diff** | ST4 |
| **ST-docs** | paired reconcile | `CLAUDE.md`: the §1 hints-clause correction (that clause only), the persistence-rung block's owed stats-store item, `GAME_SCREEN_DESIGN.md` §10 item 5, and the comments this rung falsifies | all |

⚠️ **ST1 SHIPS A STORE NOTHING CALLS, AND ITS COMMIT MESSAGE MUST SAY SO** — the same discipline
`G3`'s *"playable but not winnable"* and `S1`'s *"not playable"* messages carried.

---

## 9 — Open, and what would settle each

1. ⛔ **ANDROID IS MEASURED-OWED** (§3.1), inherited from `SELECTION_SCREEN_DESIGN.md` §1.3.
   **Settled by:** running the measurement harness on a real Android device. Not blocking.
2. ⏸ **THE NARROW-PHONE WORDMARK CHECK IS UNRUN** (§4). **Settled by:** an on-device pass at the
   smallest supported width, alongside the other on-device items this project already owes.
3. ⏸ **`clearAll` LANDS WITH AUTH** (§0), and when it does it iterates `Difficulty.values` for
   both geometries — **never a derived list.** Splendid's reason ports intact: removing a key
   that was never written is a harmless no-op, and the enumeration cannot drift if a tier is
   ever added to a geometry.
4. ⏸ **THE STORE BECOMES A uid-CARRYING INSTANCE AT AUTH** (§2.3), and the key migrates or is
   discarded (§2.2).
5. ⏸ **A FUTURE ASYMMETRIC POOL WOULD SURFACE ORPHANED RECORDS** (§3.3). Nothing plans one.
6. ⛔ **RULES IS STILL ABSENT** (§4), and this rung does not bring it.
