import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:killer_engine/engine.dart';

// ⚠️ ONE NAME, DELIBERATELY SHOWN. The digest ALGORITHM is shared with phase D
// — there is one definition of `sha256-128` in this pipeline — but the two
// hashes do two different JOBS (see the fileHash block below). `show` keeps
// phase D's pack-WRITING surface out of this file's namespace: phase E reads
// packs and writes one manifest, and nothing here may write a pack.
import 'pg3_pack.dart' show contentHash;

// ═══════════════════════════════════════════════════════════════════════════
// PG3 — PHASE E: MANIFEST.
//
// Scans every pack on disk, decides which of them SHIP, and writes the
// manifest (docs/PG1_PACK_FORMAT.md §(d); docs/PG3_HARNESS.md §5 levers 3 and
// 4, §7 checks 6 and 7).
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts tool/pg3_manifest.dart --root pool/out \
//     [--target <int>] [--revision <int>] [--force]
//   dart run --enable-asserts tool/pg3_manifest.dart --root pool/out --tally
//
// ── ⭐ THE MANIFEST IS A SELECTION, NOT AN INVENTORY ───────────────────────
//
// PG1 defines it as "which packs make up each tier's shipped pool". What EXISTS
// and what SHIPS are different questions, decided in different places: phase D
// decides what exists, phase E decides what ships. Packs are listed in
// deterministic packId order until the bucket's target is met, and the
// selection OVERSHOOTS to the nearest pack boundary.
//
// ⛔ A PACK IS THE GRANULE AND IS NEVER TRIMMED. Trimming a pack to land exactly
// on the target would mint `i` gaps for a cosmetic reason — the format tolerates
// gaps, but manufacturing them to tidy a count spends the id scheme's one real
// affordance on nothing.
//
// ── ⛔ THE SELECTION KEY IS THE BUCKET (gridSize, tier), NEVER THE TIER ─────
//
// The pool is SIX BUCKETS at 4,000 — {6x6, 9x9} x {easy, medium, hard} — so
// `9x9-hard` and `6x6-hard` are DIFFERENT buckets with separate targets.
//
// ⚠️ THIS IS THE FAILURE THE SECOND KEY EXISTS TO PREVENT, and it is silent: a
// tier-keyed implementation holding 4,000 9x9 Hard packs and zero 6x6 Hard packs
// reads "hard: 4,000", satisfies its target, writes a manifest in which 6x6 Hard
// IS SIMPLY ABSENT, and every count it prints agrees. The app then ships a tier
// with no puzzles in it.
//
// It is the same defect CLAUDE.md already flags one tool over — kPoolTargets in
// hard_yield_grade.dart is TIER-KEYED and correct only because all six buckets
// carry the same number. Phase E is where the second key stops being anticipated
// and becomes required, because phase E is the process that decides absence.
//
// ── ⛔ RESERVE IS NEGATIVE SPACE — THERE IS NO RESERVE FILE ────────────────
//
// The reserve is DEFINED as "packs on disk the manifest does not list". It is
// PRINTED here and recorded by the run report; it is never written to a second
// index. One index, one parser — the same reasoning that declined the provenance
// sidecar (PG3_HARNESS D4). Activating reserve stock later is literally the
// top-up operation: append a `packs` entry, bump `manifestRevision`, leave
// existing entries untouched.
//
// ⛔ AND AN OUT-OF-SCOPE PACK IS RESERVE, NEVER AN ABORT. A `beginner` or
// `expert` pack on disk is reported and left unlisted; it is not a bucket, so it
// has no target and cannot be short. A stray pack must not be able to fail a
// run that is otherwise complete.
//
// ── ⭐ CHECK 6 IS STRENGTHENED BEYOND PG1's BAR, AND THIS IS THE ITEM MOST
//      EASILY UNDER-IMPLEMENTED ────────────────────────────────────────────
//
// PG1 requires global id uniqueness ACROSS THE MANIFEST. Phase E checks it
// across EVERY PACK ON DISK, LISTED OR NOT.
//
// ⚠️ THE UNDER-IMPLEMENTATION PASSES ON A POOL THAT IS ALREADY BROKEN. A check
// written over the SELECTED packs is the natural thing to write — the manifest
// is what ships, so why check what it omits? Because a collision sitting in
// reserve is LATENT: it surfaces at a future top-up, when that reserve pack is
// appended, months from the run that produced it and far from any context that
// would diagnose it. The client's {puzzleId -> lastServedAt} record then keys two
// different puzzles to one id, which is precisely the LRS corruption the
// coordinate id scheme exists to prevent.
//
// Loud at build time, the same reasoning as the content-hash tripwire. This is
// why [assertGlobalIdUniqueness] takes every pack and HAS NO OVERLOAD TAKING THE
// SELECTION — the wrong call is not available to make.
//
// ── ⚠️ fileHash AND THE RECORD'S h ARE TWO HASHES DOING TWO DIFFERENT JOBS ──
//
//   * fileHash (manifest, per pack) — ARRIVAL INTEGRITY. "Did this pack file
//     reach us whole?" Over the file's BYTES; catches truncation and corruption
//     in transit, particularly on a top-up download.
//   * h (record, per puzzle) — GENERATOR DRIFT. "Does regenerating this puzzle
//     still produce the same puzzle?" Over the KPZ1 content.
//
// A pack can arrive perfectly intact and be full of drifted puzzles; a pack of
// correctly-generated puzzles can arrive truncated. Neither substitutes for the
// other. They share an algorithm and nothing else.
//
// ── ⚠️ CHECK 7 REPORTS, IT NEVER FAILS ─────────────────────────────────────
//
// Two records sharing `h` are either a genuinely duplicate puzzle or a hash
// collision, and phase E distinguishes them for the cost of one string
// comparison: same `h` with the same `p` is a DUPLICATE PUZZLE (plausible at
// 6x6, whose puzzle space is far smaller); same `h` with DIFFERENT `p` is a
// HASH COLLISION at 128 bits, which is extraordinary and almost certainly a bug
// elsewhere. Both are reported; neither is fatal, and the manifest is still
// written.
//
// ── ⛔ THE RESERVE READ PATH: JSON ONLY, NO KPZ1 DECODE ────────────────────
//
// Phase E reads packs it did not write, and every field it needs is a plain JSON
// value: geometry from `boxRows`/`boxCols`, `tier`, `packId`, `genSeed`,
// `formatVersion`, and per record the strings `id`, `h` and `p`. `p` is compared
// as an OPAQUE BASE64 STRING for the collision discrimination above and is never
// decoded. So the codec is not needed and not imported:
//
//   grep -vE "^\s*//" engine/tool/pg3_manifest.dart | grep -E "Kpz1|kpz1"
//                                                          ← must print nothing
//
// ⚠️ THE COMMENT LINES ARE STRIPPED FIRST, AND THAT IS NOT COSMETIC. Every bar
// below names the very string it forbids, so a plain grep matches THIS BLOCK and
// can never come back clean — and a check that cannot pass is not a check.
// kpz1.dart solves the same problem by anchoring to `^import`, which a `//` line
// can never satisfy; where the forbidden thing is a USE rather than an import,
// anchoring is unavailable and dropping comment lines is the equivalent move.
// (This was not hypothetical: the first draft of these bars all matched
// themselves.)
//
// ── ⛔ PHASE E IS AN INDEX, NOT A VALIDATOR ────────────────────────────────
//
// It validates EXACTLY WHAT IT CONSUMES and nothing else. `i`, `s` and `r` are
// read past without inspection — those are phase D's write-time assertions and
// PG4's independent re-derivation. Re-checking them here would build a second,
// weaker PG4 whose disagreement with the real one would be its own bug.
//
// What it consumes, and therefore checks: the pack's `formatVersion` (it must be
// readable), its geometry and tier (they key the bucket), its `packId` (it goes
// into the manifest), its `count` (the manifest states it), and every record's
// `id`, `h`, `p` (checks 6 and 7).
//
// ── ⛔ NO PARSER FOR IDS, ANYWHERE ─────────────────────────────────────────
//
// The packId corroboration is a string COMPARISON against
// `formatPackId(config, tier, genSeed)`, never a split. pack_format.dart's own
// header records that this format deliberately has no parser, and phase E — the
// one process that sees every pack — is exactly where someone would write the
// first one.
//
//   grep -vE "^\s*//" engine/tool/pg3_manifest.dart | grep -F ".split("
//                                                          ← must print nothing
//
// ── ⛔ NO GENERATOR AND NO SOLVER ──────────────────────────────────────────
//
// ⚠️ THE CHECK IS ON CLASS NAMES, NOT FILENAMES — this file imports the barrel,
// and the barrel RE-EXPORTS killer_generator.dart and killer_solver.dart, so a
// filename grep would come back clean while KillerGenerator sat in the code:
//
//   grep -vE "^\s*//" engine/tool/pg3_manifest.dart | \
//     grep -E "KillerGenerator|KillerSolver|SolvedGridBuilder|countSolutions"
//                                                          ← must print nothing
//
// ── ⛔ NO RANDOMNESS ───────────────────────────────────────────────────────
//
// There is no Random to construct — the selection and index layers are
// structurally incapable of consuming draw randomness (PG3_HARNESS.md §6). Same
// discipline phase D and hard_yield_grade.dart follow. This bar IS anchorable,
// because the forbidden thing is an import:
//
//   grep -nE "^import 'dart:math" engine/tool/pg3_manifest.dart
//                                                          ← must print nothing
// ═══════════════════════════════════════════════════════════════════════════

/// The manifest's OWN shape version — how to read the pack list.
///
/// ⚠️ THIS IS A FOURTH INDEPENDENT VERSION, and it deliberately does NOT live in
/// `engine/lib/src/pack_format.dart` beside the other three
/// (`KillerPuzzle.schemaVersion`, [kCanonicalLayoutVersion],
/// [kPackFormatVersion]). Two reasons, and the second is the operative one:
/// nothing in the app reads a manifest yet — step 8's loader does not exist — so
/// the constant has no shipped consumer; and that file's "three versions, three
/// jobs" block, along with PG1's matching table, is a COUNTED CLAIM that adding
/// a fourth entry would falsify. Lifting it into `lib/` when the loader arrives
/// is a one-line move made together with those two edits, as its own commit.
///
/// It versions the manifest's shape and says NOTHING about record contents —
/// that is the pack-level `formatVersion`, which is authoritative for parsing
/// its own pack. Conflating them is what breaks appendability.
const int kManifestFormatVersion = 1;

/// The per-BUCKET pool target: 4,000 for each of the six buckets.
///
/// ⭐ SETTLED — Easy/Medium/Hard x {6x6, 9x9}, 4,000 each, 24,000 puzzles, no
/// Beginner and no Expert. The caveat that once sat on Easy is lifted from every
/// tier; this is not a number to re-derive.
///
/// ⚠️ PER BUCKET, NOT PER TIER. See the header: `9x9-hard` and `6x6-hard` each
/// want 4,000, and a tier-keyed reading of this constant ships one of them empty.
///
/// `--target` overrides it, which is what PG4's ~100-per-tier validation pool
/// uses. The effective value is printed on every run.
const int kPerBucketTarget = 4000;

/// A pool bucket — the selection key.
///
/// Named record fields, so `bucket.tier` reads at the use site and structural
/// equality comes for free. Geometry is carried as `boxRows`/`boxCols` because
/// that is what the pack states authoritatively (invariant #4); the `9x9` label
/// is derived from it and never the other way round.
typedef Bucket = ({int boxRows, int boxCols, Difficulty tier});

/// The six buckets the v1 pool ships, as DATA.
///
/// ⛔ NO BEGINNER — v1 ships none (Rohan's call), and it is unreachable in any
/// case: 0% across 3,479 uniques at both grid sizes, with and without givens.
/// ⛔ NO EXPERT — structurally impossible at 6x6 (every rung clamps to <= Hard)
/// and merely unbuilt at 9x9 (it needs rung 6).
///
/// A bucket in this list MUST reach target or the run aborts. A pack whose
/// bucket is NOT in this list is reserve, is reported, and cannot fail the run.
const List<Bucket> kScope = <Bucket>[
  (boxRows: 2, boxCols: 3, tier: Difficulty.easy),
  (boxRows: 2, boxCols: 3, tier: Difficulty.medium),
  (boxRows: 2, boxCols: 3, tier: Difficulty.hard),
  (boxRows: 3, boxCols: 3, tier: Difficulty.easy),
  (boxRows: 3, boxCols: 3, tier: Difficulty.medium),
  (boxRows: 3, boxCols: 3, tier: Difficulty.hard),
];

/// Packs live in `<root>/packs/`; the manifest sits above them at
/// `<root>/manifest.json`.
///
/// The layout is fixed rather than two independent paths because the manifest's
/// `file` field is RELATIVE TO THE MANIFEST. Fixing the layout makes that field
/// `packs/<file>` with no path arithmetic anywhere.
const String kPacksDirName = 'packs';
const String kManifestFileName = 'manifest.json';

/// Raised when the pool on disk cannot honestly produce a manifest. Nothing has
/// been written.
///
/// Distinct from phase D's `PackAbort`: the failures differ in kind — a corrupt
/// pack, a short bucket, an id collision — but the TERMS are identical, and
/// deliberately so. Nothing written, no partial manifest.
class ManifestAbort implements Exception {
  ManifestAbort(this.message);

  final String message;

  @override
  String toString() => 'ManifestAbort: $message';
}

Never _abort(String message) => throw ManifestAbort(message);

/// The three strings phase E consumes from a record.
///
/// ⛔ DELIBERATELY NOT THE WHOLE RECORD. `i`, `s` and `r` are not read, so they
/// are not held: a field this class does not carry is a field a later edit
/// cannot start validating by accident.
class PackIndexRecord {
  PackIndexRecord({required this.id, required this.h, required this.p});

  /// The LRS key. Opaque here — compared, never parsed.
  final String id;

  /// The content hash. Keys the duplicate-content report.
  final String h;

  /// The canonical bytes, base64. Compared as an opaque STRING to tell a
  /// duplicate puzzle from a hash collision; never decoded.
  final String p;
}

/// One pack file on disk, read for exactly what the manifest needs.
class ParsedPack {
  ParsedPack({
    required this.fileName,
    required this.packId,
    required this.config,
    required this.tier,
    required this.formatVersion,
    required this.genSeed,
    required this.fileHash,
    required this.records,
  });

  final String fileName;
  final String packId;

  /// Built from the pack's own `boxRows`/`boxCols`, which are AUTHORITATIVE.
  /// The `9x9` inside [packId] is a label and is never parsed for geometry.
  final GridConfig config;

  final Difficulty tier;
  final int formatVersion;
  final int genSeed;

  /// ARRIVAL INTEGRITY over the file's bytes — not the record's `h`.
  final String fileHash;

  final List<PackIndexRecord> records;

  Bucket get bucket =>
      (boxRows: config.boxRows, boxCols: config.boxCols, tier: tier);

  int get count => records.length;
}

// ── parsing ────────────────────────────────────────────────────────────────

Map<String, dynamic> _requireMap(Object? value, String what) {
  if (value is! Map<String, dynamic>) {
    _abort('expected $what to be a JSON object, found ${value.runtimeType}');
  }
  return value;
}

int _requireInt(Map<String, dynamic> map, String key, String where) {
  final value = map[key];
  if (value is! int) {
    _abort('$where: expected an integer at "$key", found ${value.runtimeType}');
  }
  return value;
}

String _requireString(Map<String, dynamic> map, String key, String where) {
  final value = map[key];
  if (value is! String || value.isEmpty) {
    _abort('$where: expected a non-empty string at "$key", found $value');
  }
  return value;
}

/// Reads one pack file's bytes into the index entry phase E needs.
///
/// ⛔ THE VERSION GATE COMES FIRST, AND THE ORDERING IS LOAD-BEARING. A pack
/// declaring a `formatVersion` this build does not know is refused HERE, before
/// it can become a [ParsedPack] — so it can never be selected, and
/// `maxPackFormatVersion` can never advertise a version the app cannot read. A
/// gate applied later, at selection, would let an unlisted-but-parsed pack
/// widen a derived summary that is supposed to describe only what ships.
///
/// Throws [ManifestAbort] on anything it cannot honestly read.
ParsedPack parsePack(String fileName, Uint8List rawBytes) {
  final String contents;
  try {
    contents = utf8.decode(rawBytes);
  } on FormatException catch (f) {
    return _abort('$fileName is not valid UTF-8 — $f');
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(contents);
  } on FormatException catch (f) {
    return _abort('$fileName is not valid JSON — $f');
  }
  final map = _requireMap(decoded, fileName);

  final formatVersion = _requireInt(map, 'formatVersion', fileName);
  if (formatVersion > kPackFormatVersion) {
    _abort('$fileName declares formatVersion $formatVersion; this build reads '
        'up to $kPackFormatVersion. A pack whose schema we do not know cannot '
        'be indexed, and must not be listed under a min/maxPackFormatVersion '
        'that would promise the app a version it cannot read.');
  }

  final packId = _requireString(map, 'packId', fileName);
  final boxRows = _requireInt(map, 'boxRows', fileName);
  final boxCols = _requireInt(map, 'boxCols', fileName);
  if (boxRows < 1 || boxCols < 1) {
    _abort('$fileName declares degenerate geometry ${boxRows}x$boxCols');
  }
  final config = GridConfig(boxRows, boxCols);

  final tierName = _requireString(map, 'tier', fileName);
  final Difficulty tier;
  try {
    tier = Difficulty.values.byName(tierName);
  } on ArgumentError {
    return _abort('$fileName declares tier "$tierName", which is not a '
        'Difficulty. Phase E indexes by tier, so a tier it cannot name is not '
        'a bucket it can place the pack in.');
  }

  final genSeed = _requireInt(map, 'genSeed', fileName);

  // ⭐ A CHECKED REDUNDANCY BY COMPARISON, NEVER A PARSE. The pack states its
  // geometry, tier and seed; the id is a function of exactly those three, so
  // re-deriving it and comparing costs nothing and catches a mangled, renamed
  // or hand-edited pack. ⚠️ THE COMPARISON, NOT THE ID, IS AUTHORITATIVE ABOUT
  // GEOMETRY: this file never splits packId, and a disagreement is refused
  // rather than resolved in the label's favour.
  final expected = formatPackId(config, tier, genSeed);
  if (packId != expected) {
    _abort('$fileName declares packId "$packId", but its own geometry, tier '
        'and genSeed re-derive "$expected". The label and the authoritative '
        'fields disagree, and the label is never what is believed.');
  }

  final Object? rawPuzzles = map['puzzles'];
  if (rawPuzzles is! List) {
    _abort('$fileName has no "puzzles" array '
        '(found ${rawPuzzles.runtimeType})');
  }
  final records = <PackIndexRecord>[];
  for (int i = 0; i < rawPuzzles.length; i++) {
    final record = _requireMap(rawPuzzles[i], 'puzzle $i of $fileName');
    final where = '$fileName puzzle $i';
    records.add(PackIndexRecord(
      id: _requireString(record, 'id', where),
      h: _requireString(record, 'h', where),
      p: _requireString(record, 'p', where),
    ));
  }

  // The manifest STATES this count, so a pack that lies about it would make the
  // manifest lie. Checked because it is consumed, not as a PG4 rehearsal.
  final declaredCount = _requireInt(map, 'count', fileName);
  if (declaredCount != records.length) {
    _abort('$fileName declares count $declaredCount but carries '
        '${records.length} records. The manifest states this number.');
  }

  return ParsedPack(
    fileName: fileName,
    packId: packId,
    config: config,
    tier: tier,
    formatVersion: formatVersion,
    genSeed: genSeed,
    // The digest algorithm is phase D's; the JOB is not. This is arrival
    // integrity over the file's bytes, not drift over a puzzle's content.
    fileHash: contentHash(rawBytes),
    records: records,
  );
}

/// Every `*.json` pack under [packsDir], in filename order.
///
/// ⚠️ A MISSING OR EMPTY DIRECTORY IS NOT AN ABORT — it is a pool with nothing
/// in it yet, which `--tally` must be able to report from wave zero. The real
/// refusal is the short-bucket check in [selectPacks], which fires on 0 < target
/// with the bucket named. One rule, in one place.
List<ParsedPack> loadPacks(String packsDir) {
  final dir = Directory(packsDir);
  if (!dir.existsSync()) return const <ParsedPack>[];
  final files = dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  return <ParsedPack>[
    for (final file in files)
      parsePack(file.uri.pathSegments.last, file.readAsBytesSync()),
  ];
}

// ── check 6 — global id uniqueness ─────────────────────────────────────────

/// Asserts no two records anywhere share an `id`, and returns how many ids it
/// examined.
///
/// ⛔ [all] IS EVERY PACK ON DISK, LISTED OR NOT, AND THERE IS NO OVERLOAD
/// TAKING THE SELECTION. A collision in an unlisted reserve pack is latent: it
/// surfaces at a future top-up, far from the run that produced it, as an LRS
/// record keying two puzzles to one id. Removing the wrong call rather than
/// testing for it is the same move `_Keeper` made in phase D.
///
/// ⭐ THE RETURN VALUE IS THE PROOF OF COVERAGE. It comes from the check itself
/// rather than from a separate sum, so "it looked at every pack" is measured by
/// the thing doing the looking.
int assertGlobalIdUniqueness(List<ParsedPack> all) {
  final seen = <String, String>{};
  var checked = 0;
  for (final pack in all) {
    final where = '${pack.packId} (${pack.fileName})';
    for (final record in pack.records) {
      final prior = seen[record.id];
      if (prior != null) {
        _abort('duplicate id "${record.id}" in $prior and $where. Ids are the '
            'LRS key: two records under one id means the client cannot tell '
            'the puzzles apart, and a collision left sitting in reserve would '
            'surface only at a future top-up.');
      }
      seen[record.id] = where;
      checked++;
    }
  }
  return checked;
}

// ── check 7 — duplicate content report ─────────────────────────────────────

enum DuplicateKind {
  /// Same `h`, same `p` — the same puzzle drawn twice. Plausible at 6x6.
  duplicatePuzzle,

  /// Same `h`, DIFFERENT `p` — a 128-bit collision, which is extraordinary and
  /// far more likely a bug than a coincidence.
  hashCollision,
}

class DuplicateContent {
  DuplicateContent({required this.h, required this.kind, required this.ids});

  final String h;
  final DuplicateKind kind;
  final List<String> ids;
}

/// Groups records sharing an `h` and classifies each group.
///
/// ⛔ REPORTS, NEVER THROWS. PG1: "report rather than necessarily fail". The
/// manifest is still written.
List<DuplicateContent> findDuplicateContent(List<ParsedPack> all) {
  final byHash = <String, List<PackIndexRecord>>{};
  for (final pack in all) {
    for (final record in pack.records) {
      (byHash[record.h] ??= <PackIndexRecord>[]).add(record);
    }
  }

  final out = <DuplicateContent>[];
  for (final entry in byHash.entries) {
    if (entry.value.length < 2) continue;
    // One string comparison separates "the same puzzle twice" from "two
    // different puzzles under one digest". Worth doing: they are not the same
    // event and must not be reported as one.
    final distinctContent = <String>{for (final r in entry.value) r.p};
    out.add(DuplicateContent(
      h: entry.key,
      kind: distinctContent.length == 1
          ? DuplicateKind.duplicatePuzzle
          : DuplicateKind.hashCollision,
      ids: <String>[for (final r in entry.value) r.id],
    ));
  }
  out.sort((a, b) => a.h.compareTo(b.h));
  return out;
}

// ── selection ──────────────────────────────────────────────────────────────

/// What one bucket contributes: the packs that SHIP and the packs that do not.
class BucketSelection {
  BucketSelection({
    required this.bucket,
    required this.inScope,
    required this.target,
    required this.listed,
    required this.reserve,
  });

  final Bucket bucket;

  /// False for a bucket outside [kScope] — a `beginner` or `expert` pack. It has
  /// no target, ships nothing, and CANNOT be short.
  final bool inScope;

  /// 0 when [inScope] is false.
  final int target;

  final List<ParsedPack> listed;
  final List<ParsedPack> reserve;

  int get listedCount => listed.fold(0, (sum, pack) => sum + pack.count);
  int get reserveCount => reserve.fold(0, (sum, pack) => sum + pack.count);
  int get totalCount => listedCount + reserveCount;

  /// How far past target the nearest pack boundary landed.
  int get overshoot => inScope ? listedCount - target : 0;

  String get label => _bucketLabel(bucket);
}

int _compareBuckets(Bucket a, Bucket b) {
  if (a.boxRows != b.boxRows) return a.boxRows.compareTo(b.boxRows);
  if (a.boxCols != b.boxCols) return a.boxCols.compareTo(b.boxCols);
  return a.tier.index.compareTo(b.tier.index);
}

Map<Bucket, List<ParsedPack>> _groupByBucket(List<ParsedPack> all) {
  final byBucket = <Bucket, List<ParsedPack>>{};
  for (final pack in all) {
    (byBucket[pack.bucket] ??= <ParsedPack>[]).add(pack);
  }
  // ⚠️ LEXICOGRAPHIC ON THE packId STRING, which is a total order over a
  // deterministic input and is all determinism requires. It is NOT numeric
  // order on the seed, and it must not be "fixed" into one later: the order
  // decides WHICH packs ship, so changing it changes the shipped set on a
  // rebuild for no gain.
  for (final packs in byBucket.values) {
    packs.sort((a, b) => a.packId.compareTo(b.packId));
  }
  return byBucket;
}

/// Lists packs per BUCKET, in packId order, until the bucket's target is met.
///
/// Overshoots to the nearest pack boundary; packs are never trimmed. Aborts if
/// an in-scope bucket cannot reach [target].
Map<Bucket, BucketSelection> selectPacks(
  List<ParsedPack> all, {
  required int target,
}) {
  final byBucket = _groupByBucket(all);
  final out = <Bucket, BucketSelection>{};

  for (final bucket in kScope) {
    final packs = byBucket.remove(bucket) ?? const <ParsedPack>[];
    final listed = <ParsedPack>[];
    final reserve = <ParsedPack>[];
    var running = 0;
    for (final pack in packs) {
      if (running >= target) {
        reserve.add(pack);
        continue;
      }
      listed.add(pack);
      running += pack.count;
    }

    // ⛔ SHORT IS AN ABORT, WITH NO ESCAPE FLAG. A manifest listing a
    // three-quarters-full Hard bucket ships, agrees with every count it prints,
    // and leaves the tier a quarter empty — the partial-pack failure one level
    // up. `--tally` is the tool for looking at a pool mid-build; the manifest is
    // the shipped artifact, and PG4's small pool passes `--target 100` rather
    // than asking for a softer bar.
    if (running < target) {
      _abort('bucket ${_bucketLabel(bucket)} holds $running record(s) against '
          'a target of $target — short by ${target - running}. Nothing is '
          'written. Run more waves, or pass --target for a deliberately '
          'smaller pool.');
    }

    out[bucket] = BucketSelection(
      bucket: bucket,
      inScope: true,
      target: target,
      listed: listed,
      reserve: reserve,
    );
  }

  // ⛔ EVERYTHING LEFT IS OUT OF SCOPE AND IS RESERVE, NOT A FAILURE. A stray
  // `beginner` pack is reported and left on disk; it is not a bucket, has no
  // target, and must never be able to fail an otherwise complete run.
  final leftover = byBucket.keys.toList()..sort(_compareBuckets);
  for (final bucket in leftover) {
    out[bucket] = BucketSelection(
      bucket: bucket,
      inScope: false,
      target: 0,
      listed: const <ParsedPack>[],
      reserve: byBucket[bucket]!,
    );
  }

  return out;
}

String _bucketLabel(Bucket bucket) {
  final size = bucket.boxRows * bucket.boxCols;
  return '${size}x$size ${bucket.tier.name}';
}

// ── the manifest document ──────────────────────────────────────────────────

/// The `min`/`maxPackFormatVersion` summary.
class VersionRange {
  VersionRange(this.min, this.max);

  final int min;
  final int max;
}

/// Derived over the packs passed in — which, from [buildManifest], is the LISTED
/// packs only.
///
/// ⚠️ DERIVED FROM WHAT SHIPS, NOT FROM WHAT EXISTS. The fields exist so a client
/// can fail fast before opening any pack file, and a client never opens a
/// reserve pack. A range widened by an unlisted pack would promise the app a
/// version it will never be handed — and, if that version were newer, one it
/// could not read.
VersionRange deriveVersionRange(List<ParsedPack> packs) {
  if (packs.isEmpty) {
    _abort('no packs are listed, so there is no version range to derive');
  }
  var min = packs.first.formatVersion;
  var max = min;
  for (final pack in packs) {
    if (pack.formatVersion < min) min = pack.formatVersion;
    if (pack.formatVersion > max) max = pack.formatVersion;
  }
  return VersionRange(min, max);
}

/// The manifest JSON, per PG1 §(d).
Map<String, dynamic> buildManifest(
  Map<Bucket, BucketSelection> selections, {
  required int revision,
}) {
  final listed = <ParsedPack>[
    for (final selection in selections.values) ...selection.listed,
  ];
  final range = deriveVersionRange(listed);

  return <String, dynamic>{
    'manifestFormatVersion': kManifestFormatVersion,
    'manifestRevision': revision,
    'minPackFormatVersion': range.min,
    'maxPackFormatVersion': range.max,
    'packs': <Map<String, dynamic>>[
      for (final pack in listed)
        <String, dynamic>{
          'packId': pack.packId,
          'tier': pack.tier.name,
          // AUTHORITATIVE geometry, carried through from the pack. The label
          // inside packId is never the source.
          'boxRows': pack.config.boxRows,
          'boxCols': pack.config.boxCols,
          'count': pack.count,
          // Relative to the manifest, which is why the layout is fixed.
          'file': '$kPacksDirName/${pack.fileName}',
          // ARRIVAL INTEGRITY. Not the record's h.
          'fileHash': pack.fileHash,
        },
    ],
  };
}

// ── the tally, for the wave loop ───────────────────────────────────────────

/// Plain `<grid> <tier> <count>` lines — one per scope bucket (zero when
/// absent), then any out-of-scope bucket present.
///
/// ⚠️ THREE FIELDS, NOT TWO. PG3_HARNESS §4 describes `tier count`; the pool is
/// six buckets, so a tier alone does not name one and the orchestrator summing
/// `hard` across both geometries would launch the wrong waves. The tally
/// mechanism is listed REVISABLE in that document for exactly this kind of fix.
///
/// COUNTS RECORDS, NOT PACKS, and includes reserve — the loop's question is
/// "does this bucket have enough puzzles yet", and everything on disk counts
/// toward it.
///
/// Every scope bucket gets a line even at zero, so the shell never has to handle
/// a missing key. JSON parsing stays in this process; the shell does integer
/// arithmetic and nothing else.
List<String> renderTally(List<ParsedPack> all) {
  final counts = <Bucket, int>{};
  for (final pack in all) {
    counts[pack.bucket] = (counts[pack.bucket] ?? 0) + pack.count;
  }

  final lines = <String>[];
  for (final bucket in kScope) {
    lines.add('${_bucketLabel(bucket)} ${counts.remove(bucket) ?? 0}');
  }
  final leftover = counts.keys.toList()..sort(_compareBuckets);
  for (final bucket in leftover) {
    lines.add('${_bucketLabel(bucket)} ${counts[bucket]!}');
  }
  return lines;
}

// ── the phase ──────────────────────────────────────────────────────────────

/// What phase E decided, for the report.
class ManifestOutcome {
  ManifestOutcome({
    required this.selections,
    required this.duplicates,
    required this.manifest,
    required this.idsChecked,
    required this.packsOnDisk,
    required this.target,
    required this.revision,
  });

  final Map<Bucket, BucketSelection> selections;
  final List<DuplicateContent> duplicates;
  final Map<String, dynamic> manifest;

  /// How many ids check 6 examined — every record on disk, listed or not.
  final int idsChecked;

  final int packsOnDisk;
  final int target;
  final int revision;

  int get listedPacks =>
      selections.values.fold(0, (sum, s) => sum + s.listed.length);
  int get reservePacks =>
      selections.values.fold(0, (sum, s) => sum + s.reserve.length);
  int get listedRecords =>
      selections.values.fold(0, (sum, s) => sum + s.listedCount);
  int get reserveRecords =>
      selections.values.fold(0, (sum, s) => sum + s.reserveCount);
}

/// Everything but the IO: check, select, build.
///
/// ⭐ THE ORDER IS THE POINT. Uniqueness is asserted over EVERY pack before
/// anything is selected, so a collision cannot be missed by having been left out
/// of the selection. The duplicate-content report runs next and never throws.
/// Selection comes last, and its short-bucket abort is the only other refusal.
ManifestOutcome buildPhaseE(
  List<ParsedPack> all, {
  required int target,
  required int revision,
}) {
  final idsChecked = assertGlobalIdUniqueness(all);
  final duplicates = findDuplicateContent(all);
  final selections = selectPacks(all, target: target);
  final manifest = buildManifest(selections, revision: revision);

  return ManifestOutcome(
    selections: selections,
    duplicates: duplicates,
    manifest: manifest,
    idsChecked: idsChecked,
    packsOnDisk: all.length,
    target: target,
    revision: revision,
  );
}

const JsonEncoder _encoder = JsonEncoder.withIndent('  ');

/// Scan `<root>/packs/`, decide what ships, write `<root>/manifest.json`.
///
/// ⭐ THE WRITE IS THE LAST STATEMENT, which is what makes "nothing written on
/// abort" structural rather than an unwind path.
ManifestOutcome runPhaseE({
  required String root,
  int target = kPerBucketTarget,
  int revision = 1,
  bool force = false,
}) {
  final manifestFile = File('$root/$kManifestFileName');
  if (manifestFile.existsSync() && !force) {
    _abort('a manifest already exists at ${manifestFile.path}. Regenerating it '
        'would silently reset manifestRevision and rewrite entries a top-up is '
        'supposed to leave untouched. Pass --force, with --revision set '
        'deliberately, if that is what you mean.');
  }

  final all = loadPacks('$root/$kPacksDirName');
  final outcome = buildPhaseE(all, target: target, revision: revision);

  manifestFile.parent.createSync(recursive: true);
  manifestFile.writeAsStringSync('${_encoder.convert(outcome.manifest)}\n');
  return outcome;
}

// ── CLI ────────────────────────────────────────────────────────────────────

const String _usageText = '''
usage: dart run --enable-asserts tool/pg3_manifest.dart --root <path> \\
         [--target <int>] [--revision <int>] [--force]
       dart run --enable-asserts tool/pg3_manifest.dart --root <path> --tally

REQUIRED:
  --root       packs are read from <root>/packs/, the manifest is written to
               <root>/manifest.json

OPTIONAL:
  --target     per-BUCKET target, default $kPerBucketTarget. PER BUCKET, not per
               tier: 9x9-hard and 6x6-hard each want this many. PG4's validation
               pool passes 100.
  --revision   manifestRevision, default 1. A top-up bumps it.
  --force      the only way past the existing-manifest guard.
  --tally      scan and print "<grid> <tier> <count>" lines for the wave loop.
               Writes nothing and gates nothing; succeeds on a short pool.
''';

Never _usage(String message) {
  stdout.writeln('');
  stdout.writeln('  ARGUMENT ERROR: $message');
  stdout.writeln('');
  stdout.writeln(_usageText);
  exit(2);
}

const Set<String> _flagNames = <String>{'force', 'tally'};
const Set<String> _optionNames = <String>{'root', 'target', 'revision'};

int _positiveInt(String? raw, String name, int fallback) {
  if (raw == null) return fallback;
  final parsed = int.tryParse(raw);
  if (parsed == null || parsed < 1) {
    _usage('--$name must be a positive integer, got "$raw"');
  }
  return parsed;
}

void main(List<String> argv) {
  final values = <String, String>{};
  final flags = <String>{};
  for (int i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (!token.startsWith('--')) _usage('unexpected positional "$token"');
    final key = token.substring(2);
    if (_flagNames.contains(key)) {
      if (!flags.add(key)) _usage('--$key given more than once');
      continue;
    }
    if (!_optionNames.contains(key)) _usage('unknown option --$key');
    if (i + 1 >= argv.length) _usage('--$key needs a value');
    if (values.containsKey(key)) _usage('--$key given more than once');
    values[key] = argv[++i];
  }

  final root = values['root'];
  if (root == null) _usage('--root is required');
  final target = _positiveInt(values['target'], 'target', kPerBucketTarget);
  final revision = _positiveInt(values['revision'], 'revision', 1);

  if (flags.contains('tally')) {
    if (values.containsKey('target') || values.containsKey('revision')) {
      _usage('--tally only scans and prints; --target and --revision do not '
          'apply to it');
    }
    final List<ParsedPack> all;
    try {
      all = loadPacks('$root/$kPacksDirName');
    } on ManifestAbort catch (abort) {
      stdout.writeln('  ⛔ ${abort.message}');
      exit(1);
    }
    for (final line in renderTally(all)) {
      stdout.writeln(line);
    }
    return;
  }

  stdout.writeln('══ PG3 PHASE E — MANIFEST ══════════════════════════════════');
  stdout.writeln('[pg3e] root:     $root');
  stdout.writeln('[pg3e] target:   $target per BUCKET (six buckets, not six '
      'tiers)');
  stdout.writeln('[pg3e] revision: $revision');
  stdout.writeln('');

  final ManifestOutcome outcome;
  try {
    outcome = runPhaseE(
      root: root,
      target: target,
      revision: revision,
      force: flags.contains('force'),
    );
  } on ManifestAbort catch (abort) {
    stdout.writeln('');
    stdout.writeln('  ⛔ NO MANIFEST WRITTEN.');
    stdout.writeln('     ${abort.message}');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    exit(1);
  }

  for (final selection in outcome.selections.values) {
    final scope = selection.inScope ? '' : '   ⚠️ OUT OF SCOPE — all reserve';
    stdout.writeln('[pg3e] ${selection.label.padRight(12)} '
        'listed ${selection.listedCount.toString().padLeft(6)} '
        'in ${selection.listed.length.toString().padLeft(3)} pack(s)   '
        'reserve ${selection.reserveCount.toString().padLeft(6)} '
        'in ${selection.reserve.length.toString().padLeft(3)} pack(s)$scope');
    if (selection.inScope && selection.overshoot > 0) {
      stdout.writeln('[pg3e]   overshoot ${selection.overshoot} — the nearest '
          'pack boundary. Packs are the granule and are never trimmed.');
    }
  }

  stdout.writeln('');
  stdout.writeln('[pg3e] packs on disk ${outcome.packsOnDisk}   '
      'listed ${outcome.listedPacks}   reserve ${outcome.reservePacks}');
  stdout.writeln('[pg3e] records: listed ${outcome.listedRecords}   '
      'reserve ${outcome.reserveRecords}');
  stdout.writeln('[pg3e] check 6 — ${outcome.idsChecked} id(s) examined across '
      'EVERY pack on disk, listed or not: all unique.');

  stdout.writeln('');
  if (outcome.duplicates.isEmpty) {
    stdout.writeln('[pg3e] check 7 — no duplicate content.');
  } else {
    for (final duplicate in outcome.duplicates) {
      final what = duplicate.kind == DuplicateKind.duplicatePuzzle
          ? 'DUPLICATE PUZZLE (identical content)'
          : '⚠️ HASH COLLISION (same h, DIFFERENT content) — extraordinary at '
              '128 bits; suspect a bug before a coincidence';
      stdout.writeln('[pg3e] check 7 — $what  h=${duplicate.h}  '
          '${duplicate.ids.join(", ")}');
    }
    stdout.writeln('[pg3e] check 7 REPORTS; it does not fail. The manifest was '
        'written.');
  }

  stdout.writeln('');
  stdout.writeln('[pg3e] wrote $root/$kManifestFileName '
      '(manifestRevision $revision)');
  stdout.writeln('');
  stdout.writeln('⚠️ RESERVE IS NEGATIVE SPACE — packs on disk this manifest '
      'does not list. There is');
  stdout.writeln('   no reserve file. Activating reserve stock later is a '
      'top-up: append a packs');
  stdout.writeln('   entry, bump manifestRevision, leave existing entries '
      'untouched.');
  stdout.writeln('════════════════════════════════════════════════════════════');
}
