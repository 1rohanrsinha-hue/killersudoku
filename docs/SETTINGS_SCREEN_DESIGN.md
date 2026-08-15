# SETTINGS_SCREEN_DESIGN.md — the APPEARANCE rung

Paper design for the appearance half of the settings port: **dark-mode persistence and
wallpaper, together, as one rung.** Written against `app/` at HEAD `b63ba07` and Splendid at
`e73e5c3`. Every claim about existing code was checked against the file and is cited by line;
where the brief asserted something the source contradicts, it is corrected here and the
correction is called out.

CLAUDE.md's settings-screen paragraph predicted this document at exactly this moment — *"a design doc is NOT owed for
the shipped gameplay section … it is where the APPEARANCE section would land when that rung is
picked up, because that half is the one carrying real decisions."* This is that doc.

**Read alongside** `docs/SELECTION_SCREEN_DESIGN.md` (§12 item 10, the wedged-`getInstance`
hazard this rung extends), `docs/TRANSFER_MANIFEST.md` (the copy-clean mechanism), and
`CLAUDE.md` (which wins on any conflict).

---

## 0 — Scope, and what this rung is NOT

**IN:** persisting `darkMode` and `wallpaper`; restoring both before first frame; the
APPEARANCE and WALLPAPER sections on the settings screen; shipping the wallpaper assets;
re-enabling `AppBackground` on the screens that refuse it; a closing on-device contrast pass.

⛔ **THERE IS NO COLOUR OR THEMING MIGRATION IN THIS RUNG, AND ANY PLAN THAT PROPOSES ONE IS
WORKING FROM A FALSE PREMISE.** The recon established that the theming substrate is already
ported and already live:

| already built | where | state |
|---|---|---|
| `AppTheme.light` / `.dark` / `.wallpaper` | `app/lib/app_theme.dart:30–116` | values byte-equivalent to Splendid's `app_theme.dart:3–84` |
| `themeModeNotifier` | `app_theme.dart:28` | public, seeded `ThemeMode.light` |
| `appWallpaperNotifier` | `app_background.dart:137` | public, seeded `AppWallpaper.none` |
| `GridColors.light/.dark/.wallpaper` | `board/grid_colors.dart:87–140` | **13 fields**, four more than Splendid's nine (`main.dart:2057–2078`) |
| three-mode selection at the board | `board/sudoku_grid.dart:73–78` | reads `Theme.of(context).brightness` + `wallpaperActive` |
| three-mode selection at the root | `main.dart:76–80` | `theme:` / `darkTheme:` / `themeMode:` all three |

⭐ **THE CONSEQUENCE, MEASURED NOT ASSUMED: ZERO CALL SITES NEED MIGRATING.** A grep for
`Color(0x` / `Colors.` outside the three centralising files returns only named constants
(`game_controls.dart:27, :44`), `Brightness` ternaries (`game_controls.dart:76, :147`,
`number_pad.dart:112`) and `Colors.white`-on-`cs.primary` (`selection_controls.dart:80, :131`,
`selection_screen.dart:415`) — every one correct in both modes already.

**So flipping `themeModeNotifier` today re-themes the whole app, board included.** What is
missing is not the theming. It is (a) anything that WRITES those notifiers, and (b) anything
that REMEMBERS what was written.

---

## 1 — THE KEYSTONE: the bounded pre-`runApp` restore

⭐ **This is the load-bearing section. Everything else in this rung is transcription; this is the
part that can ship a black screen.**

### 1.1 The current fact

`app/lib/main.dart:25–47` — `main()` is **SYNCHRONOUS and one statement long**:

```
25	void main() {
…      (:26–45 is comment)
46	  runApp(const SudokuApp());
47	}
```

There is **no `await`, no `async`, and no `WidgetsFlutterBinding.ensureInitialized()`** anywhere
in the file. ⛔ **This rung introduces the first pre-`runApp` await in the app's history.** That
is the whole of its risk, and it is why this section is written first.

`main.dart:30–45` already names this rung as the closer, and names the hazard:

> *"RESTORING A PERSISTED PREFERENCE IS NOT DONE AND IS NOT FORGOTTEN … restoring them means an
> await BEFORE runApp, which is the black-screen-before-first-frame hazard named above."*

### 1.2 The hazard, stated precisely against the port source

Splendid's restore is `main.dart:339–343`:

```
339	  final settings = await SettingsRepository().load();
340	  _themeModeNotifier.value = settings.darkMode
341	      ? ThemeMode.dark
342	      : ThemeMode.light;
343	  appWallpaperNotifier.value = AppWallpaper.fromStorageKey(settings.wallpaper);
344	  runApp(const SudokuApp());
```

⛔ **THAT AWAIT IS UNBOUNDED AND UNGUARDED — NO TIMEOUT, NO `try`/`catch` — AND IT IS THE ONLY
ONE IN SPLENDID'S PRE-`runApp` SEQUENCE THAT IS.** Every other step there is individually
bounded, and Splendid says why at each:

- `_kEmulatorAttachTimeout` (`main.dart:54`), 5 s, whose comment states a plain `try`/`catch`
  does not cover it;
- `_kConsentTimeout` (`main.dart:62`), 5 s, whose comment names the exact failure —
  *"can HANG (not throw) when unreachable — and this runs before runApp, so an unbounded await
  is the black-screen-before-first-frame hazard"*;
- the audio-session `try`/`catch` (`main.dart:325–337`), non-fatal by design.

**Splendid bounded the two network calls and left the local one naked.** A faithful copy-clean
port would carry that omission into the position that blocks first frame.

⚠️ **AND KILLER HAS EVIDENCE SPLENDID DID NOT HAVE THAT THE LOCAL READ IS THE ONE TO WORRY
ABOUT.** `docs/SELECTION_SCREEN_DESIGN.md` §12 item 10 records, measured at SET2 (`be491a5`),
that a wedged-or-absent-plugin `SharedPreferences.getInstance()` **neither resolves nor
throws** — so a `catch` cannot cover it and only a timeout can. That item already tracks
**three** call sites (mount → controls never arrive; tap → Play never re-enables; settings
screen → permanent spinner).

⛔ **THIS RUNG ADDS A FOURTH, AND IT IS THE FIRST ONE BEFORE FIRST FRAME — so it is the first
whose degraded state is a BLACK SCREEN rather than a usable-but-wrong one.** Item 10's
"settled by: a design pass deciding for ALL THREE call sites at once" is now short by one, and
§7 records the doc touch.

⚠️ **HONEST SCOPE, CARRIED FORWARD FROM ITEM 10 AND NOT WEAKENED: the wedge was demonstrated
under `flutter_test` only, as a missing-plugin condition, and is NOT evidence of a device
defect.** ⛔ **Do not restate it as "the app can hang."** It establishes the SHAPE of the
failure — non-throwing, never-completing — which is precisely what determines that the bound
must be a timeout and not a `catch`.

### 1.3 DECIDED — the bound

**Timeout: 2 seconds.** Fallback: **`ThemeMode.light` and `AppWallpaper.none`** — i.e. the
notifiers' own declaration defaults, left untouched. Guard: a `try`/`catch` around a
`.timeout(...)`, catching **everything**, not only `TimeoutException`.

⭐ **THE FALLBACK IS NOT A NEW STATE — IT IS EXACTLY WHAT THE APP SHIPS TODAY.**
`themeModeNotifier` is seeded `ThemeMode.light` (`app_theme.dart:28`) and
`appWallpaperNotifier` is seeded `AppWallpaper.none` (`app_background.dart:137`), and that
combination is the configuration verified on a physical iPhone at `d9c05be`. **So the degraded
path is a device-verified path**, which is a far stronger position than any fallback invented
for this rung.

**Why 2 s and not Splendid's 5 s:** the two 5 s bounds guard NETWORK round-trips. This is a
local `shared_preferences` read, measured at **2.4–6.0 ms** on a physical iOS device
(`SELECTION_SCREEN_DESIGN.md` §1, M1). 2 s is ~330× the measured worst case, and still ~80×
after allowing the 3–4× Android penalty §1.3 calls measured-owed. ⚠️ **A tighter bound is not
better here:** a false fallback costs a returning player their theme for one launch, so the
bound should be loose enough that only a genuine wedge trips it.

⛔ **THE FALLBACK MUST NOT BE WRITTEN BACK TO THE STORE.** On timeout the app opens
light-and-wallpaperless, but the stored preference is untouched, so the next launch restores
correctly. A fallback that persisted itself would turn one slow read into permanent data loss.

⭐ **RECORD THIS AS A DELIBERATE DEPARTURE FROM THE COPY-ADAPT SOURCE.** `TRANSFER_MANIFEST.md`
classifies the app shell as copy-clean — *"namespace/entity edits only"* — and this is not a
namespace edit. It is copy-clean **plus a bound the source omits**, and the file must say so at
the call site, because a future reader diffing against Splendid will find the extra code and
must not "simplify" it back.

### 1.4 Where the async conversion inserts, and what it forces

`main()` becomes `Future<void> main() async`, and **`WidgetsFlutterBinding.ensureInitialized()`
becomes its first statement** — Splendid's ordering (`main.dart:75`). This is forced, not
stylistic: `SharedPreferences.getInstance()` goes over a platform channel, and the binding must
exist before any channel call. The restore then sits immediately above `runApp`, matching
Splendid's position.

⚠️ **`app/test/widget_test.dart` PUMPS `SudokuApp` DIRECTLY AND NEVER CALLS `main()`**
(CLAUDE.md records this as a property Killer has that Splendid does not). So **the restore is
not covered by the existing smoke test**, and its coverage has to be written against the
restore function rather than against `main()`. ⛔ **Extracting the restore into a testable
top-level function is therefore a requirement of this design, not a refactor preference** —
otherwise the one genuinely risky piece of this rung ships untested.

---

## 2 — THE RESTORE PATH: callback-up vs direct notifier write

Both are viable. **The doc presents both; Rohan picks.**

**Splendid's shape — CALLBACK-UP.** Its settings screen writes the store and then calls back to
its constructor-supplied callbacks (`settings_screen.dart:281–284` for dark mode, `:293–296`
for wallpaper):

```
281	          onChanged: (v) {
282	            _update(s.copyWith(darkMode: v));
283	            widget.onThemeModeChanged?.call(v);
284	          },
```

The screen never touches a notifier; the mounting site owns that wiring.

**Option A — CALLBACK-UP (Splendid fidelity).** `SettingsScreen` gains two nullable callbacks;
`SelectionScreen`'s gear passes closures that write the notifiers.
*For:* matches the port source exactly, so a future reader diffing finds no divergence; the
screen stays ignorant of global state and is trivially testable without touching globals.
*Against:* Killer has **one** mounting site, so the indirection buys nothing today; it adds two
parameters and a wiring step at the gear; and a caller that forgets a callback gets a settings
screen that persists but does not apply — a silent half-failure.

**Option B — DIRECT NOTIFIER WRITE (recommended).** `SettingsScreen._update` writes the store,
then assigns `themeModeNotifier.value` / `appWallpaperNotifier.value` directly.
*For:* **both notifiers are PUBLIC in Killer and Splendid's are not** —
`themeModeNotifier` at `app_theme.dart:28` and `appWallpaperNotifier` at
`app_background.dart:137`, against Splendid's **private** `_themeModeNotifier`
(`main.dart:45`). ⭐ **That publicity was a deliberate Killer deviation, recorded at
`app_theme.dart:17–24`:** *"Splendid keeps this as a PRIVATE `_themeModeNotifier` in `main.dart`
… an asymmetry that forces anything wanting to read the theme mode (a test, a settings screen)
to reach through `main.dart`. Here each notifier lives with the layer it drives."* **The
callback indirection exists in Splendid to work around a privacy choice Killer already
reversed** — porting the workaround without the constraint is cargo-culting.
*Against:* the screen mutates global state, so a test must reset both notifiers in `tearDown`
(the idiom `widget_test.dart` already uses).

⭐ **RECOMMENDATION: OPTION B.** The reason is specifically that `app_theme.dart:17–24` already
made this call for a different consumer and stated its reasoning; taking Option A here would
re-introduce the asymmetry that comment removed.

---

## 3 — THE STORE EXTENSION

`GameSettings` grows from five fields to seven. Per the store's own rule
(`game_settings_store.dart:39–40`) — *"Adding a field here is cheap; adding one WITHOUT its
consumer is what leaves a stub nobody can see"* — **each field ships in the same commit as its
consumer**, which for both of these is the restore (§1) plus the UI row (§4).

| field | type | default | key |
|---|---|---|---|
| `darkMode` | `bool` | `false` | `killer_setting_dark_mode` |
| `wallpaper` | `String` | **`'none'`** — see below | `killer_setting_wallpaper` |

**Keys follow the existing `killer_setting_*` convention** (`game_settings_store.dart:149–154`),
and match Splendid's names modulo the prefix (`sudoku_setting_dark_mode` /
`sudoku_setting_wallpaper`, `settings_repository.dart:52–53`).

⛔ **THE WALLPAPER FIELD IS A `String`, NEVER AN `AppWallpaper` OR AN ORDINAL.** `AppWallpaper`
persists by **storage key** and `app_background.dart:4–7`'s ported comment is explicit —
*"Appending values here therefore cannot repoint an existing user's saved choice at a different
image … Keep it that way: do not persist ordinals."* The store holds the string; the restore
converts via `AppWallpaper.fromStorageKey` (`app_background.dart:54–67`), which falls back to
`none` on any unknown key. ⭐ **That gives corruption-tolerance for free and matches the
tolerant-decode discipline the store already applies per field** (`game_settings_store.dart:158–165`).

**Tolerant decode:** `darkMode` uses the existing `_bool` helper (`:198–201`) unchanged.
`wallpaper` needs a new `_string` helper of the same shape — untyped `prefs.get`, an `is String`
test, fallback on anything else. ⛔ **Not `prefs.getString`**, for the reason `:158–165` gives:
the typed getters throw on a wrong-typed entry, and one corrupt value must cost one setting, not
all of them.

⚠️ **THE DEFAULT IS A DEPARTURE FROM SPLENDID AND IT IS DELIBERATE.** Splendid defaults to
**`'twilight_hills'`** (`settings_repository.dart:10, :73`), with the comment *"Fresh installs
boot into wallpaper mode (Twilight Hills)."* ⛔ **Killer defaults to `'none'`.** The reason is
§6: Killer's cage board over a photo is the one rendering path **nobody has ever looked at**,
and `grid_colors.dart:62–72` flags its wallpaper row as the weakest of three unverified sets.
**Defaulting to a wallpaper would make the unverified path the first thing every new player
sees.** ⏸ **Flipping the default to a wallpaper after the §6 contrast pass is a legitimate
product call and is explicitly left open** — it is a one-constant change, and it should be made
with the contrast numbers in hand rather than inherited from a different board.

⚠️ **A READ-PATH ASYMMETRY THE STORE HEADER'S REASONING DOES NOT YET COVER.** The header
(`game_settings_store.dart:21–29`) justifies construct-and-discard by *"Settings are read a
handful of times per game through an `await`"* — true of the five gameplay fields, which
`SelectionScreen._onPlay` resolves **per tap** (`selection_screen.dart:510`). **These two are
read exactly once, before `runApp`, on a path that has no screen and no `context`.** The store
shape does not change — one `load()` returns all seven — but the header must say that two of
its fields have a different reader, or the next author will assume the per-tap path is the only
one. §7 records that touch.

---

## 4 — THE APPEARANCE UI

### 4.1 Where it lands

`app/lib/screens/settings_screen.dart:105–108` today:

```
105	      body: ListView(
106	        padding: const EdgeInsets.symmetric(vertical: 8),
107	        children: [
108	          const _SectionHeader('GAMEPLAY'),
```

**Insertion is at `:108`, above the GAMEPLAY header** — APPEARANCE, then WALLPAPER, then
GAMEPLAY, with `const SizedBox(height: 24)` between sections. That is Splendid's exact order
(`settings_screen.dart:276`, `:287`, `:300`) and its exact separator.

### 4.2 The two new sections

**Dark Mode** is one `_SwitchTile` — the widget already exists in this file (`:192–247`) — with
Splendid's strings verbatim (`settings_screen.dart:278–279`): label `'Dark Mode'`, subtitle
`'Use a dark color theme'`.

**The wallpaper picker** ports `_WallpaperGrid` and `_WallpaperThumbnail`, **~115 lines,
copy-clean**.

⛔ **CITATION CORRECTION — THE BRIEF PUT THESE IN THE WRONG FILE.** They are in Splendid's
**`settings_screen.dart:883–997`**, not `app_background.dart`, which is only 240 lines and
holds the enum and the background widget. Recorded because a build prompt carrying the wrong
path would send someone to a file that does not contain them.

The port is namespace-only: `_WallpaperGrid` is a manual 3-per-row `Column` of `Row`s
(`:890` `_perRow = 3`), each cell an `Expanded` holding a `_WallpaperThumbnail` or a
`SizedBox.shrink()` for the ragged last row; the thumbnail is an `AspectRatio(1)` with a
selected border (`:952–955`), a check badge (`:966–979`), and `Icons.not_interested_rounded`
for `none` (`:962–965`). It is fed `AppWallpaper.values` (Splendid `:291`), so all 12 entries
including `none` render — **the picker is how a player turns a wallpaper OFF**, which is why
`none` is a grid cell rather than an absence.

### 4.3 ⛔ THE APPBAR TRIO RETURNS, AND THE FILE HEADER BECOMES FALSE

`settings_screen.dart:31–39` currently records the refusal:

> *"⛔ AND NO `AppBackground`, SO NONE OF SPLENDID'S APPBAR MACHINERY PORTS. Its
> `extendBodyBehindAppBar: true`, `backgroundColor: Colors.transparent`, `systemOverlayStyle:`
> and the manual `Padding(top: kToolbarHeight)` are ONE mechanism, not four choices … Killer
> ships no wallpaper JPGs and all three of its other screens refuse `AppBackground` for that
> reason … All four close together, with the wallpaper assets."*

⭐ **THAT COMMENT NAMES ITS OWN TRIGGER, AND THIS RUNG FIRES IT.** Once the JPGs ship, the
refusal's premise is gone and the four-part machinery returns to this screen exactly as
Splendid has it (`settings_screen.dart:414–449`): `extendBodyBehindAppBar: true`, a transparent
`AppBar`, `systemOverlayStyle: appOverlayStyle(darkBackground: darkBackgroundFor(...))`, and
`body: AppBackground(child: SafeArea(child: Padding(top: kToolbarHeight, child: list)))`.

⚠️ **Splendid's own comment at `:418–421` says why this screen in particular needs the style
re-derived:** it is *"the ONE screen where the wallpaper can change while it is open — the
picker is right there — but `_update()` calls setState, so this whole build (AppBar included)
re-runs on selection and the style cannot go stale behind it."* **That reasoning transfers
verbatim and is the reason the picker and the AppBar work must land together.**

⛔ **THE REFUSAL WAS FOUR FILES — THAT COUNT IS SUPERSEDED, AND SO IS ITS DIRECTION.**
`SELECTION_SCREEN_DESIGN.md` §7 (as amended at `b63ba07`) recorded **four screens** refusing
`AppBackground`; §7 has since been reconciled. `settings_screen.dart` was wrapped at `6f8a600`,
`game_screen.dart` and `selection_screen.dart` at `4f36046`. ⚠️ **THE LIVE SET IS STILL THREE,
BUT IT MEANS THE OPPOSITE NOW** — three screens that USE `AppBackground`, where it was three
that refused it. **A reader matching on the number alone will get the sense backwards.**

⛔ **AND §7's INTENT — *"close together … as ONE later commit across them all"* — DID NOT HOLD.**
It landed as two commits: settings with the appearance work it belonged to, the other two after.
**Nothing was lost by the split**, and §7 now records the same.

⚠️ **THE LINE-NUMBER CITATIONS THIS BLOCK CARRIED HAVE ROTTED AND ARE NOT WORTH REPAIRING** —
`game_screen.dart:1104–1110`, `selection_screen.dart:29–46`, `settings_screen.dart:31–39` all
pointed at refusal comments the wraps rewrote. **CLAUDE.md's symbol-not-line-number rule is
exactly this failure; cite `AppBackground(` and let grep resolve it.**

⚠️ **`shell_placeholder_screen.dart` IS UNREFERENCED DEAD CODE** (CLAUDE.md records it), and is
now **the only file still refusing.** **Whether the dead file is updated or deleted is its own
decision** and must not be swept in silently — CLAUDE.md already flags its deletion as
deliberately deferred.

---

## 5 — THE WALLPAPER ASSETS

**DECIDED: all 11 Splendid JPGs ship as-is**, the 11 non-`none` enum values, **~792 KB total**:

`aurora_gradient` 43,559 · `beach_sunset` 64,955 · `charcoal_ribbon` 88,396 ·
`crimson_ribbon` 56,969 · `emerald_ribbon` 60,464 · `gold_ribbon` 99,019 ·
`mountain_lake` 65,044 · `navy_ribbon` 67,118 · `starry_lake` 128,274 ·
`twilight_hills` 35,690 · `violet_ribbon` 82,835.

They land at `app/assets/wallpapers/`, matching the paths `AppWallpaper.assetPath` already
hardcodes (`app_background.dart:103–116`) — **so no code changes to reach them; the enum was
ported pointing at these exact filenames.**

**Pubspec:** `app/pubspec.yaml:87–89` currently declares only the pool:

```
87	  assets:
88	    - assets/pool/
89	    - assets/pool/packs/
```

**One line is added: `- assets/wallpapers/`.**

⛔ **ONE LINE, NOT TWO, AND `app_background.dart:99–102` ALREADY EXPLAINS WHY THE POOL IS NOT A
MODEL HERE:** *"`assets/pool/` + `assets/pool/packs/` are two lines because Flutter's directory
form is NON-RECURSIVE and packs sit in a subdirectory. A flat wallpapers directory needs one
line. Do not touch the pool entries."* ⚠️ **CLAUDE.md records that the two pool entries are
load-bearing and guarded by a real-bundle test — do not "tidy" them while editing this block.**

⛔ **NO `fonts:` BLOCK.** Splendid's pubspec carries one (`pubspec.yaml:143–147`, Fraunces
Bold-700) for its **brand wordmark**, which its own comment scopes to *"the login + selection
screens"*. **Nothing in the wallpaper feature reads a font**, and Killer's wordmark is a plain
`Text` at `selection_screen.dart:312–320` whose strings are still a `TODO(amit)` placeholder.
**Adding Fraunces here would be shipping an unrelated font on a rung that does not need it.**
⏸ Typography is its own decision — `app_theme.dart:7–13` already records that Killer has no
`TextTheme` deliberately.

⚠️ **A PUBSPEC CHANGE IS NOT COMPLETE UNTIL AN iOS BUILD HAS RUN** (CLAUDE.md's standing rule).
⭐ **But this one cannot dirty `Podfile.lock`: assets add no CocoaPods dependency, exactly as
Phase 3 step 1's assets-only pubspec edit did not.** The rule still binds — the build runs and
the result is reported, rather than the mechanism being assumed unreachable.

---

## 6 — THE UNGATING, AND THE CONTRAST PASS

### 6.1 The trap closes

`app_background.dart:90–97` states the latent trap and its three-part fix:

> *"activating any value other than `none` today makes AppBackground call Image.asset on a
> missing asset, which THROWS … Shipping wallpapers is therefore ONE change with THREE parts
> that must land together: the jpgs under app/assets/wallpapers/, an `assets/wallpapers/`
> pubspec entry, and the re-measured contrast numbers."*

**§5 supplies the first two; §6.2 is the third.** The throw site's own comment
(`app_background.dart:277–281`) becomes false in the same commit and is rewritten with it.

⛔ **AND THE SAFETY ARGUMENT IN CLAUDE.md's `app_background.dart` SCAFFOLD BULLET CHANGES SHAPE, NOT JUST TENSE.** It currently reads
that nothing can trip the trap *"since the notifier is seeded `none` and the settings surface
that now exists (`ff8bf27`) is GAMEPLAY-ONLY and writes no wallpaper."* **After this rung both
halves are false** — a surface writes it, and the assets exist so the throw is gone. ⚠️ **The
conclusion inverts from "gated" to "no longer a trap at all"**, which is a different claim, not
a softer one. §7 records the touch.

### 6.2 The contrast pass — a CLOSING VERIFICATION STEP, not a gate

`board/grid_colors.dart:62–72` is explicit that four of the thirteen fields are adopted
unverified:

> *"THESE FOUR VALUES ARE CAGE_BOARD_DESIGN.md §4's, WHICH IT LABELS 'proposed, to be verified
> not adopted'. They are adopted here because the layer has to paint something, and they remain
> UNVERIFIED against a real board — CLAUDE.md records that cage outlines and sum labels are two
> ink classes Splendid never measured. **The wallpaper row is the weakest:** those contrast
> numbers were checked per cell against entered DIGITS, and a stroke over a photo is not a glyph
> on a fill."*

⭐ **THE STRUCTURAL POINT: Splendid's measured numbers are about the WRONG INK.**
`app_background.dart:25–32`'s per-wallpaper contrast figures (charcoal 4.12, emerald 5.11,
crimson 5.72, navy 5.87, gold 2.87, violet 5.07) were measured on **entered digits**. A cage
border is a thin stroke and a cage sum is a 
small glyph in a cell corner — **two ink classes that
have never been measured over any photo, on either project.**

**THE PASS, at the END of the rung:** on a physical device, a served cage board under **each of
the 11 wallpapers**, checking **cage outlines, dashed borders, and cage-sum labels** for
legibility — the same instrument as invariant #7's prototype run, which validated
`kLabelInsetRatio` and the cage stroke/dash constants on iOS at release.

⛔ **IT IS A VERIFICATION STEP, NOT A BUILD GATE, AND THE ORDERING IS THE POINT: you cannot
photograph a wallpaper that has not shipped.** The build must land first; the pass then either
confirms the values or produces a follow-up commit retuning `GridColors.wallpaper()`'s four
cage fields. ⚠️ **A retune is a foreseeable outcome, not a failure** — and it is cheap, because
`GridColors` is one file and its 13-field equality is guarded per field
(`test/board/sudoku_grid_test.dart:237–324`).

⚠️ **DARK MODE HAS ALSO NEVER BEEN SEEN ON A DEVICE, AND THAT IS A SEPARATE GAP.** The suite
asserts the painter RECEIVES `GridColors.dark()` (`sudoku_grid_test.dart:171`) — **selection,
not legibility.** Nothing has looked at a dark cage board. **The same pass covers it**, and it
is cheaper: dark mode has no photo behind it and its nine non-cage fields are Splendid's,
shipped and seen.

⛔ **BOTH ARE iOS-ONLY UNLESS AN ANDROID DEVICE APPEARS.** CLAUDE.md is explicit that Android is
TESTED not assumed, and this rung touches the system-bar overlay style (§4.3) — precisely the
class of thing API 35+ enforced edge-to-edge affects. **Report the pass as iOS-verified,
Android-owed**, in the same form the board prototype was reported.

---

## 7 — BUILD SEQUENCE

Each its own reviewed commit, each gated on `flutter analyze` 0 and a green suite, in the
planning→Code→review loop.

| # | commit | contents | gate |
|---|---|---|---|
| **A1** | `feat(app)` | **THE KEYSTONE.** Store gains `darkMode` + `wallpaper` (§3); `main()` goes async with `ensureInitialized()` and the **bounded** restore (§1.3); restore extracted as a testable function (§1.4). | analyze 0; new tests for the timeout path, the throw path, and the round-trip |
| **A2** | `feat(app)` | The APPEARANCE + WALLPAPER sections (§4.1–4.2), wired by the §2 path Rohan picks. | analyze 0; tests for both rows writing the store AND the notifier |
| **A3** | `feat(app)` | The 11 JPGs + the one pubspec line (§5); `AppBackground` restored on the three live screens and their four refusal comments rewritten (§4.3, §6.1). | analyze 0; suite green; **iOS build run** per the pubspec rule |
| **A4** | `docs(claude)` | The paired reconcile — see below. | — |
| **A5** | on-device | The contrast pass (§6.2). Either confirms, or produces a `feat(app)` retune of `GridColors.wallpaper()`'s four cage fields. | device |

⭐ **AS BUILT — THE TABLE ABOVE IS THE PLAN AND IS LEFT AS WRITTEN; THIS IS WHAT LANDED.** A1 and
A2 shipped as ONE commit, `6f8a600` — **and it took A3's assets with it**, which is precisely
what the recommendation below prescribes, so the 11 JPGs and the pubspec line landed there too.
`4f36046` carried A3's remaining half: `AppBackground` restored on the live screens, their
refusal comments rewritten. `821f66b` then wired the board's wallpaper palette and applied the
board tint — **no table row covers it, because this design did not foresee that `SudokuGrid` was
never passed `wallpaperActive`.** A4 is this reconcile. A5 ran and **CONFIRMED**: no retune,
`GridColors.wallpaper()`'s four cage fields unchanged.

⛔ **AND THE A3 ROW'S "iOS build run" GATE BELONGS TO `6f8a600`, NOT TO `4f36046`.** The pubspec
rule binds on the commit that TOUCHES `pubspec.yaml`, and the assets moved into A1/A2 —
`4f36046` changed two `lib/` files and no pubspec at all. `6f8a600` ran the iOS build and records
`Podfile.lock` confirmed untouched, the correct outcome for an assets-only entry, which adds no
pod. **Reading the gate off the A3 row sends a future author hunting for a build that commit
never owed.**

⚠️ **AND A5's GATE READS "device" — IT RAN ON AN EMULATOR.** API 36 Android, chosen because
API 35+ is the edge-to-edge enforcement line. **iOS wallpaper ink is not device-verified**, and
no per-cell contrast figures were taken: the pass was a by-eye legibility judgement.

⛔ **A1 BEFORE A2 IS NOT NEGOTIABLE.** A2 makes the wallpaper writable; without A3's assets a
write throws, and without A1 nothing remembers it. ⚠️ **Between A2 and A3 the trap is briefly
LIVE** — a picker exists, the assets do not. **Either land A2 and A3 as one commit, or A2 must
ship with the picker's wallpaper rows disabled.** ⭐ **RECOMMENDED: fold A3's assets into A2**
so no reviewed commit ever leaves a reachable throw; the `AppBackground` restoration and its
comment rewrites can still be their own commit after.

**A4 touches, at minimum:**

- **CLAUDE.md's `app_background.dart` scaffold bullet** — the wallpaper-trap safety argument
  inverts (§6.1).
- **CLAUDE.md's settings-screen paragraph** — this doc now exists; the
  *"no `SETTINGS_SCREEN_DESIGN.md`"* status and the *"where the APPEARANCE section would land"*
  prediction are both discharged.
- **CLAUDE.md's settings-store paragraph** — *"AND APPEARANCE HAS NO STORE AT ALL"* and *"this gap
  closes with the APPEARANCE half of the settings port"* — both closed by A1.
- **CLAUDE.md's what-the-scaffold-does-not-do paragraph** — *"the settings surface … is
  GAMEPLAY-ONLY"* becomes false.
- **`game_settings_store.dart:34–40`** — the exclusion list loses `darkMode`/`wallpaper`; and
  the header's construct-and-discard reasoning gains the §3 read-path asymmetry.
- **`main.dart:26–45`** — the whole "not done and not forgotten" block is discharged.
- **`docs/SELECTION_SCREEN_DESIGN.md` §12 item 10** — three call sites become **four**, and the
  fourth is the first before first frame (§1.2).
- **`docs/SELECTION_SCREEN_DESIGN.md` §7** — the four-screens-refuse-`AppBackground` set
  resolves (§4.3).

⚠️ **A4 is a `docs(claude):` commit and rides AFTER the code commits**, per CLAUDE.md's pairing
rule — and per the sharpened rule that rule now carries: *"a `docs(claude):` commit that
reconciles a design doc is NOT finished until it has asked whether CLAUDE.md makes the same
claim."* **This rung falsifies claims in both, at eight sites.** ⭐ **AS BUILT, A4 RAN WIDER — EIGHT IS
THIS LIST'S MINIMUM, NOT THE RECONCILE'S TOTAL.** It also reached `CLAUDE.md`'s suite count and its
`fromStorageKey` round-trip block, both `app_background.dart` comment blocks (the trap and the
`AppWallpaper` header), both `grid_colors.dart` provenance blocks, and this file's own §4.3 and §7 —
**eight further sites.** ⚠️ **AND TWO OF THE EIGHT NEEDED NOTHING FROM A4:** `game_settings_store.dart`
and `main.dart` were reconciled by A1 itself, in the same commit that falsified them — **a code commit
updating its own comments is the cheapest possible reconcile, and it is why neither reached A4.**

---

## 8 — Open, and what would settle each

1. ⏸ **§2's callback-up vs direct write — ROHAN PICKS.** Recommendation is Option B, on the
   ground that `app_theme.dart:17–24` already reversed the privacy choice Splendid's callbacks
   work around.
2. ⏸ **The wallpaper DEFAULT after the contrast pass.** Shipping `'none'` (§3); Splendid ships
   `'twilight_hills'`. **Settled by:** §6.2's numbers, then a product call.
3. ⛔ **ANDROID IS MEASURED-OWED AND NOW HAS A SECOND REASON** — §4.3 restores the system-bar
   overlay style, which is the API 35+ edge-to-edge surface CLAUDE.md requires be tested on a
   35+ device. Inherited from `SELECTION_SCREEN_DESIGN.md` §12 item 1, widened here.
4. ⏸ **`shell_placeholder_screen.dart`** — dead code holding a fourth refusal comment. Update or
   delete, its own decision (§4.3).
5. ⏸ **Whether the §1.3 bound should be applied RETROACTIVELY to item 10's other three sites.**
   This design bounds the new site only. ⛔ **Deliberately not widened here** — item 10 says the
   settling pass must decide all sites at once, and doing three of them as a rider on an
   appearance rung is exactly the one-at-a-time drift that produced the disagreement.
6. ⏸ **Splendid's `_ActionTile`, `_InfoTile`, `_Divider`-separated ACCOUNT / PRIVACY sections**
   are still out of scope, unchanged by this rung, and land with auth and monetisation.
