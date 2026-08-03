import 'dart:convert';

// `FlutterError` is foundation's, NOT services' — the fake bundle raises one to
// match what rootBundle actually throws, and the error-contract test asserts it
// survives as `cause`. foundation.dart also re-exports `ByteData` and
// `Uint8List` (via src/foundation/serialization.dart), which is why importing it
// makes a separate `dart:typed_data` import redundant — `unnecessary_import`
// fires if both are present.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:killer_app/pool/asset_pack_source.dart';

// ═══════════════════════════════════════════════════════════════════════════
// THE REAL PACK SOURCE — Phase 3 step 2.
//
// Two kinds of test, and they check different things:
//
//   1. FAKE-BUNDLE tests — the REBASE and the ERROR CONTRACT. No real assets,
//      no binding needed. These pin that `readPack('packs/x.json')` asks the
//      bundle for exactly `assets/pool/packs/x.json` and nothing else.
//
//   2. ⭐ ONE REAL-BUNDLE test — that the DECLARED ASSETS ACTUALLY SHIP. This
//      is the load-bearing one. Phase 3 step 1 committed 388 packs and argued
//      that `app/pubspec.yaml` needs BOTH `assets/pool/` and
//      `assets/pool/packs/` because Flutter's directory-form asset entry is
//      NON-RECURSIVE — a one-entry declaration ships manifest.json and ZERO
//      packs. That was an ARGUED claim, never a CHECKED one. This test is what
//      converts it, and it fails loudly if anyone later "tidies" the pubspec
//      down to one line.
//
// ⚠️ IF THE REAL-BUNDLE TEST CANNOT PASS UNDER `flutter test` — i.e. if the
// test harness does not serve pubspec-declared assets to `rootBundle` on this
// toolchain — DO NOT DELETE IT AND DO NOT WEAKEN IT INTO A FAKE. The claim it
// checks is about the SHIPPED BUNDLE, so the fallback is to verify the same two
// reads ON DEVICE (a debug build that calls AssetPackSource().readManifest()
// and readPack() once at startup) and to record here that the check moved. A
// deleted test would leave the non-recursive-assets claim unverified again,
// which is precisely the state step 1 left behind.
// ═══════════════════════════════════════════════════════════════════════════

/// An [AssetBundle] over canned strings, recording every key it is asked for.
///
/// Extends [CachingAssetBundle] so only `load` needs implementing; `loadString`
/// comes from the base class and routes through it.
class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this.contents);

  final Map<String, String> contents;

  /// Every key requested, in order — so a test can assert the EXACT key, not
  /// merely that the read succeeded.
  final List<String> requested = <String>[];

  @override
  Future<ByteData> load(String key) async {
    requested.add(key);
    final text = contents[key];
    if (text == null) {
      // Shaped like the real thing: rootBundle raises a FlutterError for an
      // asset it cannot load, and the wrapper must preserve it as `cause`.
      throw FlutterError('Unable to load asset: $key');
    }
    return ByteData.view(Uint8List.fromList(utf8.encode(text)).buffer);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rebase — the manifest path is passed through, never rewritten', () {
    test('readManifest asks for exactly assets/pool/manifest.json', () async {
      final bundle = _FakeAssetBundle(<String, String>{
        'assets/pool/manifest.json': '{"packs":[]}',
      });
      final source = AssetPackSource(bundle: bundle);

      expect(await source.readManifest(), '{"packs":[]}');
      expect(_requestedOnce(bundle), 'assets/pool/manifest.json');
    });

    test('readPack asks for assetRoot + the manifest value, verbatim', () async {
      const file = 'packs/6x6-hard-s3000000000000.json';
      final bundle = _FakeAssetBundle(<String, String>{
        'assets/pool/$file': '{"puzzles":[]}',
      });
      final source = AssetPackSource(bundle: bundle);

      expect(await source.readPack(file), '{"puzzles":[]}');
      // ⛔ The whole point: no leading slash inserted, no `packs/` doubled, no
      // separator normalised in. A literal concat, because every one of the 187
      // listed entries is already `packs/<packId>.json`.
      expect(_requestedOnce(bundle), 'assets/pool/packs/6x6-hard-s3000000000000.json');
    });

    test('assetRoot is the documented path', () {
      // Pinned because it is the third copy of a path that lives in
      // app/pubspec.yaml and docs/POOL_PROVENANCE.md and cannot be unified with
      // either. If this changes, those two must change with it.
      expect(AssetPackSource.assetRoot, 'assets/pool/');
    });
  });

  group('error contract — a bundling mistake must fail legibly', () {
    test('a missing pack throws PackNotFoundException with key and cause',
        () async {
      final bundle = _FakeAssetBundle(<String, String>{});
      final source = AssetPackSource(bundle: bundle);

      await expectLater(
        source.readPack('packs/nope.json'),
        throwsA(
          isA<PackNotFoundException>()
              .having((e) => e.assetKey, 'assetKey',
                  'assets/pool/packs/nope.json')
              .having((e) => e.cause, 'cause', isA<FlutterError>()),
        ),
      );
    });

    test('a missing manifest throws the same typed error', () async {
      final source = AssetPackSource(bundle: _FakeAssetBundle(<String, String>{}));

      await expectLater(
        source.readManifest(),
        throwsA(isA<PackNotFoundException>().having(
            (e) => e.assetKey, 'assetKey', 'assets/pool/manifest.json')),
      );
    });

    test('the message names the two-entry pubspec fix', () {
      const e = PackNotFoundException('assets/pool/packs/x.json', 'boom');
      final text = e.toString();
      // The message exists to make the bundling mistake fixable without a
      // reader having to already know about non-recursive directory entries.
      expect(text, contains('assets/pool/packs/'));
      expect(text, contains('NON-RECURSIVE'));
      expect(text, contains('boom'));
    });
  });

  // ⭐ THE LOAD-BEARING TEST. Everything above runs against a fake and would
  // pass just as happily if the pubspec shipped nothing at all.
  group('REAL BUNDLE — the declared assets actually ship', () {
    test('the manifest and its first pack both load through rootBundle',
        () async {
      // NO injected bundle — this is rootBundle, reading what the pubspec
      // actually bundled.
      final source = AssetPackSource();

      final manifest =
          jsonDecode(await source.readManifest()) as Map<String, dynamic>;
      final packs = manifest['packs'] as List<dynamic>;
      expect(packs, isNotEmpty, reason: 'the manifest lists no packs');

      final first = packs.first as Map<String, dynamic>;
      final file = first['file'] as String;
      expect(file, startsWith('packs/'));

      // ⛔ THIS READ IS THE CHECK. If app/pubspec.yaml declared only
      // `assets/pool/`, the manifest above would still load and THIS would
      // throw PackNotFoundException — the exact silent-at-build, fatal-at-first-
      // readPack failure the two-entry declaration exists to prevent.
      final pack = jsonDecode(await source.readPack(file)) as Map<String, dynamic>;
      final puzzles = pack['puzzles'] as List<dynamic>;
      expect(puzzles, isNotEmpty, reason: 'pack $file decoded but holds no puzzles');
    });
  });
}

/// The single key [bundle] was asked for, asserting there was exactly one.
///
/// Private because it takes a private type: `library_private_types_in_public_api`
/// (flutter_lints) fires on a public API that exposes one.
String _requestedOnce(_FakeAssetBundle bundle) {
  expect(bundle.requested, hasLength(1));
  return bundle.requested.single;
}
