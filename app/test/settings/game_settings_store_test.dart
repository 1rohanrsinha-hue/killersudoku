import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/app_background.dart';
import 'package:killer_app/screens/game_screen.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE DURABLE GAME-SETTINGS STORE — SET1.
//
// House test pattern, matching `seen_state_store_prefs_test.dart`: bind first,
// then `SharedPreferences.setMockInitialValues` to control the stored bytes.
// Nothing is injected into the store — its async seam is `getInstance()`, and
// the mock gives a test everything an injection seam would have.
//
// ⚠️ WHAT setMockInitialValues DOES NOT PROVE, carried over from that file so no
// one reads more into a green run than is there: it does NOT prove that a real
// device persists these keys across process death. It proves the read/write
// contract and that the store goes through the `shared_preferences` API
// correctly. The legacy API also caches in memory, so a "second store" round
// trip travels through the prefs layer rather than through platform storage.
// On-device durability is a device check, not a `flutter test` one.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('defaults', () {
    test('empty prefs yield the documented defaults', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final settings = await GameSettingsStore().load();
      expect(settings.showErrors, isTrue);
      expect(settings.mistakeLimit, 3);
      expect(settings.hintBudget, 3);
    });

    test('⭐ and they are GameScreen\'s constructor defaults, not merely equal '
        'to the constants beside them', () async {
      // ⛔ THE SPLIT-BRAIN RULE, PINNED AGAINST THE REAL WIDGET. The store's
      // fallbacks and `GameScreen`'s constructor defaults are two independent
      // declarations of one fact, and a literal-vs-literal assertion here would
      // pass just as happily after one of them drifted. So the widget itself is
      // constructed and asked.
      //
      // ⚠️ CONSTRUCTED, NEVER PUMPED — deliberately. A `GameScreen` object is
      // just its fields until it is mounted; nothing here runs `initState`, so
      // the single-cell cage below never has to satisfy `_checkWin`'s
      // `coversAllCells` assert. That assert is a real guard on the play path
      // and this test is not on it.
      final config = GridConfig.six();
      final puzzle = KillerPuzzle(
        config: config,
        cages: [Cage(config, const [(0, 0)], 1)],
        board: Board.empty(config),
      );
      final screen = GameScreen(
        puzzle: puzzle,
        solution: Board.empty(config),
        difficulty: Difficulty.easy,
      );

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final settings = await GameSettingsStore().load();

      expect(settings.showErrors, screen.showErrors);
      expect(settings.mistakeLimit, screen.mistakeLimit);
      expect(settings.hintBudget, screen.hintBudget);
    });

    // ══════════════════════════════════════════════════════════════════════
    // P6 — THE DEFAULT WALLPAPER, AND THE HALF THAT MATTERS MORE
    //
    // ⛔ THE SECOND TEST IS THE LOAD-BEARING ONE. Changing a default is only
    // safe because the default applies to NOTHING that already has a stored
    // value — so a test that pinned the fresh-install key alone would pass just
    // as happily against a store that stomped every existing player's choice on
    // the next launch. The pair is what makes the change reviewable.
    // ══════════════════════════════════════════════════════════════════════
    test('⭐ a FRESH install opens DARK on the MOUNTAIN LAKE wallpaper',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final settings = await GameSettingsStore().load();

      // ⛔ BOTH HALVES OF THE DEFAULT APPEARANCE, ASSERTED TOGETHER, BECAUSE
      // THEY ONLY MAKE SENSE TOGETHER. This test read "a FRESH install opens on
      // charcoal ribbon" and pinned the wallpaper alone. Under P6 the app
      // rendered dark ONLY as a side effect of that wallpaper forcing
      // `themeMode: ThemeMode.dark` through `main.dart`'s override, while
      // `defaultDarkMode` still said light. Turning the wallpaper off without
      // the theme flip would have opened every new install LIGHT — so the pair
      // is the bar, and pinning either alone would let that regression through.
      //
      // ⚠️ THE WALLPAPER HALF READ `'none'` AND NOW READS `'mountain_lake'`.
      // The `'none'` default existed because wallpapers were gated on
      // sign-in-and-verification, so a defaulted-on wallpaper would have been
      // stripped at launch for most first-run users. That gate is gone —
      // `resolveFeatureAccess` short-circuits to `allowed` while `requireAuth`
      // is false — so a defaulted wallpaper is now actually displayed. ⛔ THE
      // THEME HALF IS UNCHANGED AND MUST STAY PINNED: the pair is still the
      // bar, and the P6 regression it guards against is unrelated to which
      // wallpaper is chosen.
      expect(settings.darkMode, isTrue);
      expect(settings.wallpaper, 'mountain_lake');

      // ⛔ THE KEY MUST RESOLVE TO A REAL ENUM VALUE, NOT MERELY MATCH A STRING.
      // `fromStorageKey` is TOTAL — an unrecognised key silently becomes
      // `none`.
      //
      // ⭐ AND THIS GUARD IS STRONG AGAIN, WHICH IS THE INVERSE OF WHAT IT SAID
      // A MOMENT AGO. Under the `'none'` default the clause here read *"THAT
      // GUARD IS WEAKER HERE THAN IT WAS FOR CHARCOAL … `none` is exactly what
      // a typo also produces, so this line can no longer catch one."* True then,
      // false now: a typo in `defaultWallpaper` resolves to `none`, which is no
      // longer the expected value, so this line catches a misspelt constant
      // that the literal assertion above would also catch — but independently,
      // through the enum round trip the app actually performs.
      expect(AppWallpaper.fromStorageKey(settings.wallpaper),
          AppWallpaper.mountainLake);
      expect(settings.wallpaper, GameSettings.defaultWallpaper);
      expect(settings.darkMode, GameSettings.defaultDarkMode);
    });

    test('⛔ and a STORED appearance is never overridden by the new defaults',
        () async {
      // ⛔ THE CASE LIST CHANGED WITH THE DEFAULT, AND THAT IS THE WHOLE VALUE
      // OF THIS TEST. It looped `['starry_lake', 'none']` because under P6
      // `none` was the value "most likely to be mistaken for no value stored".
      // Now that `none` IS the default, that case asserts nothing — it passes
      // whether the stored value survives or is stomped.
      //
      // ⭐ `charcoal_ribbon` REPLACES IT AS THE LOAD-BEARING CASE: it is the
      // PREVIOUS default, so it is what sits in prefs on every device that
      // installed during P6 and never opened the picker. If the fresh-install
      // guard were wrong, those are precisely the players who would lose their
      // background on upgrade.
      for (final stored in const ['starry_lake', 'charcoal_ribbon']) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          GameSettingsStore.keyWallpaper: stored,
        });

        final settings = await GameSettingsStore().load();
        expect(settings.wallpaper, stored,
            reason: 'a stored "$stored" must survive the default change — this '
                'is what makes the new default a fresh-install-only change');
      }
    });

    test('⛔ and a STORED darkMode=false survives the dark default', () async {
      // ⭐ THE THEME HALF OF THE SAME GUARANTEE, AND IT NEEDS ITS OWN CASE
      // BECAUSE `false` IS THE VALUE THAT LOOKS LIKE AN ABSENT KEY. `_bool`
      // returns the stored value whenever one is a bool, so an explicit false
      // must beat a true default — a player who deliberately chose light keeps
      // light. A `_bool` rewritten to treat falsey-or-missing alike would pass
      // every other test in this file and fail here.
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyDarkMode: false,
      });

      final settings = await GameSettingsStore().load();
      expect(settings.darkMode, isFalse,
          reason: 'an explicitly stored light preference must survive the '
              'default flip to dark');
    });
  });

  group('persistence', () {
    test('⭐ save -> a SECOND store instance reads it back', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      await GameSettingsStore().save(
        const GameSettings(
          showErrors: false,
          mistakeLimit: 5,
          hintBudget: 6,
        ),
      );

      // ⚠️ A "SECOND INSTANCE" IS A WEAKER DISTINCTION HERE THAN IT IS FOR
      // `PrefsSeenStateStore`, and saying so keeps the test honest: that store
      // is resident, so a second instance proves the blob was actually written,
      // whereas this one is stateless and re-reads on every `load()`. What this
      // genuinely pins is that `save` and `load` agree on the keys AND the
      // types — which is exactly the pair that can drift.
      final reloaded = await GameSettingsStore().load();
      expect(reloaded.showErrors, isFalse);
      expect(reloaded.mistakeLimit, 5);
      expect(reloaded.hintBudget, 6);

      // The keys are asserted directly as well, so a rename that moved BOTH
      // sides together — invisible to the round trip above — still fails.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(GameSettingsStore.keyShowErrors), isFalse);
      expect(prefs.getInt(GameSettingsStore.keyMistakeLimit), 5);
      expect(prefs.getInt(GameSettingsStore.keyHintBudget), 6);
    });

    test('every field round-trips at a NON-default value', () async {
      // Each value differs from its default, so a field silently falling back
      // to the default cannot pass by coincidence.
      SharedPreferences.setMockInitialValues(<String, Object>{});

      const written = GameSettings(
        showErrors: false,
        mistakeLimit: 4,
        hintBudget: 5,
      );
      await GameSettingsStore().save(written);
      final read = await GameSettingsStore().load();

      expect(read.showErrors, written.showErrors);
      expect(read.mistakeLimit, written.mistakeLimit);
      expect(read.hintBudget, written.hintBudget);
    });
  });

  group('the budget clamp', () {
    // A stored budget outside the range is the corrupt-or-legacy-pref path: the
    // UI can only ever offer 3..6, so these values reach storage by a schema
    // change or a bad write, never by a tap.
    for (final bad in <int>[-1, 0, 2, 7, 99]) {
      test('$bad falls back to the default', () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          GameSettingsStore.keyMistakeLimit: bad,
          GameSettingsStore.keyHintBudget: bad,
        });

        final settings = await GameSettingsStore().load();
        expect(settings.mistakeLimit, GameSettings.defaultBudget);
        expect(settings.hintBudget, GameSettings.defaultBudget);
      });
    }

    test('the endpoints of the range SURVIVE', () async {
      // ⛔ The companion to the cases above, and it is what stops the clamp from
      // passing them by being too aggressive: a clamp that rejected everything
      // would satisfy every out-of-range test in this group.
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyMistakeLimit: GameSettings.minBudget,
        GameSettingsStore.keyHintBudget: GameSettings.maxBudget,
      });

      final settings = await GameSettingsStore().load();
      expect(settings.mistakeLimit, GameSettings.minBudget);
      expect(settings.hintBudget, GameSettings.maxBudget);
    });
  });

  group('a wrong-typed value must never throw', () {
    test('it costs that ONE setting its default, and no more', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        // Each key holds a type its reader does not expect.
        GameSettingsStore.keyShowErrors: 'not a bool',
        GameSettingsStore.keyMistakeLimit: 'not an int',
        // ⭐ The third is left WELL-FORMED on purpose: per-field tolerance means
        // a bad neighbour must not cost this one its stored value. A
        // whole-record fallback would pass every other assertion here.
        GameSettingsStore.keyHintBudget: 5,
      });

      final settings = await GameSettingsStore().load();
      expect(settings.showErrors, GameSettings.defaultShowErrors);
      expect(settings.mistakeLimit, GameSettings.defaultBudget);
      expect(settings.hintBudget, 5);
    });

    test('⭐ and the premise the divergence rests on is real: the TYPED getter '
        'throws on the same data', () async {
      // ⛔ THIS PINS WHY `load()` READS UNTYPED. Splendid's repository calls the
      // typed getters unguarded; if they merely returned null on a type
      // mismatch, the tolerance in `load()` would be dead code and this
      // divergence from the port source would be unjustified. They do not.
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyMistakeLimit: 'not an int',
      });

      final prefs = await SharedPreferences.getInstance();
      expect(
        () => prefs.getInt(GameSettingsStore.keyMistakeLimit),
        throwsA(isA<TypeError>()),
      );
    });
  });

  group('copyWith', () {
    test('changes one field and preserves the others', () {
      const original = GameSettings(
        showErrors: false,
        mistakeLimit: 4,
        hintBudget: 5,
      );

      final errors = original.copyWith(showErrors: true);
      expect(errors.showErrors, isTrue);
      expect(errors.mistakeLimit, 4);
      expect(errors.hintBudget, 5);

      final mistakes = original.copyWith(mistakeLimit: 6);
      expect(mistakes.showErrors, isFalse);
      expect(mistakes.mistakeLimit, 6);
      expect(mistakes.hintBudget, 5);

      final hints = original.copyWith(hintBudget: 3);
      expect(hints.showErrors, isFalse);
      expect(hints.mistakeLimit, 4);
      expect(hints.hintBudget, 3);

      // ⚠️ `copyWith` TAKES NULLABLE PARAMETERS, SO IT CANNOT SET A FIELD TO
      // null — which is fine here because no field is nullable, and is stated so
      // nobody reaches for it expecting a clear.
      final unchanged = original.copyWith();
      expect(unchanged.showErrors, isFalse);
      expect(unchanged.mistakeLimit, 4);
      expect(unchanged.hintBudget, 5);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // H3 — the telemetry-consent field
  // ══════════════════════════════════════════════════════════════════════════
  group('telemetry consent (H3)', () {
    test('⛔ defaults to FALSE, both as a constructor default and as the '
        'fallback a device with no stored key gets', () async {
      // Both halves matter and they are two independent declarations of one
      // rule: the constructor default is what a caller building a GameSettings
      // by hand receives, the load fallback is what every device that installed
      // before H3 receives. Asserting only one would let the other drift.
      expect(const GameSettings().telemetryConsent, isFalse);

      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect((await GameSettingsStore().load()).telemetryConsent, isFalse);
    });

    test('⭐ a stored TRUE is read back as TRUE — the precondition that makes '
        'the default-false assertion mean anything', () async {
      // ⛔ THE TRUE BRANCH, ASSERTED FIRST AND ON PURPOSE. Without it, "absent
      // reads false" would pass exactly as well if the field were hardcoded
      // false and the decode never consulted storage at all. This is the
      // non-vacuity check for the test above, not a separate feature.
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyTelemetryConsent: true,
      });
      expect((await GameSettingsStore().load()).telemetryConsent, isTrue);

      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyTelemetryConsent: false,
      });
      expect((await GameSettingsStore().load()).telemetryConsent, isFalse);
    });

    test('round-trips through save, under its own key', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await GameSettingsStore().save(
        const GameSettings(telemetryConsent: true),
      );

      expect((await GameSettingsStore().load()).telemetryConsent, isTrue);

      // The key is asserted directly as well, so a rename that moved BOTH sides
      // together — invisible to the round trip above — still fails. Same
      // reasoning as the persistence group's own key assertions.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(GameSettingsStore.keyTelemetryConsent), isTrue);
    });

    test('⛔ a wrong-typed stored value costs the default and never throws — '
        'and it fails CLOSED', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyTelemetryConsent: 'yes',
        GameSettingsStore.keyShowErrors: false,
      });

      final loaded = await GameSettingsStore().load();
      // ⭐ THE DIRECTION MATTERS HERE IN A WAY IT DOES NOT FOR THE OTHER FIELDS.
      // A corrupt wallpaper costs a plain background; a corrupt consent value
      // resolving to TRUE would start collecting telemetry nobody agreed to.
      // The default being false is what makes the tolerant decode safe for this
      // field specifically.
      expect(loaded.telemetryConsent, isFalse);
      // And it costs exactly ONE field: the sibling survives the corrupt entry,
      // which is the whole point of the untyped read plus an `is` test.
      expect(loaded.showErrors, isFalse);
    });
  });
}
