# auth_scope_seam_prediction.md — the uid scope seam (A5), LOCKED BLIND

**Pre-registered bars for what must remain true when `StatsStore` and `SavedGameStore` stop
being device-global and start being uid-scoped.**
Locked blind at HEAD `ab090be`: both stores are still `static` with no uid, no screen carries a
scope parameter, `currentUserScope()` has zero call sites, and not one line of the conversion
has been written at the time this is committed.

Read alongside `CLAUDE.md` (the discipline — **it wins on any conflict**),
`docs/SELECTION_SCREEN_DESIGN.md` (§12 item 10, the `SharedPreferences.getInstance()` hang),
and `docs/STATS_SCREEN_DESIGN.md` (§2, the store's shape and its stated "⏸ at auth it becomes a
uid-carrying instance").

⚠️ **THIS IS A SCORED PREDICTION, NOT A DESIGN.** Same behavioural genre as
`docs/lifecycle_observer_prediction.md` and `docs/stats_checkwin_async_prediction.md`.

⛔ **THE BARS ARE SCORED AS WRITTEN AND ARE NEVER MOVED.** A bar that needs its own test edited
to pass is **FALSIFIED, not repaired.**

---

## 0 — What is being changed, and why the risk is not where it looks

The mechanical part: two stores gain a uid.

| store | today | after |
|---|---|---|
| `StatsStore` | `killer_stats_{gridSize}_{tier}`, static | `killer_stats_{uid}_{gridSize}_{tier}`, instance |
| `SavedGameStore` | `killer_active_game`, static | `killer_active_game_{uid}`, instance |

Both mirror Splendid (`sudoku_stats_{uid}_{size}_{tier}`, `sudoku_active_game_{uid}`).
`PrefsSeenStateStore` and `GameSettingsStore` stay **device-global** and are untouched (F2:
seen-state is a serve-history cache, the analogue of Splendid's device-global `PuzzlePool`).

⛔ **THE KEY CHANGE IS NOT THE RISK, AND THIS DOCUMENT DELIBERATELY DOES NOT BAR IT.** String
interpolation into a key is mechanical, and a one-line test confirms each key. Barring it would
inflate the scoreboard with a certainty.

⭐ **THE RISK IS THAT `currentUserScope()` THROWS WITHOUT A FIREBASE APP, AND 162 TESTS NEVER
EXPECTED TO NEED ONE.** `FirebaseAuth.instance` is unreachable under `flutter_test`. Every test
that mounts a store-touching screen would resolve a scope through it and die at mount, in files
whose subject is boards, dialogs, timers and persistence — not auth. **The seam exists to stop
that, and these bars are about the seam, not the keys.**

**THE SHAPE, settled before this doc:** an **optional-nullable** parameter
(`String? userScope`) plus `String get _scope => widget.userScope ?? currentUserScope();`,
extending `StatisticsScreen`'s existing `loader:` injection idiom rather than inventing one.
A **required** parameter was rejected: it would force edits at construction sites that never
mount and never resolve a scope (see P2).

---

## 1 — What is under test, measured rather than estimated

**Production: 8 call sites across 3 screens.**

| file | sites |
|---|---|
| `game_screen.dart` | 5 — `SavedGameStore.clear` x2, `.save`, `StatsStore.recordGameStarted`, `.recordGameCompleted` |
| `selection_screen.dart` | 2 — `SavedGameStore.load`, `.clear` |
| `statistics_screen.dart` | 1 — `StatsStore.read` |

**Tests: 162 tests across the FIVE files that exercise the stores, reached through only 7
construction sites. A sixth file is touched by the change without contributing to that 162** —
`game_settings_store_test.dart`, which constructs a screen and never pumps it (P2).

| site | tests behind it |
|---|---|
| `game_screen_test.dart` `host()`, `hostDisplay()`, and the mistake/hint host | 92 |
| `selection_screen_test.dart` mount helper | 34 |
| `statistics_screen_test.dart` mount helper | 8 |
| `stats_store_test.dart` direct store construction | 16 |
| `saved_game_store_test.dart` direct store construction | 12 |
| `game_settings_store_test.dart` — **constructed, never pumped** | (see P2) |

Baseline at lock: **356 passing, 1 skipped**; `flutter analyze` 0.

---

## 2 — The bars

### P1 — the seam holds with zero test-body edits

**SIX files are touched by this change; FIVE of them exercise the stores and hold the 162 tests.
The sixth, `game_settings_store_test.dart`, holds none of that 162 — its tests are not counted
here — and is untouched by A5 (P2).**

Every one of the 162 tests in those five files passes after A5, and `game_settings_store_test
.dart` passes unedited, with edits confined to the 5 mount helpers, the 2 direct-store
construction sites, and the store classes themselves.
**No test body changes.** *Falsified if any assertion, pump sequence or expectation is edited to
accommodate the seam.*

⛔ **ANTI-GAMING — "zero test-body edits" IS NOT SATISFIABLE BY A PERMISSIVE DEFAULT.** Each of
the 5 mount helpers must pass an **EXPLICIT** scope. A helper that compiles green because it
fell through to `currentUserScope()`'s default, or to a stubbed/guest value, **FALSIFIES P1 —
even with zero assertion edits.** Green-because-nothing-was-exercised is the failure this bar
exists to catch, not a pass. **With P6** (the throw is at mount, and the suite fails loudly
rather than silently writing to a guest-scoped key) this closes the "passes while exercising
nothing" hole from both sides: P6 says an unscoped mount must fail, P1 says a scoped mount must
be scoped on purpose.

### P2 — the never-pumped site needs no edit

`game_settings_store_test.dart`'s `GameScreen` construction compiles and passes **untouched**.
It is explicitly constructed and never pumped — its own comment says *"A `GameScreen` object is
just its fields until it is mounted; nothing here runs `initState`"* — so it reaches no store and
resolves no scope. *Falsified if it requires any change.*

⚠️ **THIS BAR IS THE OPTIONAL-VS-REQUIRED DECISION, EXPRESSED AS A TEST.** Under a required
parameter it fails by construction. If it fails, the shape was wrong, not the test.

### P3 — zero unmocked reaches of `currentUserScope()`

After A5, every mounted screen in the suite receives an explicit scope; no test resolves a scope
through `FirebaseAuth`. *Falsified by any test that mounts a store-touching screen without
passing one.*

### P4 — the default path is a KNOWN, STATED coverage gap

The `userScope == null` branch — the production path, where the scope resolves through
`currentUserScope()` — is exercised by **no test**, and cannot be without a fake Firebase app.
It is recorded as an **inspection-only** claim in the result document. *Falsified if A5 ships
claiming that branch is covered.*

⚠️ **A BAR ON HONESTY, NOT ON BEHAVIOUR.** It cannot be satisfied by writing more code, only by
stating the limit plainly. It is here because the seam's whole purpose is to keep production and
test on different paths, and a seam like that invites a green suite to be read as more than it
is.

### P5 — no fourth production site needs a scope

`restoreAppearance` (settings, device-global), the seen-state flush (device-global per F2),
`main()`, and every auth-layer file added in A1 to A4 are all unaffected. The scope is threaded
to exactly the 3 screens in §1 and nowhere else. *Falsified if a fourth production site needs
threading.*

### P6 — the failure mode is a LOUD throw at mount, not a silent guest-scoped write

⚠️ **THIS BAR IS PART DEMONSTRATED AND PART PREDICTED, AND THE TWO HALVES ARE SEPARATED HERE
RATHER THAN PRESENTED AS ONE CLEAN BLIND CALL.** A partly-observed bar is not falsifiable the
same way an unobserved one is, and scoring it as though it were would overstate the result.

**P6a — ALREADY DEMONSTRATED AT A4. NOT A BAR, AND IT EARNS NO CREDIT WHEN SCORED.**
`FirebaseAuth.instance` is unreachable under `flutter_test`. This is not predicted: `widget_test`
as shipped at `ab090be` records that `AuthStatus.signedIn` is structurally unreachable in the
suite *because* `_SignedInGate` reads `FirebaseAuth.instance.currentUser` on its first build and
throws with no Firebase app. The mechanism P6 depends on is observed fact as of A4.

**P6b — THE GENUINE PREDICTION.** Given that mechanism, a store-touching screen mounted with
**no** scope fails **at mount, inside `initState`'s async path, loudly** — not at construction,
and never by silently resolving to `kGuestScope` and writing a guest-scoped key.
*Falsified if it instead surfaces at construction; or if any test passes while silently writing
to a `guest`-scoped key; or if the failure is swallowed by an existing `catch` and the suite
stays green.*

⛔ **THE THIRD CLAUSE IS THE ONE THAT MATTERS AND THE ONE MOST LIKELY TO BREAK.** Both screens
already wrap their init in error handling — `SelectionScreen._init` catches into `_initError`
and renders a terminal surface. **If a missing scope is absorbed there and the suite stays
green, P6b is FALSIFIED even though nothing visibly failed**, because that is exactly the
silent-degradation case the bar exists to exclude.

---

## 3 — What is deliberately NOT barred

- **Key correctness.** Mechanical; see §0.
- **Migration.** F1 is settled: **discard/orphan**. Existing device-global keys are left in
  place, unread and unmigrated. No migration code is written, and **no delete-on-first-run is
  written either** — Killer's pre-launch data is device-testing-only, and Splendid records the
  same decision at both of its own stores.
- **Whether one uid's data is invisible to another.** That follows from the key and is covered
  by the same one-line key tests.
- **Anything about A6.** `StatsStore.clearAll` and account deletion are the next commit.

---

## 4 — How this is scored

A paired `docs/auth_scope_seam_result.md` scores each bar **as written above**, marking every
one HELD or FALSIFIED, with P6a recorded as demonstrated-not-scored. A falsified bar is reported
as falsified and the reason analysed; **it is never rewritten to match what happened**, and no
bar is added after the numbers are seen.

⚠️ **A GREEN SUITE IS NOT A PASS ON ITS OWN.** P1's anti-gaming clause and P4 both exist because
this particular change can go green while proving nothing, and the result document must speak to
that directly rather than reporting a test count.
