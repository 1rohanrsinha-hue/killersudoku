import 'package:shared_preferences/shared_preferences.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE DURABLE GAME-SETTINGS STORE — SET1, the settings rung's mechanism half.
//
// It gives the three settings `GameScreen` takes a home that survives a
// relaunch, instead of the constructor defaults a game would otherwise run on.
//
// ✅ SET2 (`be491a5`) IS THE READER: `SelectionScreen._onPlay` resolves this
// store at the tap and threads all three into `GameScreen`. ⛔ THIS HEADER READ
// "NOTHING READS IT YET … A later rung threads these into `GameScreen`"; that
// rung has landed, so the boundary it described is CLOSED rather than pending.
//
// ⛔ NO ABSTRACT INTERFACE, UNLIKE `PrefsSeenStateStore` — and the difference is
// structural rather than stylistic. That store implements `SeenStateStore`
// because the ENGINE owns that type and `PoolLoader` consumes it. Nothing in
// `engine/` reads settings, so an abstract type here would have exactly one
// implementer with no second one in prospect, and it would invite settings
// toward `engine/lib`, where `shared_preferences` must never go.
//
// ⛔ AND NO RESIDENT MAP, NO DEBOUNCE, NO `flush()` — also unlike that store,
// for the reason its own header gives: `SeenStateStore` is SYNCHRONOUS and hot
// (`PoolLoader._select` calls `lastServedAt` once per id per serve, up to
// 5,450), so loading once and answering from memory was forced on it. Settings
// are read a handful of times per game through an `await`, so this is stateless
// construct-and-discard — Splendid's `SettingsRepository` shape (its
// app/lib/settings_repository.dart). ⭐ AND IT IS WHAT MAKES EVERY `load()` SEE
// WHAT WAS LAST SAVED, so a settings screen that writes mid-session needs no
// invalidation wiring anywhere.
// ═══════════════════════════════════════════════════════════════════════════

/// The settings a served game is started with, plus the two the app is
/// restored with before its first frame.
///
/// ⛔ NINE FIELDS AS OF THE IAP RUNG — this read EIGHT, and [removeAds] is the
/// ninth. The one still out is `soundEnabled`, which Splendid's `SettingsData`
/// carries and Killer has no sound for. ⚠️ Adding a field here is cheap; adding
/// one WITHOUT its consumer is what leaves a stub nobody can see.
///
/// ⛔ THE NINE SPLIT INTO FOUR READ PATHS. The five gameplay fields are read
/// PER TAP by `SelectionScreen._onPlay`, on a path that has a screen and a
/// `context`. [darkMode] and [wallpaper] are read ONCE, before `runApp`, by
/// `main.dart`'s `restoreAppearance`, on a path that has neither.
/// [telemetryConsent] is read by the settings screen, and from H4 once before
/// `runApp` as well. [removeAds] is the fourth path: read once before `runApp`
/// by the IAP entitlement load (`initEntitlement`), which — UNLIKE the other
/// three — runs OUTSIDE every `firebaseReady` guard, because an entitlement
/// needs no Firebase and gating it on Firebase health would be wrong. One
/// `load()` still returns all nine; what differs is who calls it and what a
/// slow answer costs.
class GameSettings {
  /// ⛔ THESE DEFAULTS MUST EQUAL `GameScreen`'s CONSTRUCTOR DEFAULTS — the
  /// split-brain rule Splendid's `SettingsRepository` states in prose
  /// (*"Constructor default (3) and this fallback must agree"*). Here the
  /// constructor default and the read-side fallback are the SAME CONSTANT, so
  /// those two cannot drift by construction; what a comment still has to carry
  /// is the agreement with `GameScreen`, which this commit's tests pin.
  static const bool defaultShowErrors = true;
  static const bool defaultTimerVisible = true;
  static const bool defaultSameNumberHighlight = true;
  static const int defaultBudget = 3;

  /// ⭐ TRUE — A FRESH INSTALL OPENS DARK. This read *"Matches Splendid's
  /// `darkMode` default"*, which was false, and it is a deliberate DIVERGENCE
  /// from the port source rather than a drift: Splendid opens light.
  ///
  /// ⛔ IT IS ALSO THE HALF THAT MAKES [defaultWallpaper] SAFE TO TURN OFF. A
  /// fresh install used to read dark only because `charcoal_ribbon` forced
  /// `themeMode: ThemeMode.dark` through the wallpaper override
  /// (`main.dart`'s three-line branch) — the app LOOKED dark while this
  /// constant said light. Turning the wallpaper default off without flipping
  /// this would have made every new install open LIGHT, which is a visible
  /// product change nobody asked for. The two constants move together.
  ///
  /// ⚠️ FRESH INSTALLS ONLY — see [defaultWallpaper]'s note. `load()` reads it
  /// through `_bool`, which returns the STORED value whenever one is a bool.
  static const bool defaultDarkMode = true;

  /// ⛔ FALSE IS LOAD-BEARING, NOT A PLACEHOLDER, AND IT IS THE FAIL-CLOSED
  /// POSTURE ITSELF. Telemetry collects NOTHING until this flips: the
  /// `analytics` global is seeded to the no-op and lever (b) keeps the native
  /// SDK's own auto-collected events off too. ⚠️ THE GA4 PROPERTY IS SHARED
  /// WITH SPLENDID AND GA4 HAS NO DELETE — a property polluted by a
  /// default-on ship cannot be cleaned up afterwards, so defaulting off is the
  /// only reversible choice.
  ///
  /// ⛔ AND THE ADMOB/UMP RUNG SETTLED WHAT UMP DOES TO THIS FIELD: NOTHING.
  /// This block predicted *"UMP becomes the AUTHORITY that writes this field"*
  /// and H2 FALSIFIED it (the consent layer's D6). UMP resolves a SEPARATE
  /// `adConsentGranted`; the two consents are orthogonal and neither ever
  /// writes the other. Outside the EEA the UMP status is `notRequired` rather
  /// than `obtained`, so a UMP-written telemetry field would switch an opted-in
  /// player OFF on every launch. The gate did converge to one surface — it is
  /// `applyConsent` now, not `applyTelemetryConsent` — but it takes the two
  /// consents INDEPENDENTLY, which is what keeps one surface correct.
  static const bool defaultTelemetryConsent = false;
  static const bool defaultRemoveAds = false;

  /// ⭐ `'mountain_lake'` — A FRESH INSTALL OPENS ON THE MOUNTAIN LAKE PHOTO.
  ///
  /// ⛔ THIS READ `'none'`, AND THE CLAUSE THAT SET IT IS SUPERSEDED BY ITS OWN
  /// STATED CONDITION RATHER THAN OVERRULED. That clause is preserved in full
  /// below; its argument was *"defaulting to a wallpaper the app then strips at
  /// launch would ship a default that the majority of first-run users can never
  /// see"* — which was exactly right while wallpapers were gated on
  /// sign-in-and-verification. **They are no longer gated in the shipping
  /// configuration:** `resolveFeatureAccess` short-circuits to `allowed` while
  /// `requireAuth` is false, so `displayableWallpaper` now honours the stored
  /// key for every player and there is nothing left to strip. The condition the
  /// old clause named has lapsed, so the default it forced lapses with it.
  ///
  /// ⚠️ AND ITS SECOND ARGUMENT DID **NOT** LAPSE — P6's CONTRAST MEASUREMENT
  /// STILL STANDS AND NOW CUTS AGAINST THIS VALUE. The clause below records
  /// that if a wallpaper is ever defaulted ON again, `charcoal_ribbon` is the
  /// right one: Splendid measured worst-cell entered-digit contrast at 4.12 for
  /// charcoal against **1.98-2.72 for the five photos**, and Mountain Lake is
  /// one of those five. This default is therefore a PRODUCT choice taken over a
  /// measured legibility objection, not one that answers it. ⛔ It has NOT been
  /// looked at on a device, and the two ink classes Splendid never measured —
  /// cage OUTLINES and cage-sum LABELS — are unmeasured here too.
  ///
  /// ⚠️ THIS READ `'charcoal_ribbon'` (P6), AND THE REASON IT WENT BACK TO
  /// `'none'` WAS NOT A REVERSAL OF P6's CONTRAST ARGUMENT — that argument still
  /// holds, and if a wallpaper is ever defaulted ON again, charcoal is still
  /// the right one. What changed is that WALLPAPERS BECAME A GATED FEATURE: a
  /// signed-out or unverified player is not shown one at all. Defaulting to a
  /// wallpaper the app then strips at launch would ship a default that the
  /// majority of first-run users can never see.
  ///
  /// ⛔ P6's REAL EFFECT WAS TO MAKE THE APP LOOK DARK, AND THAT IS NOW DONE
  /// HONESTLY. `charcoal_ribbon` forced `themeMode: ThemeMode.dark` through
  /// `main.dart`'s wallpaper override, so a fresh install rendered dark while
  /// [defaultDarkMode] still said light. The dark default now lives in the
  /// constant that actually means it, and the wallpaper default no longer
  /// carries a theme decision as a side effect.
  ///
  /// ⚠️ P6's MEASUREMENT IS PRESERVED WHERE IT BELONGS, not deleted with this
  /// clause: `app_background.dart`'s enum comment still records Splendid's
  /// per-cell worst-case entered-digit contrast through the 0.51 stack
  /// (charcoal 4.12 against 1.98-2.72 for the five photos), and A5's by-eye
  /// Android confirmation still stands. Nothing here re-opens either.
  ///
  /// ⛔ FRESH INSTALLS ONLY — THIS CANNOT DISTURB AN EXISTING PLAYER. `load()`
  /// reads it through `_string(prefs, keyWallpaper, defaultWallpaper)`, which
  /// returns the STORED value whenever one is a `String` and falls back only
  /// when the key is absent. Every device that has ever opened the settings
  /// picker has a stored key and keeps it. ⚠️ The corollary is a verification
  /// gap: this change is invisible on any device that has already run the app,
  /// so seeing it needs a fresh install or cleared app data.
  ///
  /// ⛔ READ THAT CLAUSE PRECISELY: IT SAYS "OPENED THE SETTINGS PICKER", NOT
  /// "OPENED THE APP", AND THE DIFFERENCE IS A REAL COHORT. Nothing writes
  /// settings at boot — `main.dart` only ever calls `load()`, and the only two
  /// `save()` callers are `SettingsScreen._update` and `IapService`. So a player
  /// who installed, played, and never changed a setting has **no stored
  /// wallpaper key**, and a default change reaches them on their next launch.
  /// An explicit `'none'` chosen in the picker is stored and is safe; a `'none'`
  /// that was merely never overridden is not stored and is not.
  ///
  /// ⚠️ A STORAGE KEY, NOT AN `AppWallpaper`. See [GameSettings.wallpaper].
  static const String defaultWallpaper = 'mountain_lake';

  /// The range a stored budget is clamped into, inclusive.
  ///
  /// ⭐ ONE DEFINITION, HERE, SO A FUTURE DROPDOWN READS IT RATHER THAN
  /// RE-DECLARING IT. Splendid keeps its option list private to the widget
  /// (`_BudgetDropdown._options = [3, 4, 5, 6]`, its app/lib/settings_screen.dart
  /// at e73e5c3) and its clamp in the repository — two statements of one range,
  /// free to disagree. The set is contiguous, so a min and a max are the honest
  /// encoding of it.
  ///
  /// ⚠️ [minBudget] and [defaultBudget] COINCIDE TODAY AND ARE NOT THE SAME
  /// FACT — a range starting below the default is a coherent future, and merging
  /// them would hide that.
  static const int minBudget = 3;
  static const int maxBudget = 6;

  const GameSettings({
    this.showErrors = defaultShowErrors,
    this.timerVisible = defaultTimerVisible,
    this.sameNumberHighlight = defaultSameNumberHighlight,
    this.mistakeLimit = defaultBudget,
    this.hintBudget = defaultBudget,
    this.darkMode = defaultDarkMode,
    this.wallpaper = defaultWallpaper,
    this.telemetryConsent = defaultTelemetryConsent,
    this.removeAds = defaultRemoveAds,
  });

  /// Whether conflicting digits and cage borders redden.
  ///
  /// ⚠️ IT GATES THE INK, NEVER THE MISTAKE COUNTER. `GameScreen` is explicit
  /// that the loss condition is a game rule rather than a display preference, so
  /// silencing this must not make a game unlosable.
  final bool showErrors;

  /// Whether the header shows the elapsed clock.
  ///
  /// ⚠️ DISPLAY ONLY — it gates the `Text`, never the `Stopwatch`. Tracking runs
  /// either way, because *"best completion time per level+size"* needs the clock
  /// regardless of whether the player is shown it. Splendid draws the same line.
  final bool timerVisible;

  /// Whether selecting a filled cell tints the other cells holding that digit.
  final bool sameNumberHighlight;

  /// Wrong digits allowed before the game is lost.
  final int mistakeLimit;

  /// Hints available at the start of a game.
  final int hintBudget;

  /// Whether the app runs on `AppTheme.dark`.
  ///
  /// ⚠️ RESTORED BEFORE THE FIRST FRAME, not read per game — `main.dart`'s
  /// `restoreAppearance` maps it onto `themeModeNotifier`.
  final bool darkMode;

  /// The active wallpaper, as an `AppWallpaper` STORAGE KEY.
  ///
  /// ⛔ A `String`, NEVER AN `AppWallpaper` AND NEVER AN ORDINAL. `AppWallpaper`
  /// persists by string key precisely so that appending a value cannot repoint
  /// an existing player's saved choice at a different image, and its own
  /// declaration says so. Storing the enum here would make this file a second
  /// place that has to know the mapping.
  ///
  /// ⭐ THE CONVERSION IS TOTAL AND LIVES AT THE READER:
  /// `AppWallpaper.fromStorageKey` falls back to `none` on any unrecognised
  /// key, so a corrupt or retired value costs a plain background rather than a
  /// throw — and this field needs no validation of its own.
  final String wallpaper;

  /// Whether the player has opted in to analytics and crash reporting.
  ///
  /// ⛔ THIS IS AN APP-OWNED TELEMETRY OPT-IN AND NOT A GDPR CONSENT RECORD.
  /// A self-declared in-app switch is not a UMP form, and EEA compliance still
  /// requires UMP before submission — the row that writes this says so at its
  /// own site. Naming it `telemetryConsent` rather than `consent` is deliberate
  /// for that reason: it consents to telemetry, not to advertising.
  ///
  /// ⚠️ DEVICE-GLOBAL, LIKE EVERY FIELD HERE, AND THAT IS A CHOICE RATHER THAN
  /// AN INHERITANCE. `StatsStore` and `SavedGameStore` are uid-keyed; settings
  /// are not, so a shared device carries one telemetry answer across accounts.
  /// Making it per-uid would put an identity read in front of the consent gate
  /// and leave a signed-out player with no answer at all.
  final bool telemetryConsent;
  final bool removeAds;

  GameSettings copyWith({
    bool? showErrors,
    bool? timerVisible,
    bool? sameNumberHighlight,
    int? mistakeLimit,
    int? hintBudget,
    bool? darkMode,
    String? wallpaper,
    bool? telemetryConsent,
    bool? removeAds,
  }) =>
      GameSettings(
        showErrors: showErrors ?? this.showErrors,
        timerVisible: timerVisible ?? this.timerVisible,
        sameNumberHighlight: sameNumberHighlight ?? this.sameNumberHighlight,
        mistakeLimit: mistakeLimit ?? this.mistakeLimit,
        hintBudget: hintBudget ?? this.hintBudget,
        darkMode: darkMode ?? this.darkMode,
        wallpaper: wallpaper ?? this.wallpaper,
        telemetryConsent: telemetryConsent ?? this.telemetryConsent,
        removeAds: removeAds ?? this.removeAds,
      );

  // ⚠️ NO `==` / `hashCode`, matching Splendid's `SettingsData`. Nothing keys a
  // collection on one, and the tests assert per field, which says WHICH setting
  // is wrong instead of only that something is.
}

/// Reads and writes [GameSettings] through `shared_preferences`.
///
/// ⚠️ CONSTRUCT-AND-DISCARD, AND NOTHING IS INJECTED — the house rule
/// `PrefsSeenStateStore` states at its own factory: Splendid's repositories all
/// call `SharedPreferences.getInstance()` internally across 14 call sites with
/// zero injection, and its tests drive them with
/// `SharedPreferences.setMockInitialValues`, which gives a test full control of
/// the stored bytes without an injection seam. There is no `prefs` parameter
/// because there is nothing it would buy.
class GameSettingsStore {
  /// Where each setting lives.
  ///
  /// ⛔ ONE KEY PER SETTING, NOT ONE JSON BLOB — deliberately unlike
  /// `PrefsSeenStateStore`, which stores a blob because its content is an
  /// unbounded `{id -> timestamp}` map. A small fixed field set reads and writes
  /// more simply as typed keys, which is also Splendid's shape, and it is what
  /// makes a corrupt value cost ONE setting rather than all of them.
  ///
  /// ⚠️ DEVICE-GLOBAL, NOT uid-SCOPED. Splendid draws the same line deliberately
  /// — stats and active-game are per-uid; settings, pool and ad-frequency are
  /// device-global — and decision 6 removes cloud sync from scope entirely, so
  /// on-device is the FINAL answer here rather than a first step toward one.
  ///
  /// ⚠️ The `killer_` prefix is HYGIENE, NOT CORRECTNESS, exactly as it is on
  /// `PrefsSeenStateStore.storageKey`: prefs are per-app private storage and the
  /// two apps ship under different bundle ids, so the key spaces are
  /// structurally incapable of colliding even if identical.
  ///
  /// ⭐ PUBLIC SO THE TESTS SEED THE REAL KEYS — the same reason `storageKey` is
  /// public. A test writing its own copy of the string could not catch a rename.
  static const String keyShowErrors = 'killer_setting_show_errors';
  static const String keyTimerVisible = 'killer_setting_timer_visible';
  static const String keySameNumberHighlight =
      'killer_setting_same_number_highlight';
  static const String keyMistakeLimit = 'killer_setting_mistake_limit';
  static const String keyHintBudget = 'killer_setting_hint_budget';
  static const String keyDarkMode = 'killer_setting_dark_mode';
  static const String keyWallpaper = 'killer_setting_wallpaper';

  /// ⚠️ ABSENT MEANS FALSE, WHICH IS WHY NO MIGRATION IS OWED. Every device
  /// that installed before H3 has no such key, and `_bool`'s fallback resolves
  /// that to [GameSettings.defaultTelemetryConsent] — false. An existing player
  /// therefore lands opted OUT rather than being silently opted in, which is the
  /// only defensible reading of a key that was never written.
  static const String keyTelemetryConsent = 'killer_setting_telemetry_consent';

  /// ⚠️ ABSENT MEANS FALSE, WHICH IS WHY NO MIGRATION IS OWED — the same reading
  /// as [keyTelemetryConsent] above. A Remove-Ads purchase is device-global and
  /// per-store-account, restored per device, so it lands here beside the other
  /// device-global settings and NOT in the uid-scoped stores. Every install
  /// that predates the IAP has no such key, and [_bool]'s fallback resolves that
  /// to [GameSettings.defaultRemoveAds] — false, i.e. ads shown. An unpurchased
  /// player lands un-entitled, the only defensible reading of a never-written
  /// key, and the entitlement's fail-open seed (iap_service.dart) matches it.
  static const String keyRemoveAds = 'killer_setting_remove_ads';

  /// Reads the persisted settings, falling back PER FIELD.
  ///
  /// ⛔ A BAD STORED VALUE COSTS ONE DEFAULT AND NEVER THROWS — A DELIBERATE
  /// DIVERGENCE FROM THE PORT SOURCE, NOT AN ACCIDENT OF THE COPY. Splendid's
  /// `load()` calls the typed getters unguarded, and those getters are
  /// `_preferenceCache[key] as T?` — their own doc comments say they throw if
  /// the stored value is not that type — so one legacy or corrupt entry
  /// propagates out of the repository. ⭐ Reading UNTYPED and type-TESTING is
  /// `PrefsSeenStateStore._decode`'s own per-entry idiom (`if (millis is! int)
  /// continue;`), applied one layer out.
  Future<GameSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    return GameSettings(
      showErrors: _bool(prefs, keyShowErrors, GameSettings.defaultShowErrors),
      timerVisible:
          _bool(prefs, keyTimerVisible, GameSettings.defaultTimerVisible),
      sameNumberHighlight: _bool(prefs, keySameNumberHighlight,
          GameSettings.defaultSameNumberHighlight),
      mistakeLimit: _budget(prefs, keyMistakeLimit),
      hintBudget: _budget(prefs, keyHintBudget),
      darkMode: _bool(prefs, keyDarkMode, GameSettings.defaultDarkMode),
      wallpaper:
          _string(prefs, keyWallpaper, GameSettings.defaultWallpaper),
      telemetryConsent: _bool(
        prefs,
        keyTelemetryConsent,
        GameSettings.defaultTelemetryConsent,
      ),
      removeAds: _bool(
        prefs,
        keyRemoveAds,
        GameSettings.defaultRemoveAds,
      ),
    );
  }

  /// Writes all nine.
  ///
  /// ⛔ NOT CLAMPED ON WRITE, AND THAT IS SAFE BECAUSE THE CLAMP IS TOTAL ON
  /// READ. The range has ONE definition, at the read boundary, so whatever
  /// reaches storage, [load] returns a budget inside it. Clamping here as well
  /// would be a second statement of the same rule — the shape this file avoids
  /// everywhere else — and the UI's option set is what stops an out-of-range
  /// write in the first place.
  Future<void> save(GameSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(keyShowErrors, settings.showErrors);
    await prefs.setBool(keyTimerVisible, settings.timerVisible);
    await prefs.setBool(keySameNumberHighlight, settings.sameNumberHighlight);
    await prefs.setInt(keyMistakeLimit, settings.mistakeLimit);
    await prefs.setInt(keyHintBudget, settings.hintBudget);
    await prefs.setBool(keyDarkMode, settings.darkMode);
    await prefs.setString(keyWallpaper, settings.wallpaper);
    await prefs.setBool(keyTelemetryConsent, settings.telemetryConsent);
    await prefs.setBool(keyRemoveAds, settings.removeAds);
  }

  /// ⛔ `prefs.get`, NEVER `prefs.getBool` — see [load]. The untyped read plus an
  /// `is` test is what makes a wrong-typed entry a default rather than a throw.
  static bool _bool(SharedPreferences prefs, String key, bool fallback) {
    final stored = prefs.get(key);
    return stored is bool ? stored : fallback;
  }

  /// ⛔ `prefs.get`, NEVER `prefs.getString` — [_bool]'s rule, one type over.
  /// The typed getter is `_preferenceCache[key] as T?` and throws when the
  /// stored value is not that type, which would cost ALL NINE settings for one
  /// corrupt entry; the untyped read plus an `is` test costs exactly one.
  ///
  /// ⚠️ NO VALIDATION BEYOND THE TYPE, DELIBERATELY. An unrecognised wallpaper
  /// key is not this method's problem: `AppWallpaper.fromStorageKey` is total
  /// and maps anything it does not know to `none`. Checking membership here
  /// would put a second copy of that mapping in this file.
  static String _string(
    SharedPreferences prefs,
    String key,
    String fallback,
  ) {
    final stored = prefs.get(key);
    return stored is String ? stored : fallback;
  }

  /// A stored budget, or the default if it is absent, wrong-typed, or outside
  /// [GameSettings.minBudget] .. [GameSettings.maxBudget].
  ///
  /// ⭐ TOTAL BY CONSTRUCTION: every path returns a value inside the range, so no
  /// caller can receive a budget the UI could not have offered. That is what
  /// makes an unclamped [save] safe.
  static int _budget(SharedPreferences prefs, String key) {
    final stored = prefs.get(key);
    if (stored is! int) return GameSettings.defaultBudget;
    if (stored < GameSettings.minBudget || stored > GameSettings.maxBudget) {
      return GameSettings.defaultBudget;
    }
    return stored;
  }
}
