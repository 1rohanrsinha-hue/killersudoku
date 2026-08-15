# auth_scope_seam_result.md — scoring the uid scope seam (A5)

**Scores `docs/auth_scope_seam_prediction.md`, locked blind at `836be45`, against the
implementation at `656c83e`.**

⛔ **THE BARS ARE SCORED AS WRITTEN. NONE WAS MOVED, REWORDED OR RETIRED.** One is FALSIFIED and
is recorded as falsified.

Gates at scoring time: `flutter analyze` 0, `flutter test` **360 passing, 1 skipped** (the 356
baseline plus 4 new tests in `test/auth/user_scope_seam_test.dart`).

---

## 0 — Scoreboard

| bar | verdict |
|---|---|
| **P1** zero test-body edits | ⛔ **FALSIFIED** |
| **P2** the never-pumped site needs no edit | ✅ HELD |
| **P3** zero unmocked reaches of `currentUserScope()` | ✅ HELD |
| **P4** the default path is a stated coverage gap | ✅ HELD |
| **P5** no fourth production site | ✅ HELD |
| **P6a** `FirebaseAuth` unreachable under `flutter_test` | — **NOT A BAR, EARNS NO SCORE** (as locked) |
| **P6b** the failure is a loud throw at mount | ✅ HELD, and DEMONSTRATED rather than argued |

---

## 1 — THE REAL CONTENT OF THIS DOCUMENT: every measurement of the test surface was too small,
three times running

⛔ **THIS IS NOT AN ASIDE TO P1's FALSIFICATION. IT IS THE FINDING.** The seam design was right
from the start and never changed. What failed, repeatedly, was counting what the change would
touch — and each correction came from a scripted sweep, never from re-reading.

**STRIKE 1 — the PREDICTION under-counted test-body edits: 7 assumed passive, 34 real.**
§1 counted 7 construction sites and treated the remaining tests as passive spectators. In fact
**34 direct static store calls** (`SavedGameStore.load()`, `StatsStore.recordGameStarted(...)`,
and so on) sit in **screen-test bodies**, outside P1's permitted edit set, and every one breaks
at COMPILE time when the stores become instances. This is what falsifies P1, before a line of
implementation was written.

**STRIKE 2 — the IMPLEMENTATION under-counted mount sites: 5 inventoried, 8 live.**
The diff was presented claiming "all 5 mount helpers pass an explicit scope". There are **10
construction sites; 8 of them mount.** The three missed were `hostResuming` (the clock and
resume groups), the ST2 stats mount (E10/E11), and `widget_test`'s direct `SelectionScreen`
pump. They surfaced as 9 test failures on the first real gate run.

⚠️ **ONE ATTRIBUTION WORTH KEEPING STRAIGHT:** `widget_test`'s pump was CORRECT when A4 wrote
it. `SelectionScreen` had no scope resolution then. **A4 left no hole; A5 dug one.**

**STRIKE 3 — and neither count could have caught this class at all: 3 tests, carrying 4 stale
key literals, that passed while exercising NOTHING.**
`stats_store_test` seeded corrupt blobs under the now-dead device-global key. These did **not**
appear in the failure list, because they did not fail:

- `StatsStore` reads `killer_stats_{uid}_9_medium`, finds the key **absent**, and returns the
  zero record;
- **absent and corrupt both read as the zero record**, so *"a CORRUPT value reads as the zero
  record"* and *"a completion written OVER a corrupt record"* went green while testing nothing;
- worst, *"a corrupt record is NOT removed"* asserted that bytes are untouched **at a key the
  store no longer touches** — it would have passed even if the store deleted everything under
  its own key.

⛔ **THE LESSON, STATED PLAINLY: a green suite was the SYMPTOM here, not the evidence.** Strikes
2 and 3 were both found by scripted enumeration run AFTER eyeballing had already declared the
work finished. **Reading did not find them. Grep did.**

---

## 2 — P1: FALSIFIED

**As locked:** *"Every one of the 162 tests in those five files passes after A5 ... with edits
confined to the 5 mount helpers, the 2 direct-store construction sites, and the store classes
themselves. No test body changes."*

**What happened:** 34 direct store calls in screen-test bodies had to change. The bar cannot be
satisfied. **FALSIFIED.**

⭐ **THE SEAM DESIGN IS NOT WHAT FAILED, AND THE DISTINCTION IS THE WHOLE POINT.** The
optional-nullable `String? userScope` plus an `initState`-resolved `_scope` stands exactly as
designed; P2, P3, P5 and P6b all held on it. **What was falsified is a COUNT, not a DESIGN.**
The 34 edits are mechanical — `X.foo()` becomes `X(scope).foo()` — and not one assertion changed
meaning.

⛔ **THE ALTERNATIVE THAT WOULD HAVE KEPT P1 GREEN WAS REJECTED, AND IS RECORDED AS REJECTED.**
A module-level mutable current-scope would have left every static call site compiling and P1
nominally green. It was refused: `game_screen_test`'s `storageKey` assertion would then read a
key nothing writes and pass **vacuously** forever. **Preserving a bar's letter by gutting an
assertion is precisely what P1's own anti-gaming clause forbids**, so the bar was allowed to
fall instead of being saved.

⚠️ **P1's ANTI-GAMING CLAUSE ITSELF HELD, AND IT IS WORTH SEPARATING FROM THE COUNT.** All 8
live mount sites pass an **EXPLICIT** `kTestScope`. Not one falls through to a default, and
`test/test_scope.dart` records why at its declaration.

---

## 3 — The bars that held

### P2 — HELD
`game_settings_store_test.dart`'s `GameScreen` construction is **untouched**, exactly as
predicted: it constructs and never pumps, so it runs no `initState` and resolves no scope. The
optional-versus-required decision was expressed as this bar, and it came back the way the shape
predicted.

### P3 — HELD
Every mounted screen in the suite receives an explicit scope. No test resolves one through
`FirebaseAuth`. Verified by scripted enumeration of all 10 construction sites, not by reading.

### P4 — HELD (a bar on honesty, and it is met by stating the limit)
⚠️ **The `userScope == null` branch — the PRODUCTION path — is exercised by NO test, and cannot
be without a fake Firebase app.** Every test passes a scope; production passes none. So the line
that runs on a real device is the one line here no test covers. **Inspection-only, as locked.**

### P5 — HELD
A comprehensive sweep found exactly **8 executable production call sites** across three screens
(`game_screen` 5, `selection_screen` 2, `statistics_screen` 1). Every other hit in `lib/` is a
doc comment. **No fourth site**, and no ninth appeared during implementation.

### P6a — NOT A BAR, NO SCORE
As locked. That `FirebaseAuth.instance` is unreachable under `flutter_test` was DEMONSTRATED at
A4 and earns no credit here.

### P6b — HELD, and demonstrated rather than argued
`test/auth/user_scope_seam_test.dart` mounts a store-touching screen with **no** scope and
asserts `tester.takeException()` is not null, with a **control** proving the identical mount
succeeds WITH a scope — without the control any unrelated throw would satisfy the bar.

⭐ **THE THIRD CLAUSE, FLAGGED AT LOCK TIME AS THE ONE MOST LIKELY TO BREAK, IS THE ONE THE
IMPLEMENTATION HAD TO BE DESIGNED AROUND.** `SelectionScreen._init` ends in a bare
`catch (error) { setState(() => _initError = error); }`. A scope resolved inside it would have
been absorbed into a rendered error surface **with the suite still green** — the exact
silent-degradation P6b excludes. The scope is therefore resolved as a plain field in `initState`
**before** `_init()` runs, where the throw escapes synchronously and `pumpWidget` rethrows it.

⚠️ **A DELIBERATE DIVERGENCE FROM THE PORT SOURCE, ON TWO GROUNDS.** Splendid uses a getter
re-evaluated per call and says so explicitly. Killer holds the value instead, because
(a) observability, above, and (b) correctness: signing out does not unmount screens pushed above
`AuthGate` for the 400 ms of its crossfade, and `currentUser` is already null in that window, so
a re-evaluated getter would write a live game into `kGuestScope` mid-session.

---

## 4 — Things that changed meaning, reported rather than buried

Three test edits were **not** pure mechanical renames. Each is listed because leaving it
mechanical would have produced a vacuous pass:

1. **`game_screen_test`'s fake store recogniser.** `endsWith(SavedGameStore.storageKey)` would
   have silently stopped matching, recording **zero** writes while every assertion on `writes`
   went vacuous. Now matches the full scoped key — **same relation, complete string.**
2. **`saved_game_store_test`'s key assertion — STRENGTHENED, not swapped.** It pins the static
   prefix AND the scoped key. Prefix-only would let the uid segment vanish unnoticed.
3. **`stats_store_test`'s key assertion — likewise strengthened.** It asserts the uid-suffixed
   key is written **and that the old device-global key is null**, which also makes the orphaning
   decision visible: the dead key is never written, never migrated to, never touched.

**No test was skipped. No assertion was loosened or deleted.**

---

## 5 — Honest scope: what a green suite here does NOT establish

- **Not that production works.** P4's gap is the production path itself (§3).
- **Not that the sign-out window behaves correctly.** The 400 ms crossfade argument for holding
  the scope is **reasoned from `AuthGate`'s structure, not measured.** No test signs out while a
  game is mounted, and none can without a fake Firebase.
- **Not that migration was unnecessary.** F1 chose discard-and-orphan on the ground that
  pre-launch data is throwaway. That is a decision, not a finding — no data was examined.
- **Not that the surface has now been fully counted.** Three successive counts were wrong. The
  current figures (34 body edits, 8 live mounts, 10 construction sites, 8 production sites) are
  the ones scripted sweeps produced, and they are the best available — **not proof that a fourth
  strike is impossible.**
