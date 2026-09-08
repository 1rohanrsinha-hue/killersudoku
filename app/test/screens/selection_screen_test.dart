// The selection screen — the mount seam, the failure surface, the derived
// lists, re-validation on a geometry change, and the Play tap through to the
// pushed game. S1b through S2b.
//
// Covers docs/SELECTION_SCREEN_DESIGN.md §9's T1 through T12 — the whole of
// that section's plan for this screen.
//
// ⚠️ TWO LOADER SHAPES LIVE HERE AS OF S2a, DELIBERATELY, AND THE SPLIT IS THE
// POINT. T6 tests the re-entrancy GUARD and needs a serve it can hold open, so
// it uses `_ControlledLoader`. T7 tests the CATCH and needs a real throw, so it
// uses the plain `_loaderOver` — a listed pack absent from the fake bundle makes
// the REAL `serve` throw. A double that threw on demand would be testing the
// double.
//
// ⭐ THE SEAM IS THE SCREEN'S ONE `@visibleForTesting` CONSTRUCTOR PARAMETER: an
// already-built PoolLoader. Supplying it skips BOTH the seen-state store load
// and the real asset bundle. The loader is built over
// `AssetPackSource(bundle: <fake>)` — the idiom `asset_pack_source_test.dart`
// established — plus the engine's own `InMemorySeenStateStore`.
//
// ⛔ BUT THAT SEAM NO LONGER MEANS "NO `SharedPreferences`", AND THIS HEADER
// SAID IT DID UNTIL SET2. The loader seam covers the POOL's store; `_onPlay`
// now reads `GameSettingsStore` on every tap, which is a SECOND and unrelated
// `shared_preferences` consumer that no injected loader can skip — and there is
// no injection seam for it by design (SET1's header: `setMockInitialValues`
// gives a test everything one would have). The `setUp` below is what serves it.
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
import 'package:killer_app/auth/feature_gate.dart';
import 'package:killer_app/persistence/saved_game.dart';
import 'package:killer_app/persistence/saved_game_store.dart';
import 'package:killer_app/pool/asset_pack_source.dart';
import 'package:killer_app/screens/game_screen.dart';
import 'package:killer_app/screens/selection_controls.dart';
import 'package:killer_app/screens/selection_screen.dart';
import 'package:killer_app/screens/settings_screen.dart';
import 'package:killer_app/screens/statistics_screen.dart';
import 'package:killer_app/settings/game_settings_store.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_scope.dart';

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
///
/// ⭐ [ready] IS AN OPTIONAL PARAMETER, NOT A FORKED SECOND DOUBLE — the same
/// rule `pack_fixture.dart` states for its own builders, applied here. T9 and
/// T10 need a serve that RESOLVES so a real `GameScreen` mounts; T6 needs one
/// that HANGS. Two doubles would be two things to keep in step.
class _ControlledLoader extends PoolLoader {
  _ControlledLoader(String manifestText, {this.ready})
      : super(
          source: AssetPackSource(
            bundle: _FakeAssetBundle({
              '${AssetPackSource.assetRoot}manifest.json': manifestText,
            }),
          ),
          seen: InMemorySeenStateStore(),
        );

  /// When non-null, `serve` resolves to this immediately instead of holding.
  final ServedPuzzle? ready;

  int serveCalls = 0;
  final Completer<ServedPuzzle> completer = Completer<ServedPuzzle>();

  @override
  Future<ServedPuzzle> serve({
    required GridConfig config,
    required Difficulty tier,
    required DateTime now,
  }) {
    // ⚠️ COUNTED ON BOTH PATHS — T6's claim is about how many times `serve` was
    // CALLED, which is independent of whether it resolves.
    serveCalls++;
    final canned = ready;
    if (canned != null) return Future<ServedPuzzle>.value(canned);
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

/// A COMPLETE-PARTITION puzzle with a valid solution — what T9/T10 serve.
///
/// ⭐ THE SHAPE IS COPIED FROM `engine/test/pack_fixture.dart`'s `boxValidPuzzle`
/// AND MUST NOT BE SIMPLIFIED. That file is in the engine package and is not
/// reachable from `app/test`, so this is a deliberate small copy rather than an
/// import; everything it needs is exported by `package:killer_engine/engine.dart`
/// and it pulls in nothing else.
///
/// ⛔ DO NOT REPLACE THE BOX-SHIFTED FORMULA WITH A PLAIN CYCLIC LATIN SQUARE
/// (`((r + c) % size) + 1`). That form has valid rows and columns but REPEATING
/// BOXES, and `pack_fixture.dart` records that exact drift having already made a
/// "clean control" assert that an INVALID solution passed. The box-shifted form
/// is derived from `boxRows`/`boxCols`, so it is correct at 6×6 too.
///
/// ⚠️ WHY COMPLETE COVER IS LOAD-BEARING HERE AND NOT FOR [minimalServed]: T9 and
/// T10 mount a REAL `GameScreen`, whose fresh-init runs `cageOutlineRuns` →
/// `validatePerimeter` (which THROWS `StateError`, it does not assert, so it
/// fires regardless of `--enable-asserts`). One cage per row gives each cage a
/// clean 1×N rectangle perimeter — one closed loop, no odd-degree vertex, no
/// degree-4 pinch — and `validatePerimeter` runs PER CAGE, before the dedupe.
///
/// ⚠️ THE SUMS ARE FOLDED FROM THE GRID, NEVER TYPED. A full-row cage sits
/// exactly at both of `Cage`'s boundaries — `cells.length == config.size`, and
/// `sum == minSumFor == maxSumFor` — so a hand-written sum that drifts from the
/// grid throws `FormatException` rather than quietly passing.
KillerPuzzle boxValidPuzzle(GridConfig config) {
  final size = config.size;
  final values = <int>[
    for (int r = 0; r < size; r++)
      for (int c = 0; c < size; c++)
        ((config.boxCols * (r % config.boxRows) + (r ~/ config.boxRows) + c) %
                size) +
            1,
  ];
  return KillerPuzzle(
    config: config,
    cages: <Cage>[
      for (int r = 0; r < size; r++)
        Cage(
          config,
          [for (int c = 0; c < size; c++) (r, c)],
          [for (int c = 0; c < size; c++) values[r * size + c]]
              .fold(0, (a, b) => a + b),
        ),
    ],
    board: Board.empty(config),
    solution: Board.fromList(config, values),
  );
}

/// [boxValidPuzzle] fully revealed EXCEPT one cell — a served puzzle one move
/// from won, which is what T13 needs and T9/T10 must not have.
///
/// ⭐ A SEPARATE BUILDER RATHER THAN A PARAMETER ON [boxValidPuzzle], because
/// the two fixtures answer different questions. That one's board is
/// deliberately EMPTY: T9 and T10 assert on what is HANDED to `GameScreen` and
/// never play it. This one is played to completion.
///
/// ⚠️ EVERY REVEALED CELL ARRIVES AS A GIVEN — `GameScreen` derives `_isGiven`
/// from `!board.isEmpty(r, c)` at mount — so the screen refuses input on all of
/// them and the single blank is the only playable cell. That is what makes the
/// win one tap rather than eighty-one, and it is why the blank must be a cell
/// the fixture left empty rather than one the test clears later.
///
/// ⛔ THE SOLUTION IS NOT RE-DERIVED HERE. It is copied off the fixture's own
/// `solution`, so the board and the solution cannot disagree about the answer —
/// a hand-typed value would be a second source for the one thing the win turns
/// on.
ServedPuzzle nearlySolvedServed(
  GridConfig config, {
  (int, int) blank = const (4, 4),
}) {
  final full = boxValidPuzzle(config);
  final board = full.solution!.copy()..setValue(blank.$1, blank.$2, 0);
  return ServedPuzzle(id: 'test-000000', puzzle: full.copyWith(board: board));
}

/// The screen under a themed MaterialApp.
///
/// ⛔ `userScope` IS PASSED EXPLICITLY, NOT LEFT TO DEFAULT — omitting it makes
/// the screen resolve through `currentUserScope()`, which throws under
/// `flutter_test`. It is the same kind of seam as `loader`, and
/// `test/auth/user_scope_seam_test.dart` asserts the throw directly.
/// ⛔ AND `accountEmail` IS SUPPLIED FOR A REASON THIS SCREEN DOES NOT USE
/// ITSELF: the gear PUSHES `SettingsScreen`, which resolves the signed-in
/// identity in its own `initState`. A test that taps the gear therefore mounts a
/// screen it never constructed, so the value has to thread through the push
/// from here. Omitting it fails only the gear test, which is precisely how easy
/// it is to miss.
Widget host(PoolLoader loader) => MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: SelectionScreen(
        loader: loader,
        userScope: kTestScope,
        accountEmail: kTestAccountEmail,
      ),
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
  // ⛔ REQUIRED AS OF SET2, AND WHAT IT SERVES WAS MEASURED RATHER THAN
  // REASONED. `_onPlay` awaits `GameSettingsStore().load()` before it serves, so
  // with no mock store `SharedPreferences.getInstance()` NEITHER RESOLVES NOR
  // THROWS: the tap parks on the await, `_starting` stays true, and Play never
  // re-enables.
  //
  // ⚠️ IT SERVES THE PRE-SET2 PLAY-TAPPING TESTS, WHICH DO NOT SEED THEMSELVES —
  // T6, T7, T9 and T10. Removing this line fails every one of them: T6 sees
  // `serveCalls == 0`, T9 and T10 find no `GameScreen`, and T7 finds no SnackBar
  // — then, with THAT assertion disabled in a SECOND probe, a null `onPressed`.
  // ⚠️ TWO PROBES, NOT ONE RUN: `expect` short-circuits, so no single run shows
  // both of T7's failures. ⭐ T11 AND T12 ARE INDEPENDENT OF IT — each calls
  // `setMockInitialValues` in its own body, because the STORED VALUES are their
  // subject — so both pass with this line gone.
  //
  // ⛔ AN EARLIER DRAFT OF THIS COMMENT CLAIMED T7 WOULD SILENTLY PASS on a
  // settings failure, producing the same SnackBar and re-enabled Play that
  // §6.2's catch does. MEASURED FALSE: a wedged channel does not throw, so the
  // catch never runs and T7 fails on both of its assertions. Recorded because
  // that false claim was the stated reason this was a `setUp` at all — the real
  // reason is simply that the tests named above tap Play without seeding.
  //
  // The idiom — a file-level `setUp` seeding the mock — is `widget_test.dart`'s.
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // ⛔ THE STATISTICS VIEW IS GATED, SO THE DEFAULT FOR THIS FILE IS THE STATE
    // IN WHICH IT OPENS AT ALL. Under `flutter_test` the real resolver answers
    // `guest` for every test — `FirebaseAuth.instance` is unreachable — which
    // would replace T15's push with a prompt and fail it on the GATE rather
    // than on the navigation it is about.
    //
    // ⚠️ THE GATE'S OWN BEHAVIOUR IS ASSERTED IN T16 BELOW, which overrides
    // this per test. Pinning it open here leaves nothing uncovered.
    debugFeatureAccessOverride = () => FeatureAccess.allowed;
  });

  // ⛔ MODULE-LEVEL STATE — put it back, or every later file's guest-path test
  // silently asserts the allowed path.
  tearDown(() {
    debugFeatureAccessOverride = null;
  });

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
      expect(find.text('Splendid Killer Sudoku'), findsOneWidget);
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
  // T9 — the push (§10 boundary #1)
  //
  // ⚠️ T9/T10 FOLLOW T7 RATHER THAN T8: the play-path tests (T6, T7, T9, T10,
  // and SET2's T11/T12) read in tap order, and T8's mount failure stays last
  // where it has been since this file had no play path at all. Ordering here is
  // presentation only — the runner executes in source order and nothing depends
  // on which. ⛔ THE TOTAL IS DELIBERATELY NOT STATED: this line read "the four
  // play-path tests" until SET2 added two, and a count that must be re-counted
  // on every addition is a stale claim waiting to happen.
  // ══════════════════════════════════════════════════════════════════════════
  group('T9 — pushing the game', () {
    testWidgets('⭐ leaves the selection screen BENEATH, and popping returns',
        (tester) async {
      final loader = _ControlledLoader(
        _manifest([('medium', 3, 3)]),
        ready: ServedPuzzle(
          id: 'test-000000',
          puzzle: boxValidPuzzle(GridConfig.classic9()),
        ),
      );
      await tester.pumpWidget(host(loader));
      await tester.pumpAndSettle();
      expect(selectedTier(tester), Difficulty.medium);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      expect(find.byType(GameScreen), findsOneWidget);

      // ⚠️ `skipOffstage: false` IS REQUIRED, NOT DEFENSIVE PADDING. A completed
      // `MaterialPageRoute` transition leaves the route beneath OFFSTAGE, and
      // the default finder skips offstage widgets — so without this the
      // assertion would fail against perfectly correct code.
      expect(find.byType(SelectionScreen, skipOffstage: false), findsOneWidget);

      // ⛔ THE POP IS WHAT MAKES THIS TEST DISCRIMINATING, AND WITHOUT IT THE
      // TEST WOULD BE VACUOUS: a `pushReplacement` also puts a GameScreen on
      // screen, so the assertions above ALONE pass in the world this test exists
      // to reject. Only popping back to a still-present selection screen
      // separates the two.
      Navigator.of(tester.element(find.byType(GameScreen))).pop();
      await tester.pumpAndSettle();

      expect(find.byType(GameScreen), findsNothing);
      expect(find.byType(SelectionScreen), findsOneWidget,
          reason: '⛔ §10 boundary #1: terminal navigation out of a finished '
              'game is DEFERRED, and that deferral is safe only because the '
              'platform back gesture still finds this screen underneath');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T10 — the tier handed on (§5.3, caller-held)
  // ══════════════════════════════════════════════════════════════════════════
  group('T10 — what GameScreen is handed', () {
    testWidgets('⭐ the difficulty is the tier TAPPED, not the tier seeded',
        (tester) async {
      final loader = _ControlledLoader(
        _manifest([('easy', 3, 3), ('medium', 3, 3), ('hard', 3, 3)]),
        ready: ServedPuzzle(
          id: 'test-000000',
          puzzle: boxValidPuzzle(GridConfig.classic9()),
        ),
      );
      await tester.pumpWidget(host(loader));
      await tester.pumpAndSettle();

      // Seeding lands on medium — see T5.
      expect(selectedTier(tester), Difficulty.medium);

      // ⛔ TAPPING A DIFFERENT TIER IS WHAT MAKES THIS TEST NON-VACUOUS. Against
      // the SEEDED tier it would pass just as well for a screen that hardcoded
      // `Difficulty.medium` on the way through, which is precisely the defect
      // the caller-held tier invites: `ServedPuzzle` carries `{id, puzzle}` and
      // NO tier, so the screen re-supplies what it handed to `serve`, and
      // nothing downstream would notice if it supplied something else.
      await tester.tap(find.byWidgetPredicate(
        (widget) =>
            widget is DifficultyChip && widget.difficulty == Difficulty.hard,
      ));
      await tester.pumpAndSettle();
      expect(selectedTier(tester), Difficulty.hard);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      final game = tester.widget<GameScreen>(find.byType(GameScreen));
      expect(game.difficulty, Difficulty.hard,
          reason: 'the tier is CALLER-HELD (§5.3) — it round-trips through the '
              'screen, not through ServedPuzzle');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T11 — the stored settings reach the pushed game (SET2, §5.3)
  // ══════════════════════════════════════════════════════════════════════════
  group('T11 — what GameScreen is handed: the settings', () {
    testWidgets('⭐ stored NON-DEFAULT values arrive, and are CONSUMED',
        (tester) async {
      // ⛔ ALL THREE DIFFER FROM THEIR DEFAULTS, so no field can pass by
      // coincidence — SET1's own discipline, applied one layer out. Both budgets
      // sit INSIDE `GameSettings.minBudget .. maxBudget` (3..6) deliberately:
      // the clamp is `game_settings_store_test.dart`'s subject, not this one's.
      //
      // ⚠️ SEEDED BEFORE `pumpWidget`, NOT AFTER. `setMockInitialValues` nulls
      // the package's cached instance, so seeding after the screen had already
      // read would be testing a different thing.
      SharedPreferences.setMockInitialValues(<String, Object>{
        GameSettingsStore.keyShowErrors: false,
        GameSettingsStore.keyMistakeLimit: 5,
        GameSettingsStore.keyHintBudget: 4,
      });

      final loader = _ControlledLoader(
        _manifest([('medium', 3, 3)]),
        ready: ServedPuzzle(
          id: 'test-000000',
          puzzle: boxValidPuzzle(GridConfig.classic9()),
        ),
      );
      await tester.pumpWidget(host(loader));
      await tester.pumpAndSettle();
      expect(selectedTier(tester), Difficulty.medium);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      final game = tester.widget<GameScreen>(find.byType(GameScreen));
      expect(game.showErrors, isFalse);
      expect(game.mistakeLimit, 5);
      expect(game.hintBudget, 4);

      // ⭐ AND THEY ARE CONSUMED, NOT MERELY CARRIED. The status table renders
      // `$mistakeCount/$mistakeLimit` and `$hintsRemaining/$hintBudget`, so
      // these two strings are the threaded values having reached the render.
      //
      // ⛔ `4/4` IS THE LOAD-BEARING ONE. `_hintsRemaining` is seeded from
      // `widget.hintBudget` in `initState`, SYNCHRONOUSLY — which is the exact
      // invariant "resolve in `_onPlay`, never load inside `GameScreen`" exists
      // to protect. A screen that loaded its own settings would render `3/3`
      // here on its first frame and correct itself a microtask later, or never.
      expect(find.text('0/5'), findsOneWidget);
      expect(find.text('4/4'), findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T12 — empty prefs land on the DEFAULTS (SET2)
  // ══════════════════════════════════════════════════════════════════════════
  group('T12 — with nothing stored', () {
    testWidgets('the pushed game carries the defaults, not zeroes',
        (tester) async {
      // ⚠️ SEEDED EXPLICITLY EVEN THOUGH `setUp` ALREADY DOES IT. Empty prefs
      // ARE this test's subject, so it owns its own seeding rather than resting
      // on a shared fixture a later edit could change out from under it.
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final loader = _ControlledLoader(
        _manifest([('medium', 3, 3)]),
        ready: ServedPuzzle(
          id: 'test-000000',
          puzzle: boxValidPuzzle(GridConfig.classic9()),
        ),
      );
      await tester.pumpWidget(host(loader));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      // ⚠️ LITERALS, NOT `GameSettings.defaultBudget` — deliberately, and
      // matching `game_settings_store_test.dart`'s own defaults group. The claim
      // is that the SHIPPED screen starts a game at true/3/3; asserting against
      // the constant would restate the store's fallback instead of pinning what
      // the player gets.
      final game = tester.widget<GameScreen>(find.byType(GameScreen));
      expect(game.showErrors, isTrue);
      expect(game.mistakeLimit, 3);
      expect(game.hintBudget, 3);

      // ⛔ THE FAILURE THIS GUARDS IS SILENT AND SEVERE, AND EVERY ASSERTION IN
      // T11 WOULD STILL PASS THROUGH IT: a threading bug that handed over a
      // zero-valued settings object would lose the game on the first digit
      // (`_checkLoss` fires at `_mistakeCount >= 0`) and leave the player with
      // no hints at all.
      expect(find.text('0/3'), findsOneWidget);
      expect(find.text('3/3'), findsOneWidget);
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
      // actionable, and it is selectable because you cannot copy from a device
      // console.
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

  // ══════════════════════════════════════════════════════════════════════════
  // T13 — the settings gear
  //
  // ⚠️ THE FILE-LEVEL `setUp` IS LOAD-BEARING HERE FOR A SECOND REASON. It was
  // added for the Play tap, which reads `GameSettingsStore`; the gear pushes a
  // screen whose `initState` reads the SAME store, so without that seed
  // `SharedPreferences.getInstance()` neither resolves nor throws and the
  // pushed screen parks on its spinner forever.
  // ══════════════════════════════════════════════════════════════════════════
  group('T13 — the settings gear', () {
    testWidgets('renders alongside Play, without displacing it', (tester) async {
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Settings'), findsOneWidget);

      // ⛔ THIS SECOND CLAUSE IS THE POINT OF THE TEST, NOT PADDING. The gear
      // arrived by wrapping the wordmark in a `Row` with an `Expanded`, which
      // is exactly the class of change that can push a later child of the body
      // `Column` out of the tree without failing any assertion about the gear
      // itself. `game_screen.dart` has `kBoardSideAtSE` standing guard over its
      // own header; this screen has no size gate, so Play's continued presence
      // is what stands in for one.
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('⭐ pushes a route named settings, leaving selection BENEATH',
        (tester) async {
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsOneWidget);

      // ⚠️ `skipOffstage: false` FOR T9's REASON — a completed
      // `MaterialPageRoute` transition leaves the route beneath OFFSTAGE, and
      // the default finder skips it.
      expect(find.byType(SelectionScreen, skipOffstage: false), findsOneWidget);

      // ⚠️ READ OFF THE PUSHED ROUTE ITSELF, which T9 had no need to do. The
      // name is not decoration: `_onPlay` names its route `game`, and a pair of
      // named routes is what makes a navigation trace legible.
      final route = ModalRoute.of(tester.element(find.byType(SettingsScreen)));
      expect(route?.settings.name, 'settings');

      // ⛔ THE POP IS WHAT MAKES THIS DISCRIMINATING — T9's argument exactly. A
      // `pushReplacement` would also put a SettingsScreen on screen and satisfy
      // everything above; only popping back to a live selection screen rejects
      // it. And a live selection screen is what lets the NEXT Play tap read
      // what settings just wrote.
      Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(SelectionScreen), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T15 — the statistics action (ST5)
  //
  // ⭐ THE HEADER IS A TWO-ACTION `Row` AS OF ST5, and T13's second clause is
  // what already stands guard over the layout: Play surviving is this screen's
  // stand-in for a size gate. These tests add the action's own behaviour.
  // ══════════════════════════════════════════════════════════════════════════
  group('T15 — the statistics action', () {
    testWidgets('renders before the gear, and displaces neither it nor Play',
        (tester) async {
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Statistics'), findsOneWidget);
      expect(find.byTooltip('Settings'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget, reason: "T13's guard, still");

      // ⭐ SPLENDID'S ORDER, ASSERTED RATHER THAN ASSUMED — its header runs
      // Rules, Statistics, Settings, and dropping the one Killer lacks leaves
      // this pair in that sequence.
      final stats = tester.getTopLeft(find.byTooltip('Statistics')).dx;
      final gear = tester.getTopLeft(find.byTooltip('Settings')).dx;
      expect(stats, lessThan(gear), reason: 'Statistics sits BEFORE Settings');
    });

    testWidgets('⭐ pushes a route named statistics, leaving selection BENEATH',
        (tester) async {
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Statistics'));
      await tester.pumpAndSettle();

      expect(find.byType(StatisticsScreen), findsOneWidget);
      // ⚠️ `skipOffstage: false` — a completed transition leaves the route
      // beneath offstage, and the default finder skips it. T9 and T13's reason.
      expect(find.byType(SelectionScreen, skipOffstage: false), findsOneWidget);

      final route = ModalRoute.of(tester.element(find.byType(StatisticsScreen)));
      expect(route?.settings.name, 'statistics',
          reason: 'named like `game` and `settings` — a navigation trace is '
              'only legible if every route carries one');

      // ⛔ THE POP IS THE DISCRIMINATING HALF, exactly as it is for T13: a
      // `pushReplacement` would also put a StatisticsScreen on screen and
      // satisfy everything above, and only popping back to a live selection
      // screen rejects it.
      Navigator.of(tester.element(find.byType(StatisticsScreen))).pop();
      await tester.pumpAndSettle();

      expect(find.byType(StatisticsScreen), findsNothing);
      expect(find.byType(SelectionScreen), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('⭐ is ENABLED before the pool answers, unlike Play',
        (tester) async {
      // ⛔ THE CONTRAST IS THE TEST. Play is gated on a resolved selection and
      // is disabled in this frame; the statistics action is ungated and is not,
      // which is the gear's enablement rather than Play's.
      //
      // ⚠️ ENABLED IS NOT THE SAME AS ACTIONABLE, AND THE DISTINCTION IS
      // DELIBERATE: `_loader` and `_buckets` land in ONE `setState`, so a tap in
      // this window finds no loader to hand over and the handler early-returns.
      // A no-op beats a control that flickers from disabled to enabled inside a
      // frame nobody sees.
      // ⭐ `pumpWidget` ALONE, NO FURTHER PUMP — T1's mechanism exactly. `_init`
      // has been kicked off and not resolved, so this IS the pre-resolve frame;
      // a second pump would settle past the state under test.
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));

      // ⚠️ FOUND BY ICON, NOT BY TOOLTIP. `find.byTooltip` matches the `Tooltip`
      // the `IconButton` builds internally, so reading it as an `IconButton`
      // throws rather than failing an assertion.
      final stats = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.bar_chart_rounded),
      );
      expect(stats.onPressed, isNotNull,
          reason: 'ungated by _buckets, matching the gear');

      // ⛔ THE HANDLER'S NULL-LOADER EARLY RETURN IS NOT ASSERTED HERE, AND THAT
      // IS A MEASURED LIMIT RATHER THAN AN OVERSIGHT. Dispatching a tap needs a
      // further `await`, and `pumpWidget`'s own await has already flushed the
      // microtasks `_init` resolves on — so the RENDERED frame is pre-resolve
      // (which is what the assertion above reads) while a tap dispatched after
      // it already finds a loader and pushes. An earlier draft asserted the
      // no-op and failed against a real StatisticsScreen.
      //
      // ⚠️ SO THE GUARD'S WINDOW IS NARROWER THAN A FRAME AND IS UNTESTED. It
      // stays because `StatisticsScreen` takes a NON-NULL loader and the field
      // is nullable, which is a type obligation rather than a defensive habit.
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T13 — the win dialog's New Game
  //
  // ⭐ IT LIVES HERE AND NOT IN `game_screen_test.dart`, AND THAT IS THE WHOLE
  // REASON THE GROUP EXISTS RATHER THAN A THIRD WIN TEST OVER THERE. Every mount
  // in that file is `MaterialApp(home: GameScreen(...))`, so `GameScreen` IS the
  // first route and `popUntil(isFirst)` stops on it — the button would pop the
  // dialog, change nothing else, and every assertion available in that harness
  // would pass. A test for an EXIT needs something to exit TO, and T9 already
  // built that stack.
  // ══════════════════════════════════════════════════════════════════════════
  group('T13 — New Game leaves the finished game', () {
    /// Taps Play, then wins with the Hint button, leaving the dialog up.
    ///
    /// ⛔ IT DISABLES ANIMATIONS FIRST, AND THAT IS WHAT KEEPS THE SECOND
    /// `pumpAndSettle` BELOW FROM HANGING. A won game mounts `WinConfetti`, and
    /// confetti-0.8.0's controller re-forwards forever (`_continueAnimation()`
    /// on `completed`; `shouldLoop: false` stops only EMISSION), so the settle
    /// never converges — MEASURED at 60 pumps / 6s simulated.
    /// `game_screen_test.dart`'s file-level `setUp` records the full mechanism,
    /// including why the completion dialog does not save us (`showDialog` pushes
    /// a `PopupRoute`, whose `opaque` is false, so the route beneath stays
    /// ticker-enabled).
    ///
    /// ⚠️ THE DISABLE LIVES IN THIS HELPER, NOT IN A FILE- OR GROUP-LEVEL
    /// `setUp`, because this is the ONLY path in this file that WINS — T9 and
    /// T10 mount a `GameScreen` and never play it (see [nearlySolvedServed]).
    /// The helper is the seam that creates the hazard, so it is the seam that
    /// suppresses it, and a future third winning test here is covered by calling
    /// it.
    ///
    /// ⛔ SET BEFORE THE PLAY TAP — `GameScreen` does not exist until then, so
    /// this is early enough; moving it below the tap would be too late.
    /// ⚠️ AND THE `addTearDown` IS NOT OPTIONAL: the value is per-binding and
    /// persists across tests, and this file has no `tearDown` of its own. T13
    /// being the last group today is declaration order, not a guarantee.
    ///
    /// ⭐ THE HINT BUTTON IS THE WIN, AND IT IS A CHOICE WORTH NAMING. `_onHint`
    /// fills the first empty non-given cell FROM THE SOLUTION and tails straight
    /// into `_checkWin`, so with exactly one blank it wins in a single tap —
    /// no cell selection, no pad tap, and no need for the test to know which
    /// digit belongs there. ⚠️ It spends a hint, which nothing here asserts on;
    /// the default budget is 3 and this takes one.
    Future<void> playToWin(WidgetTester tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hint'));
      await tester.pumpAndSettle();
    }

    _ControlledLoader loader() => _ControlledLoader(
          _manifest([('medium', 3, 3)]),
          ready: nearlySolvedServed(GridConfig.classic9()),
        );

    testWidgets('⭐ pops BOTH the dialog and the game, revealing selection',
        (tester) async {
      await tester.pumpWidget(host(loader()));
      await tester.pumpAndSettle();

      await playToWin(tester);
      expect(find.byType(GameScreen), findsOneWidget,
          reason: 'precondition: the game is mounted');
      expect(find.text('Puzzle solved'), findsOneWidget,
          reason: 'precondition: the win dialog is up');

      // ⚠️ `skipOffstage: false` IS REQUIRED, NOT DEFENSIVE PADDING — T9's
      // reason, and it is load-bearing at THIS line specifically. A completed
      // `MaterialPageRoute` transition leaves the route beneath OFFSTAGE, and
      // the default finder skips offstage widgets, so without it this assertion
      // would fail against perfectly correct code.
      expect(find.byType(SelectionScreen, skipOffstage: false), findsOneWidget,
          reason: 'precondition: the selection screen is still underneath');

      await tester.tap(find.text('New Game'));
      await tester.pumpAndSettle();

      // ⛔ THESE TWO ARE THE WHOLE TEST, AND A DIALOG-DISMISS BUTTON FAILS THE
      // FIRST OF THEM. `popUntil(isFirst)` pops the dialog AND the game; a plain
      // `pop()` pops only the dialog and leaves `GameScreen` mounted on a dead
      // board. An assertion that the DIALOG went away passes in BOTH worlds and
      // would be vacuous — T9's argument, applied to the exit instead of the
      // entrance.
      expect(find.byType(GameScreen), findsNothing,
          reason: '⛔ New Game left the game screen mounted — it dismissed the '
              'dialog instead of navigating');
      expect(find.byType(SelectionScreen), findsOneWidget,
          reason: '⛔ New Game did not land back on the selection screen');
    });

    testWidgets('the dialog shows the frozen elapsed time', (tester) async {
      await tester.pumpWidget(host(loader()));
      await tester.pumpAndSettle();

      await playToWin(tester);
      expect(find.text('Puzzle solved'), findsOneWidget, reason: 'precondition');

      // ⛔ SCOPED TO THE DIALOG, BECAUSE THE HEADER RENDERS `mm:ss` TOO — an
      // unscoped finder would match the header's clock and pass with the
      // dialog's time missing entirely.
      //
      // ⚠️ MATCHED BY SHAPE, NOT BY VALUE. `Stopwatch` reads REAL time under
      // `flutter_test` (the fake clock drives `Timer`, not `Stopwatch`), so the
      // exact reading depends on how long the run took — `00:00` in practice and
      // not guaranteed. The claim under test is that a formatted time is THERE,
      // which is what the format's own test covers the digits of.
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                w.data != null &&
                RegExp(r'^\d{2}:\d{2}$').hasMatch(w.data!),
          ),
        ),
        findsOneWidget,
        reason: '⛔ the completion dialog rendered no elapsed time',
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T14 — THE RESUME AFFORDANCE (persistence commit 5)
  //
  // The screen now reads `SavedGameStore` at mount, offers Resume when a save
  // exists, pushes it back with `resumeFrom`, and clears it when a FRESH game
  // starts so no ghost survives.
  //
  // ⚠️ `_reloadSavedGame` IS ASYNC (`load().then`), so every mount here needs a
  // `pumpAndSettle` before asserting — the button arrives on a later frame than
  // the first paint.
  // ══════════════════════════════════════════════════════════════════════════
  group('T14 — the resume affordance', () {
    /// Writes a real save to the store, the way the shipped save path would.
    ///
    /// ⚠️ [difficulty] DEFAULTS TO THE ORIGINAL LITERAL, so every call that
    /// predates P2 is untouched — only the label tests pass it.
    Future<SavedGame> seedSave(
      GridConfig config, {
      Difficulty difficulty = Difficulty.medium,
    }) async {
      final puzzle = boxValidPuzzle(config);
      final saved = SavedGame(
        puzzle: puzzle,
        difficulty: difficulty,
        board: puzzle.board.copy(),
        notes: [
          for (int r = 0; r < config.size; r++)
            [for (int c = 0; c < config.size; c++) <int>{}],
        ],
        undo: const [],
        redo: const [],
        paused: true,
        mistakeCount: 1,
        hintsRemaining: 2,
        hintsGranted: 0,
        // A save the shipped path would actually write: a game the player has
        // begun, on a board they had not already replayed.
        isReplay: false,
        gameStarted: true,
        elapsedMs: 754321,
      );
      await SavedGameStore(kTestScope).save(saved);
      return saved;
    }

    testWidgets('no save -> no Resume button', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      expect(find.text('Resume'), findsNothing,
          reason: 'nothing to resume, so the affordance must not be offered');
      expect(find.text('Play'), findsOneWidget,
          reason: 'Play is unaffected');
    });

    testWidgets('a save present -> Resume appears', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await seedSave(GridConfig.classic9());

      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget,
          reason: 'Resume is ADDITIVE — it does not replace Play');
    });

    // ══════════════════════════════════════════════════════════════════════
    // P2 — THE LABEL CARRIES THE SAVED PUZZLE'S GEOMETRY AND TIER
    //
    // ⚠️ TWO SEPARATE `Text`s, NOT ONE STRING, so these assert the detail line
    // on its own rather than `textContaining`. The button is `Resume` stacked
    // over `9x9 Easy` — a measured layout, see `_ResumeButton`'s doc comment —
    // and `find.text('Resume')` above still matches exactly, which is why the
    // pre-P2 tests in this group needed no change.
    //
    // ⛔ BOTH GEOMETRIES ARE COVERED. A 9x9-only test would pass against a
    // hardcoded `9x9`, which is precisely the bug worth excluding: the geometry
    // is read from the saved puzzle's own `config`, not from a literal.
    // ══════════════════════════════════════════════════════════════════════
    testWidgets('⭐ the label carries a 9x9 save\'s geometry and tier',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await seedSave(GridConfig.classic9(), difficulty: Difficulty.easy);

      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('9x9 Easy'), findsOneWidget,
          reason: 'the detail line reads the saved geometry and tier');
    });

    testWidgets('⭐ and a 6x6 save reads its own geometry, not a literal',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await seedSave(GridConfig.six(), difficulty: Difficulty.hard);

      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('6x6 Hard'), findsOneWidget,
          reason: 'geometry comes from the saved puzzle, so 6x6 must render as '
              '6x6 — a hardcoded 9x9 would fail here and pass the test above');
      expect(find.text('9x9 Hard'), findsNothing);
    });

    testWidgets('⭐ Resume pushes GameScreen carrying resumeFrom',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final seeded = await seedSave(GridConfig.classic9());

      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();

      expect(find.byType(GameScreen), findsOneWidget);
      final pushed = tester.widget<GameScreen>(find.byType(GameScreen));
      // ⭐ THE DISCRIMINATING ASSERTION. A push that dropped `resumeFrom` would
      // still mount a GameScreen and still look right — it would just silently
      // start a fresh game on the saved puzzle, losing the board.
      expect(pushed.resumeFrom, isNotNull,
          reason: 'the snapshot must ride along, or resume is a fresh game');
      expect(pushed.resumeFrom!.elapsedMs, seeded.elapsedMs);
      expect(pushed.difficulty, Difficulty.medium,
          reason: 'the tier comes from the SNAPSHOT, not the chip selection');
    });

    testWidgets('⛔ a fresh Play CLEARS the stale save', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await seedSave(GridConfig.classic9());
      expect(await SavedGameStore(kTestScope).load(), isNotNull,
          reason: 'precondition: a save exists before Play');

      final loader = _ControlledLoader(
        _manifest([('medium', 3, 3)]),
        ready: ServedPuzzle(
          id: 'test-000000',
          puzzle: boxValidPuzzle(GridConfig.classic9()),
        ),
      );
      await tester.pumpWidget(host(loader));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      // ⛔ WITHOUT THE CLEAR, A GHOST SURVIVES: the player starts a new puzzle
      // and Resume still offers the board they walked away from.
      expect(await SavedGameStore(kTestScope).load(), isNull,
          reason: 'a fresh game discards the previous save');
    });

    testWidgets('a paused dispatch with no store is a no-op', (tester) async {
      // ⛔ THIS EXERCISES ONLY THE NULL-GUARD, AND THE NAME SAYS SO. Every test
      // in this file mounts through `host(loader)`, which takes `_init`'s
      // INJECTED branch — so `PrefsSeenStateStore` is never built and
      // `_seenStore` is null by construction. The store-present flush path is
      // wired but UNEXERCISED in test; it runs only on the production branch,
      // where `_init` builds the store. Recorded in the commit message too.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/lifecycle',
        const StringCodec()
            .encodeMessage(AppLifecycleState.paused.toString()),
        (_) {},
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull,
          reason: 'a lifecycle event with no store must not throw');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // T16 — THE STATISTICS **VIEW**, PER ACCESS TIER
  //
  // ⛔ EVERY CASE HERE FORCES ITS TIER THROUGH `debugFeatureAccessOverride`, AND
  // THAT IS NOW LOAD-BEARING RATHER THAN INCIDENTAL. `resolveFeatureAccess`
  // short-circuits to `allowed` while `requireAuth` is false, so in the SHIPPING
  // configuration the Statistics button opens the screen for everyone, with no
  // prompt and no account. These tests reach the locked states only because the
  // override sits ABOVE that short-circuit.
  //
  // ⚠️ SO READ THIS GROUP AS "WHAT EACH TIER DOES", NOT "WHAT A PLAYER SEES
  // TODAY" — and note it was previously the reverse: a guest was prompted and
  // turned away, which is what made recording-but-never-viewing possible.
  // Recording was never gated (`game_screen.dart` counts a guest's games under
  // `kGuestScope`), so a guest accumulated a stats record they could not open.
  // The short-circuit is what closes that gap.
  //
  // ⭐ THEY ARE KEPT, NOT DELETED, BECAUSE THE TIERS ARE STILL REAL — flipping
  // `requireAuth` back to true makes every one of these the live path again.
  //
  // ⛔ EVERY TEST ASSERTS BOTH SIDES: that the prompt appears AND that
  // `StatisticsScreen` was not pushed. A prompt showing is not the property —
  // the property is that the SCREEN IS UNREACHABLE for that tier, and a test
  // checking only the dialog would pass against a build that showed the prompt
  // over a statistics screen it had already pushed.
  // ══════════════════════════════════════════════════════════════════════════
  group('T16 — the statistics view, per access tier', () {
    testWidgets('⛔ a GUEST gets the sign-in prompt, and NO statistics screen',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Statistics'));
      await tester.pumpAndSettle();

      expect(find.text('Sign in to use statistics'), findsOneWidget);
      expect(find.byType(StatisticsScreen), findsNothing);
    });

    testWidgets('⛔ an UNVERIFIED user gets the VERIFY prompt, not the screen',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.unverified;
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Statistics'));
      await tester.pumpAndSettle();

      // ⛔ THE RESEND PAIR IS THE POINT — verification is not force-enforced
      // anywhere, so this dialog is one of only two places a player can
      // re-trigger the email at all.
      expect(find.text('Resend email'), findsOneWidget);
      expect(find.text("I've verified"), findsOneWidget);
      expect(find.byType(StatisticsScreen), findsNothing);
      // ⭐ THE TWO LOCKED STATES MUST NOT BE INTERCHANGEABLE — telling a
      // signed-in user to "sign in" is the specific bug this line catches.
      expect(find.text('Sign in to use statistics'), findsNothing);
    });

    testWidgets('⭐ a VERIFIED user reaches the screen, with NO prompt',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.allowed;
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Statistics'));
      await tester.pumpAndSettle();

      // ⭐ THE CONTROL. Without it the two above would also pass against a
      // Statistics button that had simply stopped working.
      expect(find.byType(StatisticsScreen), findsOneWidget);
      expect(find.text('Sign in to use statistics'), findsNothing);
      expect(find.text('Resend email'), findsNothing);
    });

    testWidgets('⛔ declining the prompt returns to a WORKING selection screen',
        (tester) async {
      debugFeatureAccessOverride = () => FeatureAccess.guest;
      await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Statistics'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      // ⭐ THE COMPLIANCE POSTURE IN ONE ASSERTION: the gate is a PROMPT, never
      // a wall. Declining must leave the player exactly where they were, with
      // gameplay untouched.
      expect(find.byType(StatisticsScreen), findsNothing);
      expect(find.text('Sign in to use statistics'), findsNothing);
      expect(find.text('Play'), findsOneWidget);
    });
  });
}
