// ═══════════════════════════════════════════════════════════════════════════
// SEEN STATE — what the player has been SHOWN (docs/STEP8_POOL_LOADER.md §1).
//
// ⛔ KEYED ON THE COORDINATE ID, AS AN OPAQUE STRING. `pack_format.dart` fixes
// `formatPuzzleId` as the ONE definition of that id and deliberately ships no
// parser; a decomposer here would be a second definition, free to drift from
// it. Never the content hash — `h` is a build-time drift tripwire and PG1 is
// explicit that neither hash is ever what the client keys seen-state on. Never
// pack position, and never `i` as an offset.
//
// ⭐ THE CONSEQUENCE IS STRUCTURAL: because the id is opaque here, this store
// CANNOT scope by tier — that would mean parsing. Tier scoping, next-unseen and
// min-lastServedAt therefore all live LOADER-side, over a tier's id list. This
// type is a `{String -> DateTime}` record and nothing more.
// ═══════════════════════════════════════════════════════════════════════════

/// What the player has been shown, and when.
///
/// ⛔ `stamp` IS THE ONLY MUTATOR, AND THAT IS THE WHOLE DESIGN. Solved,
/// abandoned and skipped must all stamp identically, because the event being
/// recorded is that the player SAW the puzzle — the only thing "does this feel
/// like a repeat" turns on. **Uniformity here is the ABSENCE of any other
/// method to call, not a convention a caller has to remember.** A second
/// mutator (`markSolved`, `markAbandoned`) would make divergence expressible,
/// and therefore eventual.
abstract class SeenStateStore {
  /// When [id] was last SERVED, or null if it has never been served.
  ///
  /// `null` is the sole representation of unseen. There is deliberately no
  /// `bool isSeen` that could disagree with the timestamp.
  DateTime? lastServedAt(String id);

  /// Records that [id] was served at [at].
  void stamp(String id, DateTime at);
}

/// The in-memory implementation — phase 2's, for tests.
///
/// Phase 3's durable store implements the same two methods and drops in behind
/// this interface with no selection logic moving.
class InMemorySeenStateStore implements SeenStateStore {
  final Map<String, DateTime> _lastServed = <String, DateTime>{};

  @override
  DateTime? lastServedAt(String id) => _lastServed[id];

  @override
  void stamp(String id, DateTime at) => _lastServed[id] = at;

  /// How many distinct puzzles have been served. Test/diagnostic affordance;
  /// selection never reads it.
  int get seenCount => _lastServed.length;
}
