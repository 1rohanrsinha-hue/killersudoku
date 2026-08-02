import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:killer_engine/engine.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PG3 — PHASE D: PACK.
//
// Reads one shard's phase-C grades file, keeps the rows that graded SOLVED,
// routes each to a per-tier accumulator by OUR grader's tier, and writes up to
// three KPZ1 packs (docs/PG1_PACK_FORMAT.md §(b), §(c); docs/PG3_HARNESS.md §2).
//
// Run (FOREGROUND, from engine/):
//   dart run --enable-asserts tool/pg3_pack.dart \
//     --grades <grades_*.jsonl> --out-dir <dir> [--emission-cap <int>]
//
// ── ⛔ INVARIANT A — A CP-SAT CAP HIT ABORTS THE SHARD ─────────────────────
//
// PG3_HARNESS.md §1. Phase B adjudicates under a WALL-CLOCK ceiling, so the
// verdict for a candidate near it is NOT A FUNCTION OF THE CANDIDATE — it
// depends on machine load. Dropping an undecided row and continuing shifts
// every subsequent index in its tier, which is the position-in-pack corruption
// the id scheme exists to prevent, arriving through the GENERATOR rather than
// through the parser. Nothing throws, every count still agrees, and PG4 check 5
// passes; what fails is check 4, on nearly every record at once, pointing at
// "the pipeline drifted" with nothing naming the row that caused it.
//
// ⚠️ NOTHING UPSTREAM STOPS THIS TODAY, AND THAT IS WHY THE GUARD IS HERE.
// `run_hard_yield.py`'s score_gate fails only on a cells-mismatch or on zero
// gate coverage — NOT on abandonment. A shard with an abandoned row leaves
// phase B GREEN, and phase C counts the row as skipped and carries on.
//
// ⚠️ THE TRIGGER IS ANY `CpSatAbandoned`, NEVER phase B's `capHit` BOOLEAN.
// Two reasons, and both are load-bearing:
//   * `capHit` is model.py's `hit_cliff` — abandoned AND time_limit >= 60. A row
//     abandoned under a LOWER limit is still undecided and still
//     nondeterministic, so `capHit` is the narrower and wrong test.
//   * Phase C DOES NOT CARRY `capHit` FORWARD. Its skipped-row record is
//     {kind, id, label, graded, skippedBecause, puzzle} — the boolean is
//     dropped at the seam. `skippedBecause` is the only signal that survives.
//
// ⛔ ABORT MEANS ZERO WRITTEN — no pack, no PARTIAL pack, no manifest entry, no
// DONE marker. Structural, not an unwind path: records accumulate in memory and
// [writePacks] runs only after every row has validated. A streaming writer
// would already have flushed a partial pack, which is the gap made durable.
//
// ⛔ SEED RETIREMENT IS NOT HERE. "The re-run takes the NEXT strided seed" is
// the orchestrator's rule (PG3 commit 5). This tool has no notion of a next
// seed and must not acquire one.
//
// ── ⛔ ONE ABORT PATH, SEVERAL TRIGGERS ────────────────────────────────────
//
// A truncated grades file, a red phase C, a phase-A run that stopped short, an
// undecided row, and a PG4 PACK DUMP presented as a draw all mean the SAME
// thing on the SAME terms: [PackAbort], nothing written. There is no softer
// variant, because a shard that cannot be trusted end to end cannot contribute
// a trustworthy pack.
//
// ⚠️ THE LAST TRIGGER IS OF A DIFFERENT KIND, and is listed with the others
// only because it shares their terms. The first four say the shard is
// UNTRUSTWORTHY; the dump marker says the input WAS NEVER A SHARD. See
// [parseGrades].
//
// ── ⛔ WHAT THIS FILE DOES NOT DO ──────────────────────────────────────────
//
//   * NO DRAW-STOP. It consumes the whole grades file. Stopping production once
//     a tier is satisfied is the orchestrator's lever, not this one.
//   * NO MANIFEST SELECTION. It writes packs; which packs SHIP is phase E's
//     decision (PG3 commit 4). A pack on disk is not a pack in the manifest.
//   * NO DISCARDING OF GRADED KEEPERS. A keeper has already paid CP-SAT and
//     grading; over-target keepers are INVENTORY. Over-delivery is bounded by
//     stopping the draw and by manifest selection, never here.
//   * NO RANDOMNESS. `dart:math` is not imported, so there is no Random to
//     construct — the routing layer is structurally incapable of consuming draw
//     randomness (PG3_HARNESS.md §6). Same discipline hard_yield_grade.dart
//     already follows, which hand-rolls its own sqrt for exactly this reason.
//   * NO GENERATOR AND NO SOLVER. PG2 trigger 1: PG3 must not loop
//     KillerGenerator.generate. ⚠️ THE CHECK IS ON CLASS NAMES, NOT FILENAMES —
//     this file imports the barrel, and the barrel RE-EXPORTS
//     killer_generator.dart and killer_solver.dart, so a filename grep would
//     come back clean while KillerGenerator sat in the code:
//
//       grep -nE "KillerGenerator|KillerSolver|SolvedGridBuilder|countSolutions" \
//               engine/tool/pg3_pack.dart          ← must print nothing
//
// ── ⚠️ crypto IS A dev_dependency AND STAYS ONE ────────────────────────────
//
// The digest is computed HERE, tool-side. The canonical-bytes builder lives in
// engine/lib/src/kpz1.dart and has no package: import at all, so `engine/lib`
// stays dependency-free and the shipped app's footprint does not change
// (PG1 decision D3). The bar:
//
//   grep -nE "^import 'package:crypto" engine/lib/engine.dart engine/lib/src/*.dart
//                                                ← must print nothing
// ═══════════════════════════════════════════════════════════════════════════

/// Bumped DELIBERATELY when anything affecting the RNG stream or the partition
/// changes.
///
/// ⭐ THE HASH ENFORCES; THE VERSION EXPLAINS. This field gates nothing. It
/// exists so that a tripwire failure is diagnosable rather than merely loud.
const int kGeneratorVersion = 1;

/// Names the digest in every pack, so a reader never has to infer it from the
/// string length.
const String kHashAlgorithm = 'sha256-128';

/// The per-shard, per-tier emission ceiling.
///
/// ⚠️ OPTIONAL, WITH A DEFAULT — AND THAT IS A DELIBERATE REVERSAL. It was
/// proposed as a REQUIRED argument by analogy with `--dig-node-budget`, and the
/// analogy does not transfer. `--dig-node-budget` is required because its value
/// is PERSISTED ON EVERY ROW, which is what later made "795 nodes against a
/// 100,000 ceiling" a checkable claim. **Phase D writes no trailer**, and PG1's
/// pack schema is settled with no field for this — so a required argument would
/// buy a value that appears on stdout and nowhere else, at the cost of friction
/// on every shard invocation.
///
/// ⭐ IT IS A NET, NOT A POLICY, and it should never bind: a shard's keeper
/// count is already bounded by its candidate budget (~5,000), so this ceiling
/// is twenty times any plausible per-tier yield. Its job is to stop one
/// pathological shard writing an unbounded pack into an unattended run — the
/// same job, and the same justification, as keeping `SolverBudget.standard`
/// under PG2: convert an unbounded surprise into a bounded, REPORTED one.
///
/// ⛔ WHAT IT IS NOT: a discard policy. Keepers beyond it are COUNTED AND
/// LOGGED BY TIER, never silently dropped, and the effective value is printed
/// on every run.
const int kDefaultEmissionCap = 100000;

/// The phase-A envelope key a PG4 pack dump stamps on everything it emits.
///
/// ⛔ ITS PRESENCE ALONE IS THE REFUSAL SIGNAL — the VALUE is never read. A
/// guard keyed on a value can be defeated by a truthy/falsy mix-up; presence
/// cannot. See [parseGrades] for the failure this fences out.
///
/// ⭐ ONE DEFINITION. `tool/pack_dump.dart` imports this constant rather than
/// repeating the literal, because the guard is fail-closed only while the
/// writer and the reader agree on the key — two copies of a string that must
/// match is exactly the drift PG1's one-definition discipline rejects.
const String kDumpMarkerKey = 'dumpedFromPack';

/// The verdict string phase B writes for an UNDECIDED candidate.
///
/// ⚠️ Undecided, NOT "not a keeper". `MultipleSolutions` and `NoSolution` are
/// DECIDED verdicts and are routine, deterministic rejects — they are counted
/// and skipped. Only this one aborts.
const String kAbandonedVerdict = 'CpSatAbandoned';

/// Raised when a shard cannot be trusted end to end. Nothing has been written.
class PackAbort implements Exception {
  PackAbort(this.message);

  final String message;

  @override
  String toString() => 'PackAbort: $message';
}

Never _abort(String message) => throw PackAbort(message);

/// One record of a pack, per PG1 §(b).
class PackRecord {
  PackRecord({
    required this.id,
    required this.i,
    required this.p,
    required this.s,
    required this.h,
    required this.r,
  });

  /// The LRS key.
  final String id;

  /// ⛔ THE COORDINATE INDEX — AN IDENTIFIER, NOT AN OFFSET. Stored explicitly.
  /// In a freshly written pack it happens to equal array position, which is
  /// exactly what makes removing it look like a clean optimisation. Gaps are
  /// legal and expected: any post-generation filter leaves a hole while the
  /// surrounding records keep their identities.
  final int i;

  /// base64 canonical KPZ1 bytes — geometry, partition, sums, givens.
  final String p;

  /// base64 packed solution. NOT hashed (PG1 settled decision 3).
  final String s;

  /// The content hash. A build-time drift tripwire only, never what the client
  /// keys seen-state on.
  final String h;

  /// `hardestRung` — the raw difficulty signal behind the tier.
  final int r;

  Map<String, dynamic> toJson() => {
        'id': id,
        'i': i,
        'p': p,
        's': s,
        'h': h,
        'r': r,
      };
}

/// One pack file, per PG1 §(c).
class PackFile {
  PackFile({
    required this.packId,
    required this.config,
    required this.tier,
    required this.genSeed,
    required this.givens,
    required this.drawProfile,
    required this.records,
    required this.surplusBeyondCap,
  });

  final String packId;
  final GridConfig config;
  final Difficulty tier;
  final int genSeed;
  final int givens;

  /// ⚠️ THE BIAS APPLIED, NOT THE TIER PRODUCED. `drawProfile: "easy"` on a
  /// `tier: "hard"` pack is CORRECT — at 9x9 the profile inversion makes them
  /// anti-correlated, and every Hard keeper comes from an Easy-profile draw.
  /// Read through from phase A's envelope and never normalized to the tier.
  final String drawProfile;

  final List<PackRecord> records;

  /// Keepers the emission cap refused. Counted and reported; never silent.
  final int surplusBeyondCap;

  String get fileName => '$packId.json';

  Map<String, dynamic> toJson() => {
        'formatVersion': kPackFormatVersion,
        'packId': packId,
        // AUTHORITATIVE geometry (invariant #4). The "9x9" inside packId is a
        // label and must never be parsed for it.
        'boxRows': config.boxRows,
        'boxCols': config.boxCols,
        'tier': tier.name,
        'genSeed': genSeed,
        'givens': givens,
        'drawProfile': drawProfile,
        'canonicalLayoutVersion': kCanonicalLayoutVersion,
        'hashAlgorithm': kHashAlgorithm,
        'generatorVersion': kGeneratorVersion,
        'count': records.length,
        'puzzles': [for (final r in records) r.toJson()],
      };
}

/// A parsed, structurally validated phase-C grades file.
class ShardGrades {
  ShardGrades({
    required this.envelope,
    required this.rows,
    required this.trailer,
    required this.phaseAEnvelope,
  });

  /// Phase C's own envelope.
  final Map<String, dynamic> envelope;

  /// Every `kind: "grade"` row, in file order.
  final List<Map<String, dynamic>> rows;

  final Map<String, dynamic> trailer;

  /// Phase A's envelope, resolved through the nested chain. Carries the
  /// draw profile, the base seed and (dig arm only) the givens target.
  final Map<String, dynamic> phaseAEnvelope;

  int get genSeed => _requireInt(phaseAEnvelope, 'baseSeed');

  String get drawProfile {
    final value = phaseAEnvelope['difficultyProfile'];
    if (value is! String) {
      _abort('phase A envelope has no difficultyProfile — the drawProfile a '
          'pack records is READ THROUGH from the draw, never inferred');
    }
    return value;
  }

  /// 12 on the 9x9 Easy dig arm, 0 on every givens-free arm.
  ///
  /// Absent from `hard_yield_draw.dart`'s envelope entirely, which is why the
  /// fallback is 0 rather than an error: a givens-free draw has no such field
  /// to record.
  int get givens {
    final value = phaseAEnvelope['givensTarget'];
    if (value == null) return 0;
    if (value is! int) _abort('phase A givensTarget is not an integer: $value');
    return value;
  }
}

int _requireInt(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value is! int) {
    _abort('expected an integer at "$key", found ${value.runtimeType}');
  }
  return value;
}

Map<String, dynamic> _requireMap(Object? value, String what) {
  if (value is! Map<String, dynamic>) {
    _abort('expected $what to be a JSON object, found ${value.runtimeType}');
  }
  return value;
}

/// The content hash: the LEADING 16 bytes of the SHA-256 of [canonical],
/// base64url-encoded WITHOUT padding — 22 characters.
///
/// ⚠️ "Truncated" without naming WHICH END is itself a stability footgun, which
/// is why the leading-16 clause is part of the algorithm rather than prose
/// around it. 128 bits is deliberate and sufficient: this is a DRIFT TRIPWIRE,
/// not a security control — there is no adversary, only the question of whether
/// a deterministic pipeline still produces the byte-identical puzzle.
String contentHash(Uint8List canonical) {
  final digest = sha256.convert(canonical).bytes;
  return base64Url.encode(digest.sublist(0, 16)).replaceAll('=', '');
}

/// Parses and structurally validates a phase-C grades file.
///
/// Throws [PackAbort] — the single abort path — on a truncated file, a red
/// phase C, or a phase-A run that stopped short of its target.
ShardGrades parseGrades(List<String> lines) {
  final records = <Map<String, dynamic>>[];
  final meaningful = lines.where((l) => l.trim().isNotEmpty).toList();
  if (meaningful.isEmpty) _abort('the grades file is empty');

  for (int i = 0; i < meaningful.length; i++) {
    try {
      records.add(_requireMap(jsonDecode(meaningful[i]), 'line ${i + 1}'));
    } on FormatException catch (f) {
      _abort('line ${i + 1} is not valid JSON — $f');
    }
  }

  if (records.first['kind'] != 'envelope') {
    _abort('line 1 is kind=${records.first['kind']}, expected "envelope"');
  }
  // ⛔ NO TRAILER MEANS PHASE C WAS KILLED. The trailer is the one thing a
  // killed process structurally cannot write, which is what makes its absence a
  // reliable signal rather than a convention.
  if (records.length < 2 || records.last['kind'] != 'trailer') {
    _abort('the file does not end with a trailer — phase C was killed and this '
        'population is truncated. Same terms as any other abort: nothing is '
        'written.');
  }

  final envelope = records.first;
  final trailer = records.last;

  // ⭐ PHASE C's OWN GATE, ENFORCED STRUCTURALLY. Phase C prints "PHASE C IS
  // RED" and exits non-zero on a gate failure; reading that out of the file is
  // what makes it more than advice.
  if (trailer['gatePassed'] != true) {
    _abort('phase C recorded gatePassed=${trailer['gatePassed']} with failures '
        '${trailer['gateFailures']}. A grade we cannot corroborate is not a '
        'grade, so there is nothing legitimate to pack.');
  }

  final phaseB = _requireMap(envelope['sourceEnvelope'], "phase B's envelope");
  final phaseA = _requireMap(phaseB['sourceEnvelope'], "phase A's envelope");

  // ── ⛔ A PG4 PACK DUMP IS NOT A DRAW, AND MUST NEVER BE PACKED ───────────
  //
  // Checked BEFORE any question about the QUALITY of the draw, because this is
  // a categorical statement that the input is not a draw at all.
  //
  // PG4 validates uniqueness by decoding shipped packs back into phase-A-shaped
  // JSONL (`tool/pack_dump.dart`) so phase B runs unchanged. That file is
  // structurally indistinguishable from a draw to everything downstream — which
  // is the point, and also the hazard. Were one to reach here, phase D would
  // read `baseSeed`, `difficultyProfile` and `givensTarget` out of this very
  // envelope and write a pack under an ALREADY-EXISTING packId, re-indexed from
  // 0 — silently reassigning every id in the shipped pack to a different puzzle.
  //
  // ⛔ AND IT WOULD LOOK PERFECT. Nothing throws, `count == puzzles.length`
  // holds, `id == formatPuzzleId(packId, i)` holds, and PG4 check 5 passes. It
  // is the LRS-corrupting renumber arriving through the VALIDATOR — the one
  // direction neither PG1's reader-side warning (never infer `i` from array
  // position) nor invariant A (never create the gap) covers, because both
  // assume the input came from a draw.
  //
  // ⚠️ PRESENCE, NOT VALUE. The guard is fail-CLOSED: it keys on something only
  // a dump HAS, never on something a draw is expected to lack. A guard of the
  // latter shape fails OPEN the moment a future dump grows a field.
  if (phaseA.containsKey(kDumpMarkerKey)) {
    _abort('the phase A envelope carries "$kDumpMarkerKey" '
        '(${phaseA[kDumpMarkerKey]}) — this is a PG4 PACK DUMP, not a draw. '
        'Packing it would write a pack under an ALREADY-EXISTING packId, '
        're-indexed from 0, silently reassigning every id in the shipped pack '
        'to a different puzzle: nothing throws, count == puzzles.length holds, '
        'id == formatPuzzleId(packId, i) holds, and PG4 check 5 passes. That '
        'is the LRS-corrupting renumber arriving through the VALIDATOR. '
        'Nothing is written. A dump is validated, never packed.');
  }

  // ⚠️ DEFENCE IN DEPTH. The real abort for a short phase-A run happens in the
  // ORCHESTRATOR, before phase B ever starts (PG3 commit 5) — a shard whose
  // draw stopped early is not worth adjudicating. This is the same rule
  // enforced one more time at the last place that can still refuse to write.
  if (phaseB['sourceComplete'] == false) {
    _abort('phase A stopped SHORT of its target (sourceComplete=false): its '
        'attempt cap or wall stop tripped, so the drawn population is not the '
        'one the shard was asked for.');
  }

  final rows = <Map<String, dynamic>>[];
  for (int i = 1; i < records.length - 1; i++) {
    final kind = records[i]['kind'];
    if (kind != 'grade') {
      _abort('line ${i + 1} is kind=$kind between the envelope and the '
          'trailer, expected "grade"');
    }
    rows.add(records[i]);
  }

  return ShardGrades(
    envelope: envelope,
    rows: rows,
    trailer: trailer,
    phaseAEnvelope: phaseA,
  );
}

/// What one shard produced, for the report.
class PackOutcome {
  PackOutcome({
    required this.packs,
    required this.skippedByVerdict,
    required this.skippedByOutcome,
  });

  final List<PackFile> packs;

  /// Decided-but-not-unique verdicts, counted. Routine rejects.
  final Map<String, int> skippedByVerdict;

  /// Graded rows that did not solve — `stalled`, counted.
  final Map<String, int> skippedByOutcome;
}

/// One kept puzzle and the rung it required, carried TOGETHER.
///
/// ⚠️ DELIBERATELY ONE ACCUMULATOR, NOT TWO PARALLEL LISTS. An earlier shape
/// held puzzles in one list and rungs in another, read back as
/// `rungs[tier]![i]`. That was correct only because both lists were appended in
/// lockstep and the emission-cap branch skipped both — a whole-block property,
/// invisible at either append site, and it would break silently the moment any
/// path added to one list without the other. The rung would then be attached to
/// the WRONG puzzle, `r` would disagree with the tier the record was routed by,
/// and PG4 check 5 would fail on a pack whose every other field was perfect.
/// Pairing them removes the class of bug rather than testing for it.
class _Keeper {
  _Keeper(this.puzzle, this.rung);

  final KillerPuzzle puzzle;
  final int rung;
}

const Kpz1 _kpz1 = Kpz1();
const TierTable _tierTable = TierTable();

/// Routes graded keepers into per-tier packs.
///
/// Throws [PackAbort] before anything is built when an undecided row is present.
PackOutcome buildPacks(ShardGrades grades, {required int emissionCap}) {
  // ── INVARIANT A, CHECKED OVER THE WHOLE SHARD BEFORE ANY ROW IS ROUTED ──
  for (final row in grades.rows) {
    if (row['graded'] == false && row['skippedBecause'] == kAbandonedVerdict) {
      _abort(
        'row ${row['id']} is $kAbandonedVerdict — UNDECIDED, not merely a '
        'non-keeper. Its verdict is a function of the wall clock rather than '
        'of the candidate, so dropping it would shift every subsequent index '
        'in its tier and silently corrupt the LRS key. The shard is abandoned '
        'and NOTHING is written; the re-run takes the NEXT strided seed.',
      );
    }
  }

  final skippedByVerdict = <String, int>{};
  final skippedByOutcome = <String, int>{};
  final accumulators = <Difficulty, List<_Keeper>>{};
  final surplus = <Difficulty, int>{};

  for (final row in grades.rows) {
    if (row['graded'] != true) {
      // DECIDED, and not a keeper: MultipleSolutions and NoSolution are routine
      // and deterministic. Counted, never fatal — a shard whose rows are 80%
      // MultipleSolutions is a NORMAL shard.
      final why = '${row['skippedBecause']}';
      skippedByVerdict[why] = (skippedByVerdict[why] ?? 0) + 1;
      continue;
    }

    final outcome = '${row['outcome']}';
    if (outcome != 'solved') {
      // Stalled: unique but not deducible by our ladder. Expected, and one of
      // the pipeline's most valuable numbers — a tier-histogram row, never an
      // error. (A contradiction would already have made phase C red.)
      skippedByOutcome[outcome] = (skippedByOutcome[outcome] ?? 0) + 1;
      continue;
    }

    final id = '${row['id']}';
    final puzzle = KillerPuzzle.fromJson(
      _requireMap(row['puzzle'], 'the puzzle payload on row $id'),
    );

    if (puzzle.solution == null) {
      _abort('row $id graded solved but carries no solution. The record\'s `s` '
          'field cannot be built, and PG4 check 2 would have nothing to '
          'compare the givens against.');
    }

    final r = _requireInt(row, 'hardestRung');

    // ⭐ TIER IS RE-DERIVED HERE, FROM THE STORED RUNG, AND CROSS-CHECKED.
    // Routing by the re-derived tier is what makes PG4 check 5's
    // `tierFor(r, config) == pack.tier` a CHECKED REDUNDANCY rather than a
    // tautology. A disagreement is not a mis-labelled row to re-route silently:
    // it means phase C and phase D read different tier tables, which is an
    // engine bug.
    final derived = _tierTable.tierFor(r, puzzle.config);
    final recorded = '${row['tier']}';
    if (derived.name != recorded) {
      _abort('row $id: phase C recorded tier "$recorded" but '
          'TierTable.tierFor($r) re-derives "${derived.name}". The two halves '
          'of the pipeline disagree about the tier table — an engine bug, not '
          'a bad row.');
    }

    final bucket = accumulators.putIfAbsent(derived, () => <_Keeper>[]);
    if (bucket.length >= emissionCap) {
      // ⛔ COUNTED AND REPORTED, NEVER SILENTLY DROPPED — and this branch should
      // never be reached in a real run.
      surplus[derived] = (surplus[derived] ?? 0) + 1;
      continue;
    }
    bucket.add(_Keeper(puzzle, r));
  }

  final genSeed = grades.genSeed;
  final drawProfile = grades.drawProfile;
  final givens = grades.givens;

  final packs = <PackFile>[];
  // Difficulty.values rather than the map's keys, so pack order is the tier
  // order and not hash order — deterministic output for a deterministic input.
  for (final tier in Difficulty.values) {
    final keepers = accumulators[tier];
    // ⛔ AN EMPTY TIER WRITES NO PACK, not a `count: 0` file the manifest would
    // then have to carry forever. At 9x9 the Easy accumulator on the
    // Medium/Hard arm is structurally empty — that is the profile inversion,
    // not a fault.
    if (keepers == null || keepers.isEmpty) continue;

    final config = keepers.first.puzzle.config;
    final packId = formatPackId(config, tier, genSeed);
    final records = <PackRecord>[];

    for (int i = 0; i < keepers.length; i++) {
      final puzzle = keepers[i].puzzle;

      // ── WRITE-TIME CHECKED REDUNDANCIES (PG4 check 5, asserted HERE too) ──
      if (puzzle.config != config) {
        _abort('$packId record $i has geometry ${puzzle.config}, but the pack '
            'is ${config.boxRows}x${config.boxCols}');
      }

      final canonical = _kpz1.encode(puzzle);
      final actualGivens = _countGivenNibbles(canonical, config);
      if (actualGivens != givens) {
        _abort('$packId record $i encodes $actualGivens givens, but the pack '
            'declares $givens. PG4 check 5 compares exactly this.');
      }

      final id = formatPuzzleId(packId, i);
      records.add(PackRecord(
        id: id,
        i: i,
        p: base64.encode(canonical),
        s: base64.encode(
          _kpz1.packCells(puzzle.solution!, config, allowEmpty: false),
        ),
        h: contentHash(canonical),
        r: keepers[i].rung,
      ));
    }

    packs.add(PackFile(
      packId: packId,
      config: config,
      tier: tier,
      genSeed: genSeed,
      givens: givens,
      drawProfile: drawProfile,
      records: records,
      surplusBeyondCap: surplus[tier] ?? 0,
    ));
  }

  return PackOutcome(
    packs: packs,
    skippedByVerdict: skippedByVerdict,
    skippedByOutcome: skippedByOutcome,
  );
}

/// Counts non-zero `givenGrid` nibbles in an encoded blob.
///
/// Read off the ENCODED BYTES rather than off the board, because it is the
/// encoding PG4 compares against `pack.givens`.
int _countGivenNibbles(Uint8List canonical, GridConfig config) {
  final n = config.totalCells;
  final offset = canonical.length - ((n + 1) ~/ 2);
  var count = 0;
  for (int i = 0; i < n; i++) {
    final b = canonical[offset + (i >> 1)];
    final v = i.isEven ? (b >> 4) & 0x0F : b & 0x0F;
    if (v != 0) count++;
  }
  return count;
}

/// Writes each pack to [outDir]. Called ONLY after every row has validated.
void writePacks(List<PackFile> packs, String outDir) {
  final dir = Directory(outDir);
  dir.createSync(recursive: true);
  for (final pack in packs) {
    File('${dir.path}/${pack.fileName}')
        .writeAsStringSync('${jsonEncode(pack.toJson())}\n');
  }
}

/// The whole phase: parse, validate, build, write.
///
/// ⭐ [writePacks] is the LAST statement, and that ordering is what makes "zero
/// written" structural rather than an unwind path — every [PackAbort] above it
/// leaves the out-dir untouched.
PackOutcome runPhaseD({
  required List<String> gradeLines,
  required String outDir,
  int emissionCap = kDefaultEmissionCap,
}) {
  final grades = parseGrades(gradeLines);
  final outcome = buildPacks(grades, emissionCap: emissionCap);
  writePacks(outcome.packs, outDir);
  return outcome;
}

// ── CLI ────────────────────────────────────────────────────────────────────

const String _usageText = '''
usage: dart run --enable-asserts tool/pg3_pack.dart \\
         --grades <grades_*.jsonl> --out-dir <path> [--emission-cap <int>]

REQUIRED:
  --grades         one shard's phase-C grades file
  --out-dir        where this shard's packs are written

OPTIONAL:
  --emission-cap   default $kDefaultEmissionCap. A per-tier NET that should
                   never bind; keepers beyond it are COUNTED AND REPORTED, never
                   silently dropped.

NOT arguments, deliberately — all read from phase A's envelope through the
nested chain, so there is ONE source and nothing to drift:
  genSeed (baseSeed), drawProfile (difficultyProfile), givens (givensTarget).
''';

Never _usage(String message) {
  stdout.writeln('');
  stdout.writeln('  ARGUMENT ERROR: $message');
  stdout.writeln('');
  stdout.writeln(_usageText);
  exit(2);
}

void main(List<String> argv) {
  final values = <String, String>{};
  for (int i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (!token.startsWith('--')) _usage('unexpected positional "$token"');
    final key = token.substring(2);
    if (i + 1 >= argv.length) _usage('--$key needs a value');
    if (values.containsKey(key)) _usage('--$key given more than once');
    values[key] = argv[++i];
  }
  for (final key in values.keys) {
    if (!const {'grades', 'out-dir', 'emission-cap'}.contains(key)) {
      _usage('unknown option --$key');
    }
  }

  final gradesPath = values['grades'];
  if (gradesPath == null) _usage('--grades is required');
  final outDir = values['out-dir'];
  if (outDir == null) _usage('--out-dir is required');

  var emissionCap = kDefaultEmissionCap;
  final rawCap = values['emission-cap'];
  if (rawCap != null) {
    final parsed = int.tryParse(rawCap);
    if (parsed == null || parsed < 1) {
      _usage('--emission-cap must be a positive integer, got "$rawCap"');
    }
    emissionCap = parsed;
  }

  final input = File(gradesPath);
  if (!input.existsSync()) _usage('no such file: $gradesPath');

  stdout.writeln('══ PG3 PHASE D — PACK ══════════════════════════════════════');
  stdout.writeln('[pg3d] in:  $gradesPath');
  stdout.writeln('[pg3d] out: $outDir');
  stdout.writeln('[pg3d] emission cap: $emissionCap  (a net; should never bind)');
  stdout.writeln('');

  final PackOutcome outcome;
  try {
    outcome = runPhaseD(
      gradeLines: input.readAsLinesSync(),
      outDir: outDir,
      emissionCap: emissionCap,
    );
  } on PackAbort catch (abort) {
    stdout.writeln('');
    stdout.writeln('  ⛔ SHARD ABORTED — NOTHING WAS WRITTEN.');
    stdout.writeln('     ${abort.message}');
    stdout.writeln('');
    stdout.writeln('  No pack, no partial pack, no manifest entry, no DONE '
        'marker. Re-run with the');
    stdout.writeln('  NEXT strided seed — this one is spent.');
    stdout.writeln(
        '════════════════════════════════════════════════════════════');
    exit(1);
  }

  for (final pack in outcome.packs) {
    stdout.writeln('[pg3d] ${pack.packId.padRight(24)} '
        '${pack.records.length.toString().padLeft(6)} records   '
        'givens=${pack.givens}  drawProfile=${pack.drawProfile}');
    if (pack.surplusBeyondCap > 0) {
      stdout.writeln('[pg3d]   ⚠️ ${pack.surplusBeyondCap} keeper(s) beyond the '
          'emission cap — COUNTED, not silently dropped.');
    }
  }
  if (outcome.packs.isEmpty) {
    stdout.writeln('[pg3d] no tier produced a keeper — no pack written.');
  }

  stdout.writeln('');
  for (final entry in outcome.skippedByVerdict.entries) {
    stdout.writeln('[pg3d] skipped ${entry.key.padRight(20)} ${entry.value}'
        '   (decided, not a keeper)');
  }
  for (final entry in outcome.skippedByOutcome.entries) {
    stdout.writeln('[pg3d] skipped ${entry.key.padRight(20)} ${entry.value}'
        '   (unique, not deducible by our ladder)');
  }

  stdout.writeln('');
  stdout.writeln('⚠️ A PACK ON DISK IS NOT A PACK IN THE MANIFEST. Which packs '
      'SHIP is phase E\'s');
  stdout.writeln('   decision; over-target keepers are RESERVE, not waste.');
  stdout.writeln('════════════════════════════════════════════════════════════');
}
