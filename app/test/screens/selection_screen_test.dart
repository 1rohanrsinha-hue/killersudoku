// The selection screen — the mount seam, the failure surface, the derived
// lists, re-validation on a geometry change, and the Play tap. S1b through S2a.
//
// Covers docs/SELECTION_SCREEN_DESIGN.md §9's T1, T2, T3, T4, T5, T6, T7 and
// T8. ⛔ T9/T10 land with S2b, which adds the solution seam and the push — this
// file grows, it is not final.
//
// ⚠️ TWO LOADER SHAPES LIVE HERE AS OF S2a, DELIBERATELY, AND THE SPLIT IS THE
// POINT. T6 tests the re-entrancy GUARD and needs a serve it can hold open, so
// it uses `_ControlledLoader`. T7 tests the CATCH and needs a real throw, so it
// uses the plain `_loaderOver` — a listed pack absent from the fake bundle makes
// the REAL `serve` throw. A double that threw on demand would be testing the
// double.
//
// ⭐ THE SEAM IS THE SCREEN'S ONE `@visibleForTesting` CONSTRUCTOR PARAMETER: an
// already-built PoolLoader. Supplying it skips BOTH the store load and the real
// asset bundle, so these tests need no `SharedPreferences` binding and no
// `TestWidgetsFlutterBinding.ensureInitialized()` beyond what `testWidgets`
// already does. The loader is built over `AssetPackSource(bundle: <fake>)` — the
// idiom `asset_pack_source_test.dart` established — plus the engine's own
// `InMemorySeenStateStore`.
//
// ⭐ T1's "no size options, no chips" CLAUSES ARE LIVE AS OF S1c — they were
// written vacuous at S1b and labelled as such, and the derived rows are what
// made them real. The screen now CAN render both, and the only thing keeping
// them off the pre-resolve frame is the `_buckets != null` gate those clauses
// test. Written before the code that could fail them, which is why the
// pre-resolve state was never the one state nobody had a test for.
//
// ⛔ AND T1's SECOND CASE WAS DELETED AT S1c, NOT LEFT ALONGSIDE T2. It asserted
// that nothing selectable rendered even after the Map landed — true only while
// the rows did not exist. Its own comment named T2 as its replacement; keeping
// both would have left one test asserting the absence of what the other asserts
// the presence of.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/pool/asset_pack_source.dart';
import 'package:killer_app/screens/selection_controls.dart';
import 'package:killer_app/screens/selection_screen.dart';
import 'package:killer_engine/engine.dart';

/// An [AssetBundle] over canned strings.
///
/// Extends [CachingAssetBundle] so only `load` needs implementing; `loadString`
/// comes from the base class and routes through it. Same shape as
/// `asset_pack_source_test.dart`'s, including raising a [FlutterError] for a
/// missing key so a fake read fails the way `rootBundle` really does.
class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this.contents);

  final Map<String, String> contents;

  @override
  Future<ByteData> load(String key) async {
    final text = contents[key];
    if (text == null) {
      throw FlutterError('Unable to load asset: $key');
    }
    return ByteData.sublistView(utf8.encode(text));
  }
}

/// A manifest listing one pack per (geometry, tier) pair given.
///
/// ⚠️ ONLY THE THREE FIELDS `availableBuckets()` READS ARE LOAD-BEARING —
/// `tier`, `boxRows`, `boxCols`. The rest are present so the entry is shaped
/// like a real one; nothing in these tests opens a pack, and
/// `availableBuckets()` deliberately never touches `packId` or `file`.
String _manifest(List<(String tier, int boxRows, int boxCols)> entries) {
  return jsonEncode({
    'manifestFormatVersion': 1,
    'packs': [
      for (final (index, entry) in entries.indexed)
        {
          'packId': 'pack-$index',
          'tier': entry.$1,
          'boxRows': entry.$2,
          'boxCols': entry.$3,
          'count': 1,
          'file': 'packs/pack-$index.json',
          'fileHash': 'unread-here',
        },
    ],
  });
}

/// A loader over a fake bundle carrying [manifestText].
PoolLoader _loaderOver(String manifestText) => PoolLoader(
      source: AssetPackSource(
        bundle: _FakeAssetBundle({
          '${AssetPackSource.assetRoot}manifest.json': manifestText,
        }),
      ),
      seen: InMemorySeenStateStore(),
    );

/// A [PoolLoader] whose `serve` is COUNTED and held open by the test.
///
/// ⭐ IT OVERRIDES `serve` AND NOTHING ELSE. `availableBuckets()` is INHERITED,
/// so the screen's size options and chips still come from a real manifest parse
/// through the same fake bundle every other group uses. A double that faked both
/// would leave T6 asserting against a screen whose selection came from nowhere.
///
/// ⚠️ THE COMPLETER IS WHAT MAKES T6 A REAL TEST. An `async` override with no
/// internal `await` still completes on the next microtask, so without a
/// completer the test would prove that microtasks are fast rather than that
/// `_starting` blocks the second tap. Holding it open keeps the first serve
/// genuinely in flight across both taps.
class _ControlledLoader extends PoolLoader {
  _ControlledLoader(String manifestText)
      : super(
          source: AssetPackSource(
            bundle: _FakeAssetBundle({
              '${AssetPackSource.assetRoot}manifest.json': manifestText,
            }),
          ),
          seen: InMemorySeenStateStore(),
        );

  int serveCalls = 0;
  final Completer<ServedPuzzle> completer = Completer<ServedPuzzle>();

  @override
  Future<ServedPuzzle> serve({
    required GridConfig config,
    required Difficulty tier,
    required DateTime now,
  }) {
    serveCalls++;
    return completer.future;
  }
}

/// The smallest [ServedPuzzle] a held-open serve can be completed with.
///
/// ⚠️ MINIMAL, NOT ABSENT — AND DELIBERATELY NOT A COMPLETE PARTITION. S2a
/// discards whatever `serve` returns and never pushes, so nothing mounts this
/// puzzle and neither `validatePerimeter` nor `coversAllCells` is ever reached.
/// The complete-partition fixture is S2b's requirement, when a real `GameScreen`
/// mounts what was served. This exists only so T6 can complete its completer and
/// leave no future pending at teardown.
ServedPuzzle minimalServed(GridConfig config) => ServedPuzzle(
      id: 'test-000000',
      puzzle: KillerPuzzle(
        config: config,
        cages: [Cage(config, const [(0, 0), (0, 1)], 5)],
        board: Board.empty(config),
      ),
    );

/// The screen under a themed MaterialApp.
Widget host(PoolLoader loader) => MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: SelectionScreen(loader: loader),
    );

/// The tiers actually rendered, IN RENDER ORDER.
///
/// ⚠️ ORDER-PRESERVING ON PURPOSE — `widgetList` walks the tree in child order,
/// so this is what the player sees left-to-right, which is the half of T2 a
/// set-equality assertion would silently drop.
List<Difficulty> renderedTiers(WidgetTester tester) => tester
    .widgetList<DifficultyChip>(find.byType(DifficultyChip))
    .map((chip) => chip.difficulty)
    .toList();

/// The tier the screen seeded, read off the chip that renders selected.
Difficulty? selectedTier(WidgetTester tester) {
  for (final chip in tester.widgetList<DifficultyChip>(
    find.byType(DifficultyChip),
  )) {
    if (chip.selected) return chip.difficulty;
  }
  return null;
}

/// The grid-size option for [size] — the tap target for a geometry switch.
///
/// ⚠️ BY CONFIG, NOT BY POSITION. The options are sorted ascending on size, so
/// an index would encode that ordering a second time and would silently select
/// the wrong geometry the day a third one appears.
Finder sizeOption(int size) => find.byWidgetPredicate(
      (widget) => widget is SizeOption && widget.config.size == size,
    );

/// The grid size the screen seeded, read off the option that renders selected.
int? selectedSize(WidgetTester tester) {
  for (final option in tester.widgetList<SizeOption>(
    find.byType(SizeOption),
  )) {
    if (option.selected) return option.config.size;
  }
  return null;
}

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // T1 — the pre-resolve state (§4.2): pumped, NOT settled
  // ══════════════════════════════════════════════════════════════════════════
  group('T1 — before the pool answers', () {
    testWidgets('renders nothing selectable, Play disabled, and does not throw',
        (tester) async {
      // ⭐ `pumpWidget` ALONE — no `pumpAndSettle`. That is the whole test:
      // `_init`'s future has been kicked off but not resolved, so this is the
      // frame §4.2 describes. Settling here would skip past the state under
      // test and assert nothing.
      await tester.pumpWidget(host(_loaderOver(
        _manifest([('easy', 3, 3), ('medium', 3, 3)]),
      )));

      // The header IS rendered — the absence is of things to CHOOSE, not of the
      // screen.
      expect(find.text('Killer Sudoku'), findsOneWidget);
      expect(find.text('GRID SIZE'), findsOneWidget);
      expect(find.text('DIFFICULTY'), findsOneWidget);

      // ⭐ LIVE AS OF S1c: the screen renders both from `_buckets`, so this is
      // the `_buckets != null` gate holding on the pre-resolve frame — §4.2's
      // actual guarantee, not a placeholder.
      expect(find.byType(SizeOption), findsNothing);
      expect(find.byType(DifficultyChip), findsNothing);

      // Play is PRESENT and DISABLED, which is §4.2's stated shape and is what
      // makes this state distinguishable from T8's.
      expect(find.text('Play'), findsOneWidget);
      final play = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(play.onPressed, isNull,
          reason: 'disabled because `_buckets` has not landed — and as of S2a '
              'that is a real availability guard rather than a hardcoded null');

      expect(tester.takeException(), isNull);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T2 — the derived chip list (§5.1)
  // ══════════════════════════════════════════════════════════════════════════
  group('T2 — the difficulty chips', () {
    testWidgets('are exactly the Map\'s set for the seeded geometry, in '
        'Difficulty.index order', (tester) async {
      // Deliberately NOT in index order in the manifest — the entry order of a
      // manifest is a build artifact, and the sort is the screen's job.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('hard', 3, 3),
        ('easy', 3, 3),
        ('medium', 3, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(renderedTiers(tester),
          [Difficulty.easy, Difficulty.medium, Difficulty.hard],
          reason: 'easiest → hardest, off Difficulty.index, whatever order the '
              'manifest listed them in');
    });

    testWidgets('carry no tier the manifest does not list', (tester) async {
      // ⛔ THE GUARD'S WHOLE POINT. `Difficulty` carries `beginner` and `expert`
      // and the shipped pool has packs for neither, so a chip list that came
      // from the ENUM rather than from the MAP would offer two tiers `serve`
      // throws `StateError` for.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('easy', 3, 3),
        ('medium', 3, 3),
        ('hard', 3, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(renderedTiers(tester), isNot(contains(Difficulty.beginner)));
      expect(renderedTiers(tester), isNot(contains(Difficulty.expert)));
      expect(find.byType(DifficultyChip), findsNWidgets(3));
    });

    testWidgets('follow the SELECTED geometry, not the whole pool',
        (tester) async {
      // 9×9 carries easy+hard; 6×6 carries medium only. The seed picks 9×9, so
      // the chips must be 9×9's two — `buckets[_config]`, never `buckets.values`
      // flattened.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('easy', 3, 3),
        ('hard', 3, 3),
        ('medium', 2, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(renderedTiers(tester), [Difficulty.easy, Difficulty.hard]);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T3 — the derived size options (§5.1)
  // ══════════════════════════════════════════════════════════════════════════
  group('T3 — the grid-size options', () {
    testWidgets('a one-geometry manifest renders exactly ONE option',
        (tester) async {
      // ⛔ THE HARDCODED-PAIR TEST. Splendid writes two `_SizeOption`s into a Row
      // literally; a port that kept that shape renders 6×6 AND 9×9 here and
      // offers a geometry the pool cannot serve.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('easy', 2, 3),
        ('medium', 2, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(find.byType(SizeOption), findsOneWidget);
      expect(tester.widget<SizeOption>(find.byType(SizeOption)).config.size, 6);
    });

    testWidgets('two geometries render both, smallest first', (tester) async {
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('easy', 3, 3),
        ('easy', 2, 3),
      ]))));
      await tester.pumpAndSettle();

      final sizes = tester
          .widgetList<SizeOption>(find.byType(SizeOption))
          .map((option) => option.config.size)
          .toList();
      expect(sizes, [6, 9], reason: 'sorted ascending on size');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T4 — re-validation on a geometry change (§5.2)
  // ══════════════════════════════════════════════════════════════════════════
  group('T4 — switching geometry', () {
    testWidgets('⭐ clamps the tier when the new geometry cannot serve it',
        (tester) async {
      // ⭐ `_preferred`'s SECOND CALL SITE, reached the way a player reaches it.
      // T5 exercises the minimising branch through SEEDING; this reaches it
      // through the SWITCH, and the two call sites are exactly what §4.4's
      // one-rule-stated-once shape exists to keep from disagreeing.
      //
      // 9×9 carries medium alone, so the seed lands on it at the FIRST clause;
      // 6×6 carries easy and hard, so medium is gone after the switch. want =
      // medium (2), easy (1) and hard (3) both at distance 1 — the tie decides.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('medium', 3, 3),
        ('easy', 2, 3),
        ('hard', 2, 3),
      ]))));
      await tester.pumpAndSettle();

      // ⭐ ASSERTED BEFORE THE SWITCH, so this proves the SWITCH CAUSED the
      // change rather than merely describing an end state: a post-only
      // assertion would also pass against a screen that seeded easy and never
      // moved at all.
      expect(selectedTier(tester), Difficulty.medium);

      await tester.tap(sizeOption(6));
      await tester.pumpAndSettle();

      // ⛔ THIS PROVES THE CLAMP HAPPENS, NOT THAT EASIER-ON-A-TIE IS RIGHT —
      // the same honesty label T5 carries. The direction is chosen on
      // principle, and no shipped manifest reaches the tie.
      expect(selectedTier(tester), Difficulty.easy);
    });

    testWidgets('leaves a tier the new geometry DOES carry untouched',
        (tester) async {
      // ⛔ THE CLAMP MUST BE CONDITIONAL ON ABSENCE, AND THE CASE ABOVE CANNOT
      // SHOW THAT. An implementation that re-seeded on every switch — or one
      // that always returned the easiest tier — passes the clamp case and fails
      // here. Both geometries carry hard, so the selection must survive.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('easy', 3, 3),
        ('hard', 3, 3),
        ('easy', 2, 3),
        ('hard', 2, 3),
      ]))));
      await tester.pumpAndSettle();

      // Seeding wants medium, which neither geometry carries, so it clamps to
      // easy on the tie. Tap hard to move OFF the tier a re-seed would land on
      // — without that step "survived" and "re-seeded" are indistinguishable.
      await tester.tap(find.byWidgetPredicate(
        (widget) =>
            widget is DifficultyChip && widget.difficulty == Difficulty.hard,
      ));
      await tester.pumpAndSettle();
      expect(selectedTier(tester), Difficulty.hard);

      await tester.tap(sizeOption(6));
      await tester.pumpAndSettle();

      expect(selectedTier(tester), Difficulty.hard,
          reason: '_preferred returns at its FIRST clause when the new geometry '
              'carries the selected tier — the clamp is conditional on absence');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T5 — the seeded selection (§4.3) and the preference rule (§4.4)
  // ══════════════════════════════════════════════════════════════════════════
  group('T5 — seeding', () {
    testWidgets('picks 9×9 when the pool carries it', (tester) async {
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('medium', 3, 3),
        ('medium', 2, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(selectedSize(tester), 9,
          reason: 'classic9() is a PROBE against the keys — checked, not '
              'assumed, but 9×9 is the flagship when present');
    });

    testWidgets('clamps to the smallest geometry when 9×9 is absent',
        (tester) async {
      // ⛔ THE REASON THE PROBE IS GATED ON `containsKey`. An ungated default of
      // 9×9 would seed a selection this Map cannot serve.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('medium', 2, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(selectedSize(tester), 6);
    });

    testWidgets('picks medium when the geometry carries it', (tester) async {
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('easy', 3, 3),
        ('medium', 3, 3),
        ('hard', 3, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(selectedTier(tester), Difficulty.medium,
          reason: 'preferred() returns at its FIRST clause — the only branch '
              'the shipped symmetric pool ever reaches');
    });

    testWidgets('⭐ clamps toward the EASIER tier on a tie when medium is absent',
        (tester) async {
      // ⭐ THE ONE CASE THAT REACHES §4.4's MINIMISING BRANCH AND ITS TIE-BREAK.
      // want = medium (index 2); easy (1) and hard (3) are both distance 1, so
      // the tie decides — and it must resolve to EASY, because serving a HARDER
      // puzzle than the player chose is the error they cannot recover from
      // without noticing mid-game.
      //
      // ⛔ THIS PASSING PROVES THE CLAMP HAPPENS, NOT THAT EASIER-ON-A-TIE IS
      // RIGHT. The direction is chosen on principle; no shipped configuration
      // exercises it.
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('easy', 3, 3),
        ('hard', 3, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(selectedTier(tester), Difficulty.easy);
    });

    testWidgets('clamps to the NEAREST tier when there is no tie',
        (tester) async {
      // want = medium (2); hard (3) is distance 1, expert (4) is distance 2 —
      // so the minimising branch decides without the tie-break, which is what
      // separates "nearest" from "always the easiest".
      await tester.pumpWidget(host(_loaderOver(_manifest([
        ('hard', 3, 3),
        ('expert', 3, 3),
      ]))));
      await tester.pumpAndSettle();

      expect(selectedTier(tester), Difficulty.hard);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T6 — the re-entrancy guard (§2.3)
  // ══════════════════════════════════════════════════════════════════════════
  group('T6 — double-tapping Play', () {
    testWidgets('⭐ serves EXACTLY ONCE', (tester) async {
      final loader = _ControlledLoader(_manifest([('medium', 3, 3)]));
      await tester.pumpWidget(host(loader));
      await tester.pumpAndSettle();

      // ⚠️ THE SELECTION IS A PRECONDITION, NOT DECORATION. Play is enabled only
      // when the current pair is in the Map, so an unseeded screen would leave
      // the button disabled and `tester.tap` would silently no-op — the test
      // would pass for entirely the wrong reason.
      expect(selectedTier(tester), Difficulty.medium);

      // ⛔ TWO TAPS, NO PUMP BETWEEN THEM, AND THAT IS THE WHOLE TEST. Pumping
      // in between would rebuild the button as disabled, and this would then be
      // asserting that a disabled button ignores taps — a weaker and different
      // claim. Without the pump the tree still holds the ENABLED button, so both
      // taps genuinely reach `_onPlay` and the second one is stopped by
      // `if (_starting) return;` — the guard §2 says works independent of
      // whether the button has re-rendered.
      await tester.tap(find.text('Play'));
      await tester.tap(find.text('Play'));
      await tester.pump();

      expect(loader.serveCalls, 1,
          reason: 'the first tap set `_starting` BEFORE its first await, so the '
              'second returns at the re-entrancy guard');

      // Complete the held-open serve so nothing is left pending at teardown.
      loader.completer.complete(minimalServed(GridConfig.classic9()));
      await tester.pumpAndSettle();
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T7 — the catch (§6.2), on a REAL throw
  // ══════════════════════════════════════════════════════════════════════════
  group('T7 — when serve throws', () {
    testWidgets('⭐ _starting clears, Play re-enables, and a SnackBar shows',
        (tester) async {
      // ⭐ THE PLAIN `_loaderOver`, NOT THE DOUBLE. The manifest lists
      // `packs/pack-0.json` and the fake bundle holds only the manifest, so the
      // REAL `serve` throws when it opens a listed pack — §6.1's genuinely
      // reachable failure, produced through the real code path rather than by a
      // stub that throws on demand.
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();
      expect(selectedTier(tester), Difficulty.medium);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget,
          reason: '§6.2 — one treatment for all three throws, and it is visible');

      final play = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(play.onPressed, isNotNull,
          reason: '⛔ a throw that leaves `_starting` true BRICKS the screen — '
              'Play never re-enables and killing the app is the only recovery');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T8 — the terminal mount-failure surface (§2.2)
  // ══════════════════════════════════════════════════════════════════════════
  group('T8 — when the mount fails', () {
    testWidgets('a malformed manifest renders the error surface',
        (tester) async {
      // `availableBuckets()` throws FormatException on an entry whose `tier` is
      // not a string — one of the two throws §2.2 enumerates, produced here
      // through the real code path rather than by a stub that throws on demand.
      await tester.pumpWidget(host(_loaderOver(jsonEncode({
        'manifestFormatVersion': 1,
        'packs': [
          {'tier': 42, 'boxRows': 3, 'boxCols': 3},
        ],
      }))));
      await tester.pumpAndSettle();

      expect(find.text('The puzzle pool could not be read.'), findsOneWidget);

      // ⛔ AND IT IS NOT T1's STATE. The distinction is the point of the test:
      // a screen that merely never resolved would still show Play, disabled,
      // and would be indistinguishable from "still loading" forever.
      expect(find.text('Play'), findsNothing);
      expect(find.byType(ElevatedButton), findsNothing);

      // ⛔ RETRY-FREE: everything reaching here is a build defect, so there is
      // no button that could help. A retry would promise a recovery that cannot
      // happen.
      expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('a missing manifest renders the error surface too',
        (tester) async {
      // The other §2.2 throw: the bundle has no manifest at all, which is what
      // a broken `assets:` declaration produces. The fake bundle raises the same
      // FlutterError rootBundle does.
      await tester.pumpWidget(host(PoolLoader(
        source: AssetPackSource(bundle: _FakeAssetBundle(const {})),
        seen: InMemorySeenStateStore(),
      )));
      await tester.pumpAndSettle();

      expect(find.text('The puzzle pool could not be read.'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('the failure is shown, not swallowed', (tester) async {
      // ⭐ THE CAUSE REACHES THE SCREEN. §2.2's surface exists so a mount
      // failure is visible instead of leaving the player looking at controls
      // that never arrive; showing the thrown object is what makes it
      // actionable, and `main_g3_debug.dart` gives the reason it is selectable.
      await tester.pumpWidget(host(_loaderOver(jsonEncode({
        'manifestFormatVersion': 1,
        'packs': [
          {'tier': 'easy', 'boxRows': 'three', 'boxCols': 3},
        ],
      }))));
      await tester.pumpAndSettle();

      expect(find.byType(SelectableText), findsOneWidget);
      final shown = tester.widget<SelectableText>(find.byType(SelectableText));
      expect(shown.data, contains('boxRows'),
          reason: 'the thrown FormatException names the offending field, and '
              'that string is the whole diagnosis');
    });
  });
}
