// The selection screen's mount seam and failure surface — S1b.
//
// Covers docs/SELECTION_SCREEN_DESIGN.md §9's T1 and T8. ⛔ T2-T5 (the derived
// lists, the seeding, the clamp) land with S1c/S1d and T6/T7/T9/T10 with S2 —
// this file grows, it is not final.
//
// ⭐ THE SEAM IS THE SCREEN'S ONE `@visibleForTesting` CONSTRUCTOR PARAMETER: an
// already-built PoolLoader. Supplying it skips BOTH the store load and the real
// asset bundle, so these tests need no `SharedPreferences` binding and no
// `TestWidgetsFlutterBinding.ensureInitialized()` beyond what `testWidgets`
// already does. The loader is built over `AssetPackSource(bundle: <fake>)` — the
// idiom `asset_pack_source_test.dart` established — plus the engine's own
// `InMemorySeenStateStore`.
//
// ⚠️ T1's "no size options, no chips" CLAUSES ARE VACUOUS AT S1b AND ARE KEPT
// ANYWAY. Nothing in the screen renders a SizeOption or a DifficultyChip yet, so
// today they assert an absence that no code could produce. They become
// load-bearing the moment S1c builds the derived rows, which is exactly when a
// regression could put options on screen before `_buckets` resolves. Kept and
// labelled rather than added later, so the pre-resolve state is never the one
// state nobody wrote a test for.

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
/// like a real one; nothing in S1b opens a pack, and `availableBuckets()`
/// deliberately never touches `packId` or `file`.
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
          'fileHash': 'unused-in-s1b',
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

/// The screen under a themed MaterialApp.
Widget host(PoolLoader loader) => MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      home: SelectionScreen(loader: loader),
    );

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

      // Vacuous at S1b, load-bearing at S1c — see the file header.
      expect(find.byType(SizeOption), findsNothing);
      expect(find.byType(DifficultyChip), findsNothing);

      // Play is PRESENT and DISABLED, which is §4.2's stated shape and is what
      // makes this state distinguishable from T8's.
      expect(find.text('Play'), findsOneWidget);
      final play = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(play.onPressed, isNull,
          reason: 'Play renders and is disabled throughout S1; playing is S2');

      expect(tester.takeException(), isNull);
    });

    testWidgets('and still nothing selectable once the map lands',
        (tester) async {
      // The same screen, allowed to resolve. ⛔ THIS IS NOT T2: it asserts that
      // S1b renders no derived rows AT ALL, which is the S1c boundary holding,
      // not that the right chips appear. T2 replaces this when the rows exist.
      await tester.pumpWidget(host(_loaderOver(
        _manifest([('easy', 3, 3), ('medium', 3, 3)]),
      )));
      await tester.pumpAndSettle();

      expect(find.byType(SizeOption), findsNothing);
      expect(find.byType(DifficultyChip), findsNothing);
      final play = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      expect(play.onPressed, isNull);
      expect(tester.takeException(), isNull);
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
