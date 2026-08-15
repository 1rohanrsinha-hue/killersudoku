import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/pool/asset_pack_source.dart';
import 'package:killer_app/screens/statistics_screen.dart';
import 'package:killer_app/stats/stats_store.dart';
import 'package:killer_engine/engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_scope.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE STATISTICS SCREEN — ST4, designed in docs/STATS_SCREEN_DESIGN.md §3.
//
// ⛔ EVERY TEST DRIVES A FAKE MANIFEST, NEVER THE SHIPPED BUNDLE.
// `app/test/pool/available_buckets_bundle_test.dart` already pins the real
// manifest to exactly six buckets and asserts beginner/expert are absent on both
// geometries; re-asserting that through the widget layer would be a second,
// weaker copy of a claim the pool tests own (design §7).
//
// ⚠️ THE THREE DOUBLES BELOW ARE DUPLICATED, DELIBERATELY. `_FakeAssetBundle`
// already exists in `selection_screen_test.dart` AND in
// `asset_pack_source_test.dart`, so duplication is this suite's established
// pattern rather than a lapse; extracting them would widen this commit into two
// test files it otherwise does not touch. Extraction stays available as its own
// later commit.
// ═══════════════════════════════════════════════════════════════════════════

/// An [AssetBundle] over canned strings.
///
/// ⚠️ ONLY `load` IS OVERRIDDEN, MATCHING THE TWO EXISTING COPIES.
/// `CachingAssetBundle.loadString` routes through `load`, so overriding both
/// would be two entry points to keep in step. The [FlutterError] on a missing
/// key is deliberate too: a fake read fails the way `rootBundle` really does.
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

PoolLoader _loaderOver(String manifestText) => PoolLoader(
      source: AssetPackSource(
        bundle: _FakeAssetBundle({
          '${AssetPackSource.assetRoot}manifest.json': manifestText,
        }),
      ),
      seen: InMemorySeenStateStore(),
    );

/// A loader whose `availableBuckets()` the test holds open on a gate.
///
/// ⭐ IT EXISTS BECAUSE THE PRE-RESOLVE BRANCH IS OTHERWISE UNREACHABLE, AND
/// THAT WAS MEASURED RATHER THAN GUESSED: with a plain fake bundle the manifest
/// read completes on a microtask, so the very first `pump()` already renders the
/// table and a "not settled" assertion fails against real rows. Holding the
/// future open is what makes the branch observable — the same reasoning
/// `selection_screen_test.dart`'s `_ControlledLoader` records for `serve`, that
/// an `async` override with no internal `await` still completes immediately.
///
/// ⛔ IT OVERRIDES `availableBuckets` AND NOTHING ELSE, so once released the
/// screen renders from a REAL manifest parse through the same fake bundle every
/// other test uses.
class _HeldLoader extends PoolLoader {
  _HeldLoader(String manifestText)
      : super(
          source: AssetPackSource(
            bundle: _FakeAssetBundle({
              '${AssetPackSource.assetRoot}manifest.json': manifestText,
            }),
          ),
          seen: InMemorySeenStateStore(),
        );

  final Completer<void> gate = Completer<void>();

  @override
  Future<Map<GridConfig, Set<Difficulty>>> availableBuckets() async {
    await gate.future;
    return super.availableBuckets();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  // ⛔ `userScope` EXPLICIT, NEVER DEFAULTED — and here it must also MATCH the
  // scope the seeding calls below write under, or the screen would read an
  // empty account and every populated-row assertion would go vacuous.
  Widget host(PoolLoader loader) => MaterialApp(
        home: StatisticsScreen(loader: loader, userScope: kTestScope),
      );

  /// Every difficulty label the table is currently rendering, top to bottom.
  ///
  /// ⭐ READ OFF THE TREE IN PAINT ORDER, which is what makes the ordering
  /// assertions real: a set-membership check would pass whatever order the
  /// screen happened to emit.
  List<String> tierLabels(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data)
      .whereType<String>()
      .where((s) => const {
            'Beginner',
            'Easy',
            'Medium',
            'Hard',
            'Expert',
          }.contains(s))
      .toList();

  // ────────────────────────────────────────────────────────────────────────
  // 1-4: THE ROWS ARE DERIVED, AND ORDERED
  // ────────────────────────────────────────────────────────────────────────

  testWidgets('1 - rows come from the manifest, and only those', (tester) async {
    await tester.pumpWidget(host(_loaderOver(_manifest([
      ('medium', 3, 3),
      ('hard', 3, 3),
    ]))));
    await tester.pumpAndSettle();

    expect(tierLabels(tester), ['Medium', 'Hard']);
    expect(find.text('9×9'), findsOneWidget);
    expect(find.text('6×6'), findsNothing, reason: 'no such bucket');
  });

  testWidgets('2 - geometries render smallest first', (tester) async {
    // ⚠️ THE 9x9 ENTRY IS LISTED FIRST ON PURPOSE, so a screen that preserved
    // manifest order would fail this.
    await tester.pumpWidget(host(_loaderOver(_manifest([
      ('medium', 3, 3),
      ('medium', 2, 3),
    ]))));
    await tester.pumpAndSettle();

    final six = tester.getTopLeft(find.text('6×6')).dy;
    final nine = tester.getTopLeft(find.text('9×9')).dy;
    expect(six, lessThan(nine),
        reason: 'geometries ascend on size (SELECTION_SCREEN_DESIGN.md §5.1)');
  });

  testWidgets('3 - tiers render in Difficulty.index order, not manifest order',
      (tester) async {
    await tester.pumpWidget(host(_loaderOver(_manifest([
      ('hard', 3, 3),
      ('easy', 3, 3),
      ('medium', 3, 3),
    ]))));
    await tester.pumpAndSettle();

    // ⭐ THE MANIFEST ORDER IS hard, easy, medium — DELIBERATELY SCRAMBLED. A
    // screen that rendered `Set` iteration order would not produce this.
    expect(tierLabels(tester), ['Easy', 'Medium', 'Hard']);
  });

  testWidgets('4 - the six shipped buckets render no Beginner and no Expert',
      (tester) async {
    await tester.pumpWidget(host(_loaderOver(_manifest([
      ('easy', 2, 3),
      ('medium', 2, 3),
      ('hard', 2, 3),
      ('easy', 3, 3),
      ('medium', 3, 3),
      ('hard', 3, 3),
    ]))));
    await tester.pumpAndSettle();

    expect(tierLabels(tester),
        ['Easy', 'Medium', 'Hard', 'Easy', 'Medium', 'Hard']);
    // ⛔ CORRECT BEHAVIOUR AND A REAL DIFFERENCE FROM THE PORT SOURCE, which
    // always drew nine rows. The pool lists no packs for either tier, so neither
    // is a key in the Map and neither becomes a row.
    expect(find.text('Beginner'), findsNothing);
    expect(find.text('Expert'), findsNothing);
  });

  // ────────────────────────────────────────────────────────────────────────
  // 5-7: WHAT A RECORD RENDERS AS  (P1 E14's rendering half)
  // ────────────────────────────────────────────────────────────────────────

  testWidgets('5 - a zero record renders a dash in every data cell',
      (tester) async {
    await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
    await tester.pumpAndSettle();

    // Played, Success and Best Time are all em-dashes; the header and the tier
    // label are the only other text.
    expect(find.text('—'), findsNWidgets(3),
        reason: 'E14: never played renders as absence, not as zero');
    expect(find.text('0%'), findsNothing);
  });

  testWidgets(
      '6 ⭐ started-but-never-completed renders its count and 0%, NOT a dash',
      (tester) async {
    await StatsStore(kTestScope).recordGameStarted(9, Difficulty.medium);
    await StatsStore(kTestScope).recordGameStarted(9, Difficulty.medium);

    await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
    await tester.pumpAndSettle();

    // ⭐ E14's BOTH-FACTS DISTINCTION, WHICH IS THE WHOLE BAR. "Never played"
    // and "played and never finished" are different facts and must not collapse
    // onto one another: this row has a real Played count and a real 0%, where
    // test 5's row has dashes for both.
    expect(find.text('2'), findsOneWidget, reason: 'Played');
    expect(find.text('0%'), findsOneWidget, reason: 'Success, a real zero');
    expect(find.text('—'), findsOneWidget,
        reason: 'only Best Time is absent — nothing was completed');
  });

  testWidgets('7 - a stored best time renders as mm:ss', (tester) async {
    await StatsStore(kTestScope).recordGameStarted(9, Difficulty.medium);
    await StatsStore(kTestScope).recordGameCompleted(
        9, Difficulty.medium, const Duration(seconds: 754));

    await tester.pumpWidget(host(_loaderOver(_manifest([('medium', 3, 3)]))));
    await tester.pumpAndSettle();

    expect(find.text('12:34'), findsOneWidget, reason: '754s = 12m 34s');
    expect(find.text('1'), findsOneWidget, reason: 'Played');
    expect(find.text('100%'), findsOneWidget, reason: 'Success');
  });

  // ────────────────────────────────────────────────────────────────────────
  // 8: THE PRE-RESOLVE BRANCH
  // ────────────────────────────────────────────────────────────────────────

  testWidgets('8 - before the buckets resolve: no rows, and nothing throws',
      (tester) async {
    // ⚠️ THE GATE IS THE TEST. A plain fake resolves within the first pump, so
    // without holding the future open this asserts against a fully rendered
    // table and fails — see `_HeldLoader`. The state is unreachable in practice
    // at M2's 0.9 ms and still reachable in principle, which is why it is
    // rendered deliberately rather than left undefined.
    final loader = _HeldLoader(_manifest([('medium', 3, 3)]));
    await tester.pumpWidget(host(loader));
    await tester.pump();

    expect(tierLabels(tester), isEmpty);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);

    loader.gate.complete();
    await tester.pumpAndSettle();
    expect(tierLabels(tester), ['Medium'], reason: 'and it resolves');
  });
}
