/// The pool pack format's version constants and id scheme
/// (`docs/PG1_PACK_FORMAT.md` §(b), §(c)).
///
/// ⚠️ NO PARSER LIVES HERE, DELIBERATELY. PG4's checked redundancy is a string
/// COMPARISON — `id == formatPuzzleId(packId, i)` — and the pool loader keys
/// seen-state on the id as an opaque string. A parser would be a SECOND
/// definition of the id with nothing consuming it, and PG1's discipline on this
/// format is one definition, one parser.
///
/// ⚠️ THREE VERSIONS, THREE JOBS — NEVER CONFLATE THEM.
///
/// | version | versions what |
/// |---|---|
/// | `KillerPuzzle.schemaVersion` | the DEVICE SAVE format (a game in progress) |
/// | [kCanonicalLayoutVersion] | the CANONICAL BYTES the hash is taken over |
/// | [kPackFormatVersion] | the PACK FILE / RECORD schema |
///
/// They are independent and will diverge. **All three reading `1` today is a
/// coincidence of timing, not a relationship** — do not derive one from
/// another, and do not bump them together out of tidiness.
///
/// ⚠️ THAT CLAIM IS DELIBERATELY NOT A TEST. A test asserting `1 == 1` three
/// times pins nothing and would churn on any legitimate bump. It is a rule for
/// a reader, and it lives where a reader will meet it.
library;

import 'grid_config.dart';
import 'tier_table.dart';

/// The pack file / record schema version.
///
/// ⛔ Pack-level, and AUTHORITATIVE for parsing that pack's records. Under
/// Model Y a tier's pool is many packs accumulated over time, so a top-up
/// generated after a format revision carries a newer version than packs already
/// on the device. If this lived only in the manifest, the manifest could not
/// describe a mixed-version pool without lying — and every revision would force
/// regenerating the whole pool, destroying the appendability Model Y exists for.
const int kPackFormatVersion = 1;

/// The canonical byte layout version — KPZ1's `layoutVersion` byte.
///
/// This versions the bytes the CONTENT HASH is taken over. Bumping it stales
/// every stored hash by construction, which is the tripwire working.
const int kCanonicalLayoutVersion = 1;

/// The largest index a puzzle id can carry.
///
/// ⛔ An index above this is a FORMAT ERROR, not a wider field. Defining it as
/// an error is cheaper than defining variable-width padding, which would break
/// round-tripping: under a fixed-width reader a seven-digit index is
/// indistinguishable from a six-digit one followed by a stray character. At
/// 4,000 puzzles per pack it cannot arise.
const int kMaxPuzzleIndex = 999999;

/// The pack id: `{size}x{size}-{tier}-s{genSeed}`.
///
/// The pack id is the tuple `(gridSize, tier, genSeed)`; a puzzle id is that
/// plus the per-pack ordinal.
///
/// ⚠️ THE `9x9` PREFIX IS A LABEL AND MUST NEVER BE PARSED FOR GEOMETRY. The
/// pack's own `boxRows` / `boxCols` are authoritative (CLAUDE.md invariant #4);
/// this string is derived from them, never the other way round.
///
/// ⚠️ A `hard` pack drawn with `drawProfile: "easy"` is CORRECT, not a typo —
/// under the 9x9 profile inversion a profile name describes the bias APPLIED,
/// never the tier PRODUCED. That field lives on the pack, not in this id.
String formatPackId(GridConfig config, Difficulty tier, int genSeed) =>
    '${config.size}x${config.size}-${tier.name}-s$genSeed';

/// The puzzle id: `{packId}-{index}`, index zero-padded to exactly six digits.
///
/// ⛔ [index] IS AN IDENTIFIER, NOT AN OFFSET. It is the per-`(gridSize, tier,
/// genSeed)` ordinal, stored explicitly on every record, and GAPS IN IT ARE
/// LEGAL AND EXPECTED — any post-generation filter leaves a hole while the
/// surrounding records keep their identities. A caller passing a record's ARRAY
/// POSITION here silently reintroduces the position-in-pack scheme the id design
/// rejected: every id after a gap shifts by one, nothing throws, and the
/// client's `{puzzleId -> lastServedAt}` record then points at the wrong
/// puzzles.
///
/// Throws [ArgumentError] if [index] is negative or above [kMaxPuzzleIndex].
/// Thrown rather than asserted: this is caller misuse at write time, and an
/// assert would be stripped from a release build of any tool using it.
String formatPuzzleId(String packId, int index) {
  if (index < 0 || index > kMaxPuzzleIndex) {
    throw ArgumentError.value(
      index,
      'index',
      'must be 0..$kMaxPuzzleIndex — an index outside that range is a format '
          'error, because the id pads to exactly six digits and a wider one '
          'would not round-trip',
    );
  }
  return '$packId-${index.toString().padLeft(6, '0')}';
}
