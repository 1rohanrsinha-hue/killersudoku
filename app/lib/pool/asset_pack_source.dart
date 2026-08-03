import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:killer_engine/engine.dart' show PackSource;

// ═══════════════════════════════════════════════════════════════════════════
// THE REAL PACK SOURCE — Phase 3 step 2 (docs/phase3_promote.md).
//
// The first implementation of `PackSource` that reads the SHIPPED pool. Until
// this file existed the only implementation anywhere was the engine tests'
// in-memory `MapPackSource`, so the packs committed at `app/assets/pool/`
// (Phase 3 step 1) were present but unreached.
//
// ⛔ THIS LIVES IN `app/`, AND THAT IS STRUCTURAL, NOT A PREFERENCE. It needs
// `package:flutter/services`, and `engine/lib` is pure Dart with zero runtime
// dependencies and no `dart:io` — the injected [PackSource] seam exists
// precisely so the Flutter-facing half can live here instead of there.
//
// ⛔ THE PATH IS PASSED THROUGH, NEVER REWRITTEN. A manifest entry's `file` is
// used verbatim, exactly as `MapPackSource` uses it as a map key. Checked
// against all 187 listed entries: every one is `packs/<packId>.json` — no
// leading slash, no `..`, no backslash — so the rebase is a literal concat and
// normalising it would be inventing a second path convention.
// ═══════════════════════════════════════════════════════════════════════════

/// Thrown when a pool asset is not in the bundle.
///
/// ⚠️ THE NAME STATES THE LIKELY CAUSE; [cause] CARRIES THE TRUTH. `rootBundle`
/// does NOT distinguish a MISSING asset from an UNREADABLE one — both surface
/// as a `FlutterError` — so this type cannot honestly claim to know which
/// happened. It is named for the overwhelmingly likely case (a bundling
/// mistake) because that is the failure the message needs to make fixable, and
/// the original error is preserved rather than swallowed.
class PackNotFoundException implements Exception {
  const PackNotFoundException(this.assetKey, this.cause);

  /// The full asset key that failed, already rebased — e.g.
  /// `assets/pool/packs/6x6-hard-s3000000000000.json`.
  final String assetKey;

  /// Whatever `AssetBundle.loadString` threw. Preserved, never swallowed.
  final Object cause;

  @override
  String toString() =>
      'PackNotFoundException: no asset at "$assetKey" — the pool asset is not '
      'in the bundle. Check that app/pubspec.yaml declares BOTH `assets/pool/` '
      'AND `assets/pool/packs/`: Flutter\'s directory-form asset entry is '
      'NON-RECURSIVE, so `assets/pool/` alone ships manifest.json and none of '
      'the 388 packs. Cause: $cause';
}

/// Reads the bundled pool out of the Flutter asset bundle.
class AssetPackSource implements PackSource {
  /// [bundle] defaults to [rootBundle]; tests inject a fake so they need no
  /// real assets and no binding. Production passes nothing.
  AssetPackSource({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  /// Where the promoted pool lives inside the bundle.
  ///
  /// ⚠️ THIS IS THE THIRD COPY OF THIS PATH, AND THE THREE CANNOT BE UNIFIED.
  /// The other two are:
  ///   1. `app/pubspec.yaml` — the two `assets:` entries (`assets/pool/` and
  ///      `assets/pool/packs/`), which is what actually bundles the files;
  ///   2. `docs/POOL_PROVENANCE.md` — the record of what was promoted where.
  /// A pubspec declaration is data read by the build tool and a doc is prose;
  /// neither can import this constant, and this constant cannot read them. So
  /// there is no mechanism that keeps them in step — THIS COMMENT IS THE ONLY
  /// GUARD AGAINST DRIFT. Change one, change all three.
  static const String assetRoot = 'assets/pool/';

  @override
  Future<String> readManifest() => _load('${assetRoot}manifest.json');

  @override
  Future<String> readPack(String file) => _load('$assetRoot$file');

  /// ⛔ THE ONLY PLACE THE FAILURE CAN BE MADE LEGIBLE. `pool_loader.dart`
  /// contains no `try`/`catch` anywhere — by design, since a pool that cannot
  /// be read is not a condition it can recover from — so whatever this throws
  /// propagates raw to `PoolLoader.serve`'s caller. An unwrapped Flutter
  /// "Unable to load asset" would surface with no hint that the cause is a
  /// pubspec declaration two directories away.
  Future<String> _load(String key) async {
    try {
      // `return await`, NOT `return`: without the await the future escapes the
      // try block and the catch below never runs, which is exactly the bug that
      // would make this wrapper silently do nothing.
      return await _bundle.loadString(key);
    } catch (cause) {
      throw PackNotFoundException(key, cause);
    }
  }
}
