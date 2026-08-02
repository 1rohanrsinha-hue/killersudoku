import 'dart:convert';
import 'dart:io';

// ═══════════════════════════════════════════════════════════════════════════
// PG4 — CHECK 4: THE DRIFT TRIPWIRE, VIA SHARD REPLAY.
//
//   dart run --enable-asserts tool/pg4_check4.dart --plan \
//     --pool-out ../pool/out --scratch-out /tmp/pg4_replay
//   ... run the three emitted commands ...
//   dart run --enable-asserts tool/pg4_check4.dart --compare \
//     --pool-out ../pool/out --scratch-out /tmp/pg4_replay
//
// ── WHY REPLAY, AND NOT PER-RECORD REGENERATION ───────────────────────────
//
// PG1 defines check 4 as `hash(canonicalBytes(regenerate(id))) == storedHash`,
// and PG3_HARNESS §6 defines `regenerate(id)` as SHARD REPLAY: the record
// carries no `gridIndex`, and PG1's D4 declined the sidecar that would have
// supplied one, so a single puzzle cannot be regenerated from its id in
// isolation. Replaying the shard with its recorded parameters reproduces the
// identical output and verifies the whole shard at once.
//
// ⭐ THE REPLAY ENGINE ALREADY EXISTS. `pool/run_shard.sh` runs phases A→D and
// accepts exactly the parameters the shard's own `SHARD` file records. This
// tool does NOT reimplement the pipeline — it sources the parameters, emits the
// command, and compares the result. PG3's D2 discipline (reuse the measured
// tools unchanged) one level up.
//
// ── ⛔ THE BAR IS BYTE-IDENTITY ON THE PACK FILE, NOT THE JSONL ────────────
//
// Phase A writes `startedAt` and per-candidate timings; phase B writes wall
// clocks. Those legitimately differ on a replay. `PackFile.toJson` carries NO
// temporal field of any kind, its keys are map-literal (insertion-ordered, so
// fixed by the source), pack order iterates `Difficulty.values` rather than map
// keys, and record order is the deterministic arrival order invariant A
// guarantees. That is what makes the pack file comparable and the JSONL not.
//
// ── ⛔ SCRATCH OUT-ROOT, AND WHY IT IS STRUCTURAL ──────────────────────────
//
// `run_shard.sh` creates `<out-root>/runs/<label>-s<genSeed>/`, and A SHARD
// DIRECTORY'S EXISTENCE IS WHAT RETIRES A SEED — `pg3_next_shard_index` reads
// `max(k)+1` off those directories. Replaying into `pool/out/` would mint a
// directory for an already-spent seed and corrupt the ledger the pool's
// no-duplicates guarantee rests on. Refused by path containment, not by
// convention.
//
// ⚠️ AND THE APPARENT CONTRADICTION WITH INVARIANT A, RESOLVED HERE SO IT IS
// NOT RE-OPENED MID-RUN. Invariant A says a spent seed is never re-issued, yet
// this deliberately re-runs one. Both hold, and the out-root is why: invariant
// A governs seeds that produce POOL INVENTORY. A replay into scratch writes no
// pack into the pool, creates no directory in the ledger, and mints no id. It
// is a measurement of the pipeline, not a draw. ⛔ THE MOMENT THE SCRATCH RULE
// IS VIOLATED THIS STOPS BEING TRUE, which is why it is enforced structurally.
//
// ── ⛔ REFUSE, NEVER DEFAULT ──────────────────────────────────────────────
//
// Every replay parameter is read from the shard's own recorded state and
// printed WITH ITS SOURCE PATH. There are NO default values anywhere in this
// tool to fall back on — a missing or unparseable parameter aborts, naming the
// file and the field.
//
// The reason is PG2's, unchanged: `--dig-node-budget` is REQUIRED with no
// default precisely so the value lands in the run trailer, and that recorded
// value is the only thing that makes the headroom finding checkable. A silent
// default here would make the replay unverifiable while looking successful.
//
// ⚠️ ONE PARAMETER IS LOG-SOURCED RATHER THAN TRAILER-SOURCED, and it is
// flagged as such at every site: `--emission-cap` appears ONLY in
// `phase_d.log`, because phase D writes no trailer. It is parsed from there and
// REFUSED if absent — never defaulted to the tool's own constant, for the same
// reason as above.
//
// ── ⛔ NO RANDOMNESS ──────────────────────────────────────────────────────
//
// `dart:math` is not imported. Selection is a sort; comparison is byte
// equality.
// ═══════════════════════════════════════════════════════════════════════════

/// ⛔ THE THREE OUTCOME STRINGS, AS LITERALS, PINNED BY TEST.
///
/// The NOT-RUN discipline is phrased IDENTICALLY across every site that has it
/// — `pg4_validate`'s zero-coverage report ("a check that never ran is not a
/// check that passed"), the `h` check's "checks 2/5/h NOT RUN", and these. A
/// paraphrase at one site is how the discipline erodes, so the tests assert
/// these literals rather than a substring of them.
const String kCapHitNotRun =
    'check 4 did not run on this arm — NOT RUN is not passed';

/// ⛔ DISTINCT FROM THE CAP-HIT STRING, DELIBERATELY. A replay that produced
/// neither packs nor an abort marker did not cleanly hit a cap — it crashed, was
/// killed, or never ran. Letting an incomplete run report as a clean cap-hit
/// finding would launder "we do not know what happened" into "we know what
/// happened and it was benign".
const String kIndeterminate =
    'replay produced neither packs nor abort marker — indeterminate, check did '
    'not run on this arm';

/// PG3's arm table. The buckets each arm's shards can write.
///
/// ⚠️ NOT SORTED HERE. The selection rule is "the arm's FIRST bucket in
/// bucket-name ascending order", and sorting at the point of use keeps that rule
/// EXECUTABLE rather than baked into a hand-ordered literal that a later edit
/// could silently reorder.
const Map<String, List<String>> kArmBuckets = {
  '9x9-mh': ['9x9-medium', '9x9-hard'],
  '9x9-easy': ['9x9-easy'],
  '6x6-all': ['6x6-easy', '6x6-medium', '6x6-hard'],
};

/// Measured per-candidate costs, for the pre-run ESTIMATE only.
///
/// ⚠️ A PROJECTION, NEVER A BAR. Sourced from `docs/PG3_HARNESS.md` §3/G5,
/// which itself labels these projections from measured per-candidate costs
/// rather than a measured run. Printed so the replay's cost is visible BEFORE
/// it is approved; nothing is gated on it.
const Map<String, double> kProjectedMsPerCandidate = {
  '9x9-mh': 26.0,
  '9x9-easy': 25.0,
  '6x6-all': 2.8,
};

/// Raised when the check cannot proceed. Nothing is replayed or compared.
class Check4Abort implements Exception {
  Check4Abort(this.message);

  final String message;

  @override
  String toString() => 'Check4Abort: $message';
}

Never _abort(String message) => throw Check4Abort(message);

// ── PARAMETER SOURCING ─────────────────────────────────────────────────────

/// One shard's recorded launch parameters, read from its own `SHARD` file.
class ShardParams {
  ShardParams({
    required this.arm,
    required this.runLabel,
    required this.genSeed,
    required this.shardSize,
    required this.gridSize,
    required this.dig,
    required this.digNodeBudget,
    required this.cpsatTimeLimit,
    required this.sourcePath,
  });

  final String arm;
  final String runLabel;
  final String genSeed;
  final int shardSize;
  final int gridSize;
  final bool dig;

  /// ⛔ NON-NULL EXACTLY WHEN [dig] IS TRUE, enforced at parse time. A dig arm
  /// whose budget reads `n/a` is REFUSED rather than defaulted (PG2).
  final int? digNodeBudget;

  final int cpsatTimeLimit;

  /// The absolute path this was read from — printed beside every value.
  final String sourcePath;
}

/// Parses a `SHARD` file: `key<whitespace>value` per line.
///
/// ⛔ REFUSES ON ANYTHING MISSING, naming the file and the field. There is no
/// default for any value here.
/// Splits a SHARD file into its key/value fields.
///
/// ⭐ ONE DEFINITION, EXTRACTED UNCHANGED from [parseShardFile]. The verbatim
/// arm reader and the validating parser must not drift on how a SHARD line is
/// split, and two copies of a parser is exactly how that happens.
Map<String, String> parseShardFields(String text) {
  final fields = <String, String>{};
  for (final line in text.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final split = trimmed.indexOf(RegExp(r'\s'));
    if (split < 0) continue;
    fields[trimmed.substring(0, split)] = trimmed.substring(split).trim();
  }
  return fields;
}

ShardParams parseShardFile(String text, String sourcePath) {
  final fields = parseShardFields(text);

  String require(String key) {
    final value = fields[key];
    if (value == null || value.isEmpty) {
      _abort('$sourcePath has no "$key". Every replay parameter is sourced '
          'from the shard\'s own recorded state — there is no default to fall '
          'back on, because a defaulted parameter makes the replay '
          'unverifiable while looking successful (PG2).');
    }
    return value;
  }

  int requireInt(String key) {
    final raw = require(key);
    final parsed = int.tryParse(raw);
    if (parsed == null) {
      _abort('$sourcePath has "$key = $raw", which is not an integer.');
    }
    return parsed;
  }

  final arm = require('arm');
  if (!kArmBuckets.containsKey(arm)) {
    _abort('$sourcePath records arm "$arm", which is not one of '
        '${kArmBuckets.keys.join(', ')}.');
  }

  final digRaw = require('dig');
  final dig = digRaw == 'yes';
  if (digRaw != 'yes' && digRaw != 'no') {
    _abort('$sourcePath has "dig = $digRaw"; expected "yes" or "no".');
  }

  // ⛔ CONTRACT (b)'s LOAD-BEARING CLAUSE. On the dig arm the budget must be a
  // real recorded integer. `n/a`, absent, or unparseable all REFUSE.
  final budgetRaw = require('digNodeBudget');
  int? digNodeBudget;
  if (dig) {
    digNodeBudget = int.tryParse(budgetRaw);
    if (digNodeBudget == null) {
      _abort('$sourcePath is a DIG arm ($arm) but records '
          '"digNodeBudget = $budgetRaw". PG2 made --dig-node-budget REQUIRED '
          'WITH NO DEFAULT precisely so the value would land in the run '
          'record, and that recorded value is the only thing that makes the '
          'headroom finding checkable. Refusing to guess it.');
    }
  } else if (budgetRaw != 'n/a') {
    // A numeric budget on a givens-free arm is an inconsistency, not a bonus:
    // run_shard.sh itself dies if --dig-node-budget is passed to a non-dig arm.
    _abort('$sourcePath is a givens-free arm ($arm) but records '
        '"digNodeBudget = $budgetRaw" rather than "n/a". The recorded state '
        'disagrees with the arm; refusing rather than picking one.');
  }

  return ShardParams(
    arm: arm,
    runLabel: require('runLabel'),
    genSeed: require('genSeed'),
    shardSize: requireInt('shardSize'),
    gridSize: requireInt('gridSize'),
    dig: dig,
    digNodeBudget: digNodeBudget,
    cpsatTimeLimit: requireInt('cpsatTimeLimit'),
    sourcePath: sourcePath,
  );
}

/// The emission cap, parsed out of `phase_d.log`.
///
/// ⚠️ LOG-SOURCED, NOT TRAILER-SOURCED, and flagged as such wherever it is
/// printed: phase D writes no trailer, so this line is the ONLY record of the
/// value a shard actually ran under.
///
/// ⛔ REFUSES IF THE LINE IS ABSENT rather than falling back to phase D's own
/// default. The default would probably be right — and "probably right" is
/// exactly what a drift tripwire may not be built on.
int parseEmissionCap(String logText, String sourcePath) {
  for (final line in logText.split('\n')) {
    final match =
        RegExp(r'emission cap:\s*(\d+)').firstMatch(line);
    if (match != null) return int.parse(match.group(1)!);
  }
  _abort('$sourcePath has no "emission cap:" line. Phase D writes no trailer, '
      'so this log is the only record of the cap a shard ran under. Refusing '
      'to substitute the tool\'s default: an assumed parameter makes a '
      'byte-identity comparison unverifiable.');
}

// ── SHARD SELECTION ────────────────────────────────────────────────────────

/// The bucket whose first listed pack names an arm's replay shard.
///
/// The rule, pre-committed before any shard was inspected: **the arm's first
/// bucket in bucket-name ascending order.**
String firstBucketFor(String arm) {
  final buckets = kArmBuckets[arm];
  if (buckets == null) _abort('unknown arm "$arm"');
  return (List<String>.of(buckets)..sort()).first;
}

/// Every listed pack of [bucket], ascending by `packId`.
///
/// ⛔ LISTED packs only — check 4 asks whether the pipeline still produces what
/// SHIPS. Reserve packs are `pg4_validate`'s business.
List<String> packIdsInBucket(
    List<Map<String, dynamic>> listed, String bucket) {
  final matching = <String>[];
  for (final entry in listed) {
    final boxRows = entry['boxRows'];
    final boxCols = entry['boxCols'];
    if (boxRows is! int || boxCols is! int) continue;
    final size = boxRows * boxCols;
    if ('${size}x$size-${entry['tier']}' == bucket) {
      matching.add('${entry['packId']}');
    }
  }
  if (matching.isEmpty) {
    _abort('the manifest lists no packs in bucket "$bucket", so no replay '
        'shard can be selected for it.');
  }
  matching.sort();
  return matching;
}

/// The first listed pack of [bucket], in `packId` order.
///
/// ⚠️ BUCKET ONLY — this does NOT constrain which ARM produced the pack, and on
/// its own it is NOT the selection rule. See [selectArmMatchedPackId].
String selectPackId(List<Map<String, dynamic>> listed, String bucket) =>
    packIdsInBucket(listed, bucket).first;

/// The arm that produced the shard directory named [dirName], or null if that
/// name does not belong to [genSeed].
///
/// A shard directory is `<arm>-s<genSeed>`, so the arm is what remains once the
/// seed suffix is removed. Pure, so the exact-match rule is testable without a
/// filesystem.
String? armOfShardDirName(String dirName, String genSeed) {
  final suffix = '-s$genSeed';
  if (!dirName.endsWith(suffix)) return null;
  return dirName.substring(0, dirName.length - suffix.length);
}

/// The first pack of a bucket produced by [expectedArm], in `packId` order.
///
/// ⛔ WHY THE ARM FILTER EXISTS. PG1 finding F4: one PG3 shard writes up to
/// THREE packs — one per tier byproduct — ALL SHARING THAT SHARD'S `genSeed`.
/// The packId carries the TIER but NOT the ARM, so `bucket -> arm` is not a
/// function. Against the built pool, 9 of the 11 listed `9x9-easy` packs came
/// from the `9x9-mh` arm and one of them sorts first, so bucket-only selection
/// hands the `9x9-easy` arm an mh-produced shard.
///
/// ⛔ EXACT EQUALITY, NEVER `startsWith`. `'9x9-mh-tune'.startsWith('9x9-mh')`
/// is true, and the tuning shards' keepers ARE listed inventory — a prefix test
/// would replay a tune shard as if it were an `9x9-mh` one.
///
/// ⚠️ This CORRECTS the rule to its pre-committed intent — "the shard behind
/// that arm's first bucket" — and is not a search for a shard that happens to
/// work. Deterministic: arm-matched, then first in `packId` order.
///
/// [armOf] returns the producing arm, or null when unresolvable. An
/// unresolvable candidate is SKIPPED, never taken.
String selectArmMatchedPackId({
  required List<String> bucketPackIds,
  required String expectedArm,
  required String? Function(String packId) armOf,
}) {
  final sorted = List<String>.of(bucketPackIds)..sort();
  final rejected = <String>[];
  for (final packId in sorted) {
    final arm = armOf(packId);
    if (arm == expectedArm) return packId;
    rejected.add('$packId → ${arm ?? 'arm unresolvable'}');
  }
  _abort('no listed pack in this bucket was produced by arm "$expectedArm", '
      'so there is no shard for this arm to replay. Candidates considered, in '
      'packId order: ${rejected.join('; ')}. ⛔ NOT WIDENED to "replay the '
      'first one anyway" — a pack from another arm is a different shard, and '
      'replaying it would not test this arm.');
}

/// `9x9-hard-s1000000000000` → `1000000000000`.
String genSeedOf(String packId) {
  final index = packId.lastIndexOf('-s');
  if (index < 0) _abort('packId "$packId" has no "-s<genSeed>" suffix');
  return packId.substring(index + 2);
}

// ── REPLAY OUTCOME ─────────────────────────────────────────────────────────

/// What a replay left behind, and therefore what may be concluded.
enum ReplayOutcome { comparable, capHitNotRun, indeterminate }

/// ⛔ THE THREE-WAY SPLIT. `hasAbortedMarker` distinguishes a CLEAN abort — the
/// shard hit the CP-SAT cap and invariant A refused to write a partial pack —
/// from a replay that simply is not there.
ReplayOutcome classifyReplay({
  required bool hasPacks,
  required bool hasAbortedMarker,
}) {
  if (hasPacks) return ReplayOutcome.comparable;
  if (hasAbortedMarker) return ReplayOutcome.capHitNotRun;
  return ReplayOutcome.indeterminate;
}

String messageFor(ReplayOutcome outcome) => switch (outcome) {
      ReplayOutcome.capHitNotRun => kCapHitNotRun,
      ReplayOutcome.indeterminate => kIndeterminate,
      ReplayOutcome.comparable => 'comparable',
    };

// ── COMPARISON ─────────────────────────────────────────────────────────────

/// The result of comparing one shipped pack against its replayed twin.
class PackComparison {
  PackComparison({
    required this.packId,
    required this.identical,
    required this.differingRecordIds,
    required this.detail,
  });

  final String packId;

  /// ⛔ THE BAR. Byte-for-byte equality of the pack file.
  final bool identical;

  /// Diagnosis only — which records differ, once the bar has already failed.
  final List<String> differingRecordIds;

  final String detail;
}

/// Compares two pack files byte for byte.
///
/// ⭐ THE VERDICT IS THE BYTE COMPARE. The per-record diff below runs only after
/// the bar has failed, and exists to point at the cause rather than to soften
/// the result — a pack that differs by one byte has failed check 4 regardless
/// of how few records that byte touches.
PackComparison comparePack({
  required String packId,
  required List<int> shipped,
  required List<int> replayed,
}) {
  if (_bytesEqual(shipped, replayed)) {
    return PackComparison(
      packId: packId,
      identical: true,
      differingRecordIds: const [],
      detail: 'byte-identical (${shipped.length} bytes)',
    );
  }

  final differing = <String>[];
  String detail =
      'DIFFERS — shipped ${shipped.length} bytes, replayed ${replayed.length}';
  try {
    final a = _recordsById(utf8.decode(shipped));
    final b = _recordsById(utf8.decode(replayed));
    for (final id in a.keys) {
      if (!b.containsKey(id)) {
        differing.add('$id (absent from the replay)');
      } else if (a[id] != b[id]) {
        differing.add(id);
      }
    }
    for (final id in b.keys) {
      if (!a.containsKey(id)) differing.add('$id (absent from the shipped pack)');
    }
    if (differing.isEmpty) {
      // Byte difference with identical records: the difference is in pack-level
      // metadata or in record ORDER, both of which are check-4 failures.
      detail = '$detail — every record matches individually, so the difference '
          'is in pack metadata or in RECORD ORDER';
    }
  } on FormatException {
    detail = '$detail — and at least one side is not decodable JSON';
  }

  return PackComparison(
    packId: packId,
    identical: false,
    differingRecordIds: differing,
    detail: detail,
  );
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// `{record id → its canonical JSON}` for per-record diagnosis.
Map<String, String> _recordsById(String packJson) {
  final decoded = jsonDecode(packJson);
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('pack is not a JSON object');
  }
  final records = decoded['puzzles'];
  if (records is! List) {
    throw const FormatException('pack has no "puzzles" list');
  }
  final out = <String, String>{};
  for (final record in records) {
    if (record is! Map<String, dynamic>) continue;
    out['${record['id']}'] = jsonEncode(record);
  }
  return out;
}

// ── PATH SAFETY ────────────────────────────────────────────────────────────

/// ⛔ STRUCTURAL, NOT CONVENTIONAL. See the header: a shard directory inside
/// `pool/out/` retires a seed, and `pg3_next_shard_index` reads the ledger off
/// those directories.
void assertScratchOutsidePool(String poolOut, String scratchOut) {
  final pool = Directory(poolOut).absolute.path;
  final scratch = Directory(scratchOut).absolute.path;
  if (scratch == pool || scratch.startsWith('$pool/')) {
    _abort('--scratch-out ($scratch) is inside --pool-out ($pool). A replay '
        'writes <out-root>/runs/<label>-s<genSeed>/, and A SHARD DIRECTORY\'S '
        'EXISTENCE IS WHAT RETIRES A SEED — pg3_next_shard_index reads '
        'max(k)+1 off those directories. Replaying into the pool would mint a '
        'directory for an already-spent seed and corrupt the ledger.');
  }
}

// ── IO HELPERS ─────────────────────────────────────────────────────────────

Map<String, dynamic> _readJsonObject(File file, String what) {
  if (!file.existsSync()) _abort('no $what at ${file.path}');
  final decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    _abort('$what at ${file.path} is not a JSON object');
  }
  return decoded;
}

List<Map<String, dynamic>> loadListedPacks(String poolOut) {
  final manifest = _readJsonObject(File('$poolOut/manifest.json'), 'manifest');
  final packs = manifest['packs'];
  if (packs is! List || packs.isEmpty) _abort('the manifest lists no packs');
  return [
    for (final entry in packs)
      if (entry is Map<String, dynamic>) entry,
  ];
}

/// The shard directory for [genSeed], located by suffix.
///
/// Arms use different directory prefixes and a pack knows only its seed, so the
/// lookup is by suffix — then the prefix is ASSERTED against the expected arm,
/// so a mis-mapping refuses rather than silently replaying the wrong shard.
/// The `arm` a SHARD file records, VERBATIM and UNVALIDATED.
///
/// ⛔ DELIBERATELY NOT [parseShardFile]. That aborts on an arm outside
/// [kArmBuckets], which is right when REPLAYING but wrong when RESOLVING: a
/// `9x9-mh-tune` shard must resolve to its real arm so exact-equality can SKIP
/// it. Aborting there would turn a candidate that should simply be filtered out
/// into a fatal.
String? readShardArmRaw(String text) => parseShardFields(text)['arm'];

/// The arm that produced [packId], or null if it cannot be resolved.
///
/// ⛔ THE DIRECTORY IS MATCHED BY EXACT SEED SUFFIX, NEVER BY PREFIX —
/// [armOfShardDirName] returns null unless the name ends `-s<genSeed>`. Two
/// directories sharing a seed is ambiguous provenance and aborts rather than
/// picking one.
String? armOfPack(String poolOut, String packId) {
  final genSeed = genSeedOf(packId);
  final runs = Directory('$poolOut/runs');
  if (!runs.existsSync()) _abort('no runs directory at ${runs.path}');

  final matches = <Directory>[];
  for (final entry in runs.listSync()) {
    if (entry is! Directory) continue;
    if (armOfShardDirName(entry.path.split('/').last, genSeed) == null) {
      continue;
    }
    matches.add(entry);
  }
  if (matches.isEmpty) return null;
  if (matches.length > 1) {
    _abort('genSeed $genSeed has ${matches.length} shard directories '
        '(${matches.map((d) => d.path.split('/').last).join(', ')}). '
        'Provenance is ambiguous and this tool will not guess which produced '
        '"$packId".');
  }
  final shardFile = File('${matches.single.path}/SHARD');
  if (!shardFile.existsSync()) return null;
  return readShardArmRaw(shardFile.readAsStringSync());
}

Directory findShardDir(String poolOut, String genSeed, String expectedArm) {
  final runs = Directory('$poolOut/runs');
  if (!runs.existsSync()) _abort('no runs directory at ${runs.path}');
  for (final entry in runs.listSync()) {
    if (entry is! Directory) continue;
    final name = entry.path.split('/').last;
    final arm = armOfShardDirName(name, genSeed);
    if (arm == null) continue;
    if (arm != expectedArm) {
      _abort('shard directory "$name" holds genSeed $genSeed but its arm is '
          '"$arm", not the expected arm "$expectedArm". Refusing to replay a '
          'shard the selection rule did not choose. ⛔ EXACT equality — a '
          'prefix test would accept "9x9-mh-tune" for "9x9-mh".');
    }
    return entry;
  }
  _abort('no shard directory for genSeed $genSeed under ${runs.path}. The '
      'replay parameters live only there, so the check cannot proceed.');
}

// ── MODE: --plan ───────────────────────────────────────────────────────────

void runPlan({required String poolOut, required String scratchOut}) {
  final listed = loadListedPacks(poolOut);

  stdout.writeln('══ PG4 CHECK 4 — REPLAY PLAN ═══════════════════════════════');
  stdout.writeln('⛔ Every parameter below is SOURCED from the shard\'s own');
  stdout.writeln('   recorded state and printed with its source path. This');
  stdout.writeln('   tool holds NO default for any of them: a missing value');
  stdout.writeln('   aborts rather than being guessed (PG2).');
  stdout.writeln('');

  var step = 0;
  for (final arm in kArmBuckets.keys) {
    final bucket = firstBucketFor(arm);
    final packId = selectArmMatchedPackId(
      bucketPackIds: packIdsInBucket(listed, bucket),
      expectedArm: arm,
      armOf: (id) => armOfPack(poolOut, id),
    );
    final genSeed = genSeedOf(packId);
    final shardDir = findShardDir(poolOut, genSeed, arm);

    final shardFile = File('${shardDir.path}/SHARD');
    if (!shardFile.existsSync()) {
      _abort('no SHARD file at ${shardFile.path}. It is the only record of '
          'this shard\'s launch parameters.');
    }
    final params =
        parseShardFile(shardFile.readAsStringSync(), shardFile.absolute.path);

    final logFile = File('${shardDir.path}/phase_d.log');
    if (!logFile.existsSync()) {
      _abort('no phase_d.log at ${logFile.path}. It is the only record of the '
          'emission cap, because phase D writes no trailer.');
    }
    final emissionCap =
        parseEmissionCap(logFile.readAsStringSync(), logFile.absolute.path);

    step++;
    stdout.writeln('── $step. arm $arm ─────────────────────────────────────');
    stdout.writeln('   selected by rule: first listed pack of bucket '
        '"$bucket" in packId order');
    stdout.writeln('   pack        $packId');
    stdout.writeln('');
    void show(String name, Object? value, String source) {
      stdout.writeln('   ${name.padRight(18)} ${'$value'.padRight(16)} ← '
          '$source');
    }

    show('arm', params.arm, params.sourcePath);
    show('genSeed', params.genSeed, params.sourcePath);
    show('shardSize', params.shardSize, params.sourcePath);
    show('runLabel', params.runLabel, params.sourcePath);
    show('cpsatTimeLimit', params.cpsatTimeLimit, params.sourcePath);
    if (params.dig) {
      show('digNodeBudget', params.digNodeBudget, params.sourcePath);
    }
    show('emissionCap', emissionCap,
        '${logFile.absolute.path}   ⚠️ LOG-sourced (phase D writes no trailer)');

    final ms = kProjectedMsPerCandidate[arm] ?? 0.0;
    stdout.writeln('');
    stdout.writeln('   projected wall  ~${(params.shardSize * ms / 60000)
            .toStringAsFixed(1)} min '
        '(${params.shardSize} candidates x ~${ms}ms)');
    stdout.writeln('   ⚠️ A PROJECTION from PG3_HARNESS §3, never a bar.');
    stdout.writeln('');
    stdout.writeln('   RUN:');
    stdout.write('     bash pool/run_shard.sh'
        ' --arm ${params.arm}'
        ' --gen-seed ${params.genSeed}'
        ' --shard-size ${params.shardSize}'
        ' --out-root $scratchOut'
        ' --run-label ${params.runLabel}'
        ' --cpsat-time-limit ${params.cpsatTimeLimit}'
        ' --emission-cap $emissionCap');
    if (params.dig) {
      stdout.write(' --dig-node-budget ${params.digNodeBudget}');
    }
    stdout.writeln('');
    stdout.writeln('');
  }

  stdout.writeln('⛔ --scratch-out is $scratchOut and must NEVER be inside the '
      'pool: a shard');
  stdout.writeln('   directory\'s existence is what RETIRES A SEED.');
  stdout.writeln('');
  stdout.writeln('Then: dart run --enable-asserts tool/pg4_check4.dart '
      '--compare \\');
  stdout.writeln('        --pool-out $poolOut --scratch-out $scratchOut');
  stdout.writeln('════════════════════════════════════════════════════════════');
}

// ── MODE: --compare ────────────────────────────────────────────────────────

int runCompare({required String poolOut, required String scratchOut}) {
  final listed = loadListedPacks(poolOut);
  var failed = false;

  stdout.writeln('══ PG4 CHECK 4 — COMPARE ═══════════════════════════════════');
  stdout.writeln('⛔ The bar is BYTE-IDENTITY on the pack file. Per-record');
  stdout.writeln('   detail below a failure is diagnosis, never a softening.');
  stdout.writeln('');

  for (final arm in kArmBuckets.keys) {
    final bucket = firstBucketFor(arm);
    // ⛔ IDENTICAL TO runPlan's SELECTION, DELIBERATELY. If these two ever
    // diverge, --compare reads a different pack than --plan replayed, and the
    // mis-comparison is silent — strictly worse than an abort.
    final packId = selectArmMatchedPackId(
      bucketPackIds: packIdsInBucket(listed, bucket),
      expectedArm: arm,
      armOf: (id) => armOfPack(poolOut, id),
    );
    final genSeed = genSeedOf(packId);
    final shardFile = File('${findShardDir(poolOut, genSeed, arm).path}/SHARD');
    final params = parseShardFile(
      shardFile.readAsStringSync(),
      shardFile.absolute.path,
    );

    stdout.writeln('── arm $arm  (genSeed $genSeed) ────────────────────────');

    final replayedPacks = _packsForSeed('$scratchOut/packs', genSeed);
    final abortedMarker =
        File('$scratchOut/runs/${params.runLabel}-s$genSeed/ABORTED');

    final outcome = classifyReplay(
      hasPacks: replayedPacks.isNotEmpty,
      hasAbortedMarker: abortedMarker.existsSync(),
    );

    if (outcome != ReplayOutcome.comparable) {
      // ⛔ NOT A PASS, AND THE TWO NON-COMPARABLE CASES ARE NEVER MERGED.
      stdout.writeln('  ⛔ ${messageFor(outcome)}');
      if (outcome == ReplayOutcome.capHitNotRun) {
        stdout.writeln('     A CP-SAT cap hit aborted the replay under '
            'invariant A, so no pack');
        stdout.writeln('     was written and there is nothing to compare. This '
            'is a CAP-HIT FINDING,');
        stdout.writeln('     reported under its own name — NOT evidence of '
            'drift.');
      }
      stdout.writeln('');
      failed = true;
      continue;
    }

    // ⭐ EVERY pack the replay produced is compared, not just the selected
    // bucket's — a 9x9-mh shard writes medium AND hard, and comparing both is
    // free and strictly stronger.
    final shippedPacks = _packsForSeed('$poolOut/packs', genSeed);
    final names = <String>{...shippedPacks.keys, ...replayedPacks.keys}.toList()
      ..sort();

    for (final name in names) {
      final shipped = shippedPacks[name];
      final replayed = replayedPacks[name];
      if (shipped == null) {
        stdout.writeln('  ⛔ $name — the replay produced a pack the shipped '
            'pool does not have');
        failed = true;
        continue;
      }
      if (replayed == null) {
        stdout.writeln('  ⛔ $name — the replay did NOT reproduce this shipped '
            'pack');
        failed = true;
        continue;
      }
      final comparison = comparePack(
        packId: name,
        shipped: shipped.readAsBytesSync(),
        replayed: replayed.readAsBytesSync(),
      );
      if (comparison.identical) {
        stdout.writeln('  ✅ $name — ${comparison.detail}');
      } else {
        failed = true;
        stdout.writeln('  ⛔ $name — ${comparison.detail}');
        for (final id in comparison.differingRecordIds.take(20)) {
          stdout.writeln('       $id');
        }
        if (comparison.differingRecordIds.length > 20) {
          stdout.writeln('       ... and '
              '${comparison.differingRecordIds.length - 20} more');
        }
      }
    }
    stdout.writeln('');
  }

  if (failed) {
    stdout.writeln('  ⛔ CHECK 4 IS NOT DISCHARGED.');
    stdout.writeln('     A byte difference means the pipeline no longer '
        'produces what it produced');
    stdout.writeln('     — a generatorVersion-worthy event. A NOT-RUN arm '
        'means the check did not');
    stdout.writeln('     run there, which is also not a pass.');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    return 1;
  }

  stdout.writeln('  ✅ CHECK 4 PASSES — every replayed pack is byte-identical '
      'to the shipped one.');
  stdout.writeln('');
  stdout.writeln('  ⚠️ ON THE SAMPLED SHARDS ONLY — one shard per arm, chosen '
      'by the');
  stdout.writeln('     pre-committed rule. It does not certify every shard in '
      'the pool.');
  stdout.writeln('════════════════════════════════════════════════════════════');
  return 0;
}

/// `{packId → file}` for every pack in [dir] carrying [genSeed].
Map<String, File> _packsForSeed(String dir, String genSeed) {
  final directory = Directory(dir);
  if (!directory.existsSync()) return {};
  final out = <String, File>{};
  for (final entry in directory.listSync()) {
    if (entry is! File || !entry.path.endsWith('.json')) continue;
    final name = entry.path.split('/').last;
    final packId = name.substring(0, name.length - '.json'.length);
    if (packId.endsWith('-s$genSeed')) out[packId] = entry;
  }
  return out;
}

// ── CLI ────────────────────────────────────────────────────────────────────

const String _usageText = '''
usage:
  dart run --enable-asserts tool/pg4_check4.dart --plan \\
    --pool-out <path> --scratch-out <path>
  dart run --enable-asserts tool/pg4_check4.dart --compare \\
    --pool-out <path> --scratch-out <path>

--plan     sources each arm's replay parameters from its shard's SHARD file
           and phase_d.log, prints them WITH their source paths, and emits the
           three run_shard.sh commands. Refuses on any missing parameter.
--compare  compares every replayed pack against its shipped twin, byte for
           byte, per arm.

⛔ --scratch-out must NEVER be inside --pool-out.
''';

Never _usage(String message) {
  stdout.writeln('');
  stdout.writeln('  ARGUMENT ERROR: $message');
  stdout.writeln('');
  stdout.writeln(_usageText);
  exit(2);
}

void main(List<String> argv) {
  String? mode;
  final values = <String, String>{};
  for (int i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (token == '--plan' || token == '--compare') {
      if (mode != null) _usage('give exactly one of --plan or --compare');
      mode = token;
      continue;
    }
    if (!token.startsWith('--')) _usage('unexpected positional "$token"');
    final key = token.substring(2);
    if (i + 1 >= argv.length) _usage('--$key needs a value');
    values[key] = argv[++i];
  }
  for (final key in values.keys) {
    if (!const {'pool-out', 'scratch-out'}.contains(key)) {
      _usage('unknown option --$key');
    }
  }
  if (mode == null) _usage('give one of --plan or --compare');

  final poolOut = values['pool-out'];
  if (poolOut == null) _usage('--pool-out is required');
  final scratchOut = values['scratch-out'];
  if (scratchOut == null) _usage('--scratch-out is required');

  try {
    assertScratchOutsidePool(poolOut, scratchOut);
    if (mode == '--plan') {
      runPlan(poolOut: poolOut, scratchOut: scratchOut);
      exit(0);
    }
    exit(runCompare(poolOut: poolOut, scratchOut: scratchOut));
  } on Check4Abort catch (abort) {
    stdout.writeln('');
    stdout.writeln('  ⛔ CHECK 4 ABORTED — nothing was replayed or compared.');
    stdout.writeln('     ${abort.message}');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    exit(1);
  }
}
