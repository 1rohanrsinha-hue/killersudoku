import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/pool/asset_pack_source.dart';
import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE AVAILABILITY GUARD, AGAINST THE SHIPPED POOL — T9/T10/T11.
//
// docs/AVAILABLE_BUCKETS_DESIGN.md §7's real-bundle rows. T1–T8 live in
// engine/test/pool_loader_test.dart group 11 and run against a synthetic
// in-memory manifest; these three are the only ones that ask what the packs
// committed at `e628b2e` actually claim to hold.
//
// ⛔ A SEPARATE FILE FROM pool_loader_bundle_test.dart, BY THAT FILE'S OWN
// RULE. Its header records that it was split from asset_pack_source_test.dart
// because "crowding it with an unrelated subject makes it likelier that
// someone edits it for the wrong reason", and its subject is the `s` wiring —
// named in its group and in its own "what this does not test" section. The
// subject HERE is which (geometry, tier) pairs can be served at all.
//
// ⚠️ AND ITS COST NOTE DOES NOT CARRY OVER. That file picks 6×6 medium to read
// 8 asset files instead of 81. `availableBuckets()` opens ZERO pack files — the
// manifest answers it alone — so there is no cheap bucket here and no choice to
// justify.
//
// ⛔ THESE PIN THE SHIPPED ARTIFACT AND WILL FAIL IF THE POOL IS REGENERATED
// WITH DIFFERENT COVERAGE. That is correct, not brittle: a guard whose test
// does not notice the pool changing is not a guard.
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('REAL BUNDLE — the availability guard over the shipped pool', () {
    // ⭐ THE NAMED CONSTRUCTORS, DELIBERATELY. This is the vocabulary the
    // selection screen holds and hands to `serve`, so these assert the keys a
    // caller will actually look up rather than an equivalent pair of ints.
    // GridConfig's equality is on (boxRows, boxCols) either way.
    final six = GridConfig.six();
    final nine = GridConfig.classic9();

    // NO injected source and NO fake bundle — AssetPackSource reads what the
    // pubspec actually bundled, exactly as it will on device.
    PoolLoader bundleLoader() => PoolLoader(
          source: AssetPackSource(),
          seen: InMemorySeenStateStore(),
        );

    test('T9 — the shipped manifest yields EXACTLY the six buckets', () async {
      final buckets = await bundleLoader().availableBuckets();

      // ⚠️ EXACT SET EQUALITY, NEVER containsAll. A superset assertion passes
      // when a SEVENTH bucket appears, and a seventh bucket is precisely the
      // event the selection screen has to be told about — it would render a
      // chip for a tier nothing else in the app knows how to serve.
      expect(buckets.keys.toSet(), {six, nine});

      const tiers = {Difficulty.easy, Difficulty.medium, Difficulty.hard};
      expect(buckets[six], tiers);
      expect(buckets[nine], tiers);
    });

    test('T10 — beginner and expert are absent from BOTH geometries',
        () async {
      // ⛔ THE TWO TIERS `Difficulty` CARRIES AND THIS POOL CANNOT SERVE. v1
      // ships no Beginner — 0% across three independent populations, and givens
      // do not reach it — and no Expert: 9×9 needs rung 6, which is unbuilt,
      // and 6×6 clamps every rung to Hard. `serve` THROWS StateError for
      // either, so this is the difference between a derived chip list and a
      // crash on tap.
      //
      // ⭐ NOT REDUNDANT WITH T9'S EXACT EQUALITY. It is the named, greppable
      // statement of the rule, and it is what fails legibly if a later edit
      // ever loosens T9 into a containsAll.
      final buckets = await bundleLoader().availableBuckets();

      for (final config in [six, nine]) {
        expect(buckets[config], isNot(contains(Difficulty.beginner)));
        expect(buckets[config], isNot(contains(Difficulty.expert)));
      }
    });

    test('T11 — every tier string in the shipped manifest names a Difficulty',
        () async {
      // ⭐ THE ONLY TEST THAT CAN SEE A SILENT SKIP (§4.3). availableBuckets()
      // drops an unnameable tier BEFORE returning, so the set is still six and
      // T9 PASSES — the test written to pin the artifact is blind to the one
      // failure mode the skip introduces. T9 asks whether the OUTPUT is what we
      // expect; this asks whether anything was dropped on the way IN, which the
      // output cannot answer.
      //
      // ⛔ HENCE AN INDEPENDENT PARSE — AND IT IS NOT THE SECOND PARSER §0
      // REJECTED. That rejection was about the production guard, where a second
      // definition is free to drift from the first. Here independence IS the
      // feature: routing this through availableBuckets() would make it blind to
      // exactly what it exists to see.
      final text = await AssetPackSource().readManifest();
      final manifest = jsonDecode(text) as Map<String, dynamic>;
      final packs = manifest['packs'] as List<dynamic>;

      // ⛔ THE VACUITY GUARD, AND WITHOUT IT THIS TEST IS WORTHLESS. "Every
      // tier maps to a Difficulty" is VACUOUSLY TRUE of an empty list, so an
      // empty or unreadable manifest would pass while proving nothing — the
      // failure class where a checker that never ran reports no issues.
      expect(packs, isNotEmpty, reason: 'the manifest listed no packs at all');

      final names = Difficulty.values.map((d) => d.name).toSet();
      final seen = <String>{};
      for (final entry in packs) {
        final tier = (entry as Map<String, dynamic>)['tier'];
        expect(tier, isA<String>(),
            reason: 'a non-string tier is a corrupt manifest, not a skip');
        seen.add(tier as String);
      }

      // The second half of the guard: entries existing does not prove any tier
      // string was collected from them.
      expect(seen, isNotEmpty, reason: 'no tier strings were collected');

      for (final tier in seen) {
        expect(names, contains(tier),
            reason: 'the pool carries tier "$tier", which this client\'s '
                'Difficulty cannot name — availableBuckets() SILENTLY DROPS '
                'that bucket, and no other test can see it');
      }
    });
  });
}
