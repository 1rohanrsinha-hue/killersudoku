"""Loader, parser and structural validator for the spike corpus.

Pure standard library -- this module deliberately does NOT import ortools.
Phase 0 has to be able to fail for parse reasons alone; if it could also fail
for solver reasons, a red run would not tell us which half was wrong.

Read `spike/corpus/README.md` before changing anything here. The entry schema,
the proxy warning, the censoring semantics and the `solutionsFound` caveat are
all defined there and are only mirrored here.

Parse errors raise `CorpusError`. Nothing here asserts: the engine's own
`KillerPuzzle.fromJson` validates via `FormatException` rather than `assert`
because release AOT strips asserts, and while Python has no equivalent strip,
matching the discipline keeps the two readers comparable.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

# The corpus lives two directories up from this file, not at a path derived
# from the caller's cwd -- so the tool answers the same from anywhere.
CORPUS_DIR = Path(__file__).resolve().parent.parent / "corpus"

PROXY_FILE = CORPUS_DIR / "characterization_9x9_proxy.json"
GOLDEN_FILE = CORPUS_DIR / "golden_agreement.json"

SUPPORTED_CORPUS_VERSION = 1
SUPPORTED_PUZZLE_SCHEMA_VERSION = 1

VERDICTS = frozenset(
    {"UniqueSolution", "MultipleSolutions", "NoSolution", "SearchAbandoned"}
)

# Excluded from the CORRECTNESS gate, by id, with the reason carried alongside
# so no caller can drop it silently. Its own `source` field says it best: the
# abandonment is a COST fact about a deliberately starved run, NOT a statement
# about the puzzle -- the same puzzle is decidable unbounded at golden/S3/00.
# Comparing any other solver's verdict against it is a category error.
GATE_EXCLUSIONS: dict[str, str] = {
    "golden/INSTRUMENT/00": (
        "starved to budgetNodes=1 on purpose; SearchAbandoned here is a cost "
        "fact about the instrument, not a property of the puzzle "
        "(same puzzle decided at golden/S3/00, duplicateOf char9/A)"
    )
}


# ⚠️ THE TAIL IS 10, NOT 11 -- and the difference is an off-by-one against a
# falsifiable bar. Censored entries number 11: the 10 proxy partitions this
# engine could not decide, PLUS golden/INSTRUMENT/00, which is starved to one
# node on purpose and duplicates char9/A, a DECIDED puzzle. INSTRUMENT/00 is
# therefore not a tail puzzle at all.
#
# This constant is the size the prediction committed at
# spike/corpus/README.md §7 was written for. It is NOT the definition of the
# tail -- `tail_entries()` DERIVES that from the corpus. It exists so that a
# divergence between the two refuses to score, rather than quietly scoring a
# different population against bars written for this one.
PREDICTION_TAIL_SIZE = 10


class CorpusError(Exception):
    """Raised when the corpus does not match the schema this reader expects."""


def cage_sum_bounds(n: int, size: int) -> tuple[int, int]:
    """Smallest and largest sum a repeat-free `size`-cell cage can reach on 1..n.

    Named rather than inlined so the self-check's demonstration exercises THIS
    function -- a demonstration against a copied formula proves nothing about
    the one `check_structure` actually calls.
    """
    lo = sum(range(1, size + 1))
    hi = sum(range(n, n - size, -1))
    return lo, hi


# (n, size, expected_lo, expected_hi) -- worked by hand, printed by the
# self-check so the arithmetic is demonstrated rather than asserted. The
# 9x9 size-9 row is the Rule of 45 falling out of the same formula: a full
# region admits exactly one sum, so lo == hi == 45.
BOUNDS_DEMO_CASES: tuple[tuple[int, int, int, int], ...] = (
    (6, 2, 3, 11),
    (6, 4, 10, 18),
    (9, 2, 3, 17),
    (9, 3, 6, 24),
    (9, 9, 45, 45),
)


@dataclass(frozen=True)
class Cage:
    total: int
    cells: tuple[tuple[int, int], ...]

    @property
    def size(self) -> int:
        return len(self.cells)


@dataclass(frozen=True)
class Puzzle:
    """`KillerPuzzle.toJson()` as parsed.

    Geometry is `box_rows` x `box_cols` and is read from the payload, never
    assumed to be 9x9 (CLAUDE.md invariant #4). `box_rows` is the box HEIGHT
    and `box_cols` the box WIDTH -- established from the data, not by
    convention: every 6x6 solution in the corpus validates under 2h x 3w and
    fails under 3h x 2w.
    """

    box_rows: int
    box_cols: int
    cells: tuple[int, ...]
    solution: tuple[int, ...] | None
    cages: tuple[Cage, ...]

    @property
    def n(self) -> int:
        return self.box_rows * self.box_cols

    def index(self, r: int, c: int) -> int:
        return r * self.n + c

    def rows(self) -> list[list[tuple[int, int]]]:
        return [[(r, c) for c in range(self.n)] for r in range(self.n)]

    def cols(self) -> list[list[tuple[int, int]]]:
        return [[(r, c) for r in range(self.n)] for c in range(self.n)]

    def boxes(self) -> list[list[tuple[int, int]]]:
        out: list[list[tuple[int, int]]] = []
        for r0 in range(0, self.n, self.box_rows):
            for c0 in range(0, self.n, self.box_cols):
                out.append(
                    [
                        (r0 + i, c0 + j)
                        for i in range(self.box_rows)
                        for j in range(self.box_cols)
                    ]
                )
        return out

    def givens(self) -> list[tuple[int, int, int]]:
        """(row, col, digit) for every pre-filled cell. Empty is 0."""
        out: list[tuple[int, int, int]] = []
        for r in range(self.n):
            for c in range(self.n):
                v = self.cells[self.index(r, c)]
                if v != 0:
                    out.append((r, c, v))
        return out

    @property
    def caged_cell_count(self) -> int:
        return sum(cage.size for cage in self.cages)

    @property
    def is_complete_partition(self) -> bool:
        """True iff the cages tile the whole grid.

        Reported, never assumed: 14 of the 76 golden entries carry 0, 1 or 2
        cages alongside real givens, and they are exactly the hand-built traps
        a model must not be allowed to skip.
        """
        return self.caged_cell_count == self.n * self.n


@dataclass(frozen=True)
class Entry:
    id: str
    label: str
    population: str
    grid: str
    budget_nodes: int
    verdict: str
    nodes_visited: int
    censored: bool
    puzzle: Puzzle
    solutions_found: int | None
    recorded_verdict: str | None
    duplicate_of: str | None
    proxy_warning: str | None

    @property
    def is_decided(self) -> bool:
        """A verdict our engine actually proved.

        `SearchAbandoned` proves NOTHING -- not unique, not non-unique -- so a
        censored entry cannot participate in a correctness comparison at all.
        """
        return self.verdict != "SearchAbandoned"

    @property
    def excluded_from_gate(self) -> str | None:
        return GATE_EXCLUSIONS.get(self.id)


@dataclass(frozen=True)
class Corpus:
    corpus_id: str
    engine_commit: str
    fixtures_recorded_at: str
    entries: tuple[Entry, ...]
    path: Path


def _require(condition: bool, message: str) -> None:
    if not condition:
        raise CorpusError(message)


def _parse_puzzle(raw: dict, where: str) -> Puzzle:
    _require(
        raw.get("v") == SUPPORTED_PUZZLE_SCHEMA_VERSION,
        f"{where}: puzzle schema v={raw.get('v')!r}, "
        f"expected {SUPPORTED_PUZZLE_SCHEMA_VERSION}",
    )
    box_rows = raw["boxRows"]
    box_cols = raw["boxCols"]
    _require(
        isinstance(box_rows, int) and isinstance(box_cols, int),
        f"{where}: boxRows/boxCols must be ints",
    )
    _require(
        box_rows > 0 and box_cols > 0,
        f"{where}: degenerate geometry {box_rows}x{box_cols}",
    )
    n = box_rows * box_cols

    cells = raw["cells"]
    _require(
        len(cells) == n * n,
        f"{where}: cells length {len(cells)}, expected {n * n}",
    )
    for i, v in enumerate(cells):
        _require(
            isinstance(v, int) and 0 <= v <= n,
            f"{where}: cells[{i}]={v!r} outside 0..{n}",
        )

    solution = raw.get("solution")
    if solution is not None:
        _require(
            len(solution) == n * n,
            f"{where}: solution length {len(solution)}, expected {n * n}",
        )
        for i, v in enumerate(solution):
            _require(
                isinstance(v, int) and 1 <= v <= n,
                f"{where}: solution[{i}]={v!r} outside 1..{n}",
            )

    cages: list[Cage] = []
    for k, raw_cage in enumerate(raw["cages"]):
        coords: list[tuple[int, int]] = []
        for pair in raw_cage["cells"]:
            _require(
                len(pair) == 2,
                f"{where}: cage {k} cell {pair!r} is not a [row, col] pair",
            )
            r, c = pair
            _require(
                0 <= r < n and 0 <= c < n,
                f"{where}: cage {k} cell ({r},{c}) outside the {n}x{n} grid",
            )
            coords.append((r, c))
        _require(coords != [], f"{where}: cage {k} is empty")
        cages.append(Cage(total=raw_cage["sum"], cells=tuple(coords)))

    return Puzzle(
        box_rows=box_rows,
        box_cols=box_cols,
        cells=tuple(cells),
        solution=tuple(solution) if solution is not None else None,
        cages=tuple(cages),
    )


def parse_puzzle(raw: dict, where: str) -> Puzzle:
    """Public alias for `_parse_puzzle` -- ONE parser, no second copy.

    `candidates_io` reads a different envelope (Phase A's JSONL) around the SAME
    `KillerPuzzle.toJson()` payload. It delegates here rather than parsing the
    payload itself, so the [r,c]/transpose bug class cannot be reintroduced by a
    second reader. Zero behaviour change: this forwards and nothing else.
    """
    return _parse_puzzle(raw, where)


def _parse_entry(raw: dict) -> Entry:
    entry_id = raw["id"]
    verdict = raw["verdict"]
    _require(verdict in VERDICTS, f"{entry_id}: unknown verdict {verdict!r}")
    return Entry(
        id=entry_id,
        label=raw["label"],
        population=raw["population"],
        grid=raw["grid"],
        budget_nodes=raw["budgetNodes"],
        verdict=verdict,
        nodes_visited=raw["nodesVisited"],
        censored=raw["censored"],
        puzzle=_parse_puzzle(raw["puzzle"], entry_id),
        solutions_found=raw.get("solutionsFound"),
        recorded_verdict=raw.get("recordedVerdict"),
        duplicate_of=raw.get("duplicateOf"),
        proxy_warning=raw.get("proxyWarning"),
    )


def load_corpus(path: Path) -> Corpus:
    with path.open(encoding="utf-8") as handle:
        raw = json.load(handle)
    _require(
        raw.get("corpusVersion") == SUPPORTED_CORPUS_VERSION,
        f"{path.name}: corpusVersion={raw.get('corpusVersion')!r}, "
        f"expected {SUPPORTED_CORPUS_VERSION}",
    )
    entries = tuple(_parse_entry(e) for e in raw["entries"])
    _require(
        len(entries) == raw["entryCount"],
        f"{path.name}: entryCount={raw['entryCount']} but {len(entries)} entries",
    )
    return Corpus(
        corpus_id=raw["corpusId"],
        engine_commit=raw["engineCommit"],
        fixtures_recorded_at=raw["fixturesRecordedAt"],
        entries=entries,
        path=path,
    )


def load_all() -> tuple[Corpus, Corpus]:
    """(golden, proxy) -- golden first, because it is the cheaper gate."""
    return load_corpus(GOLDEN_FILE), load_corpus(PROXY_FILE)


def gate_entries(corpora: tuple[Corpus, ...]) -> list[Entry]:
    """PHASE 1's population: entries our engine actually DECIDED.

    A censored entry proves nothing, so it cannot be compared against. Note
    that `is_decided` alone already removes golden/INSTRUMENT/00 here, which is
    why the exclusion list is defense in depth at this phase and not
    load-bearing -- see `tail_entries`, where it becomes decisive.
    """
    return [
        e
        for c in corpora
        for e in c.entries
        if e.is_decided and e.excluded_from_gate is None
    ]


def tail_entries(corpora: tuple[Corpus, ...]) -> list[Entry]:
    """PHASE 2's population: the censored tail, MINUS gate exclusions.

    ⚠️ This is where GATE_EXCLUSIONS earns its keep. Censored alone is 11;
    censored-minus-exclusions is 10, the set the §7 prediction was written
    for. Deriving the tail through this function is what makes it structurally
    impossible for Phase 2 to time 11 entries and score the result against
    10-entry bars.

    The excluded entry is golden/INSTRUMENT/00: starved to one node
    deliberately, and a duplicate of char9/A, which is decided. Its
    abandonment is a fact about the instrument, not about a puzzle -- so it
    belongs to no tail.
    """
    return [
        e
        for c in corpora
        for e in c.entries
        if not e.is_decided and e.excluded_from_gate is None
    ]


# -- Phase 0 validation -------------------------------------------------------


@dataclass(frozen=True)
class Violation:
    entry_id: str
    check: str
    detail: str

    def __str__(self) -> str:
        return f"{self.entry_id}  [{self.check}]  {self.detail}"


@dataclass(frozen=True)
class BoundsDemoRow:
    n: int
    size: int
    got_lo: int
    got_hi: int
    expected_lo: int
    expected_hi: int

    @property
    def ok(self) -> bool:
        return (self.got_lo, self.got_hi) == (self.expected_lo, self.expected_hi)


def demonstrate_cage_sum_bounds() -> list[BoundsDemoRow]:
    """Run `cage_sum_bounds` against hand-worked cases so it is shown correct.

    Printed by the self-check before any entry is validated. If this is wrong,
    every cage-sum-bounds result below it is meaningless, so it goes first.
    """
    return [
        BoundsDemoRow(n, size, *cage_sum_bounds(n, size), lo, hi)
        for n, size, lo, hi in BOUNDS_DEMO_CASES
    ]


def check_structure(entry: Entry) -> list[Violation]:
    """Checks that hold on EVERY entry, solution or not."""
    out: list[Violation] = []
    p = entry.puzzle

    def add(check: str, detail: str) -> None:
        out.append(Violation(entry.id, check, detail))

    seen: dict[tuple[int, int], int] = {}
    for k, cage in enumerate(p.cages):
        if len(set(cage.cells)) != cage.size:
            add("cage-self-overlap", f"cage {k} repeats a cell")
        for cell in cage.cells:
            if cell in seen:
                add(
                    "cage-overlap",
                    f"cell {cell} claimed by cages {seen[cell]} and {k}",
                )
            seen[cell] = k
        if cage.size <= p.n:
            lo, hi = cage_sum_bounds(p.n, cage.size)
            if not lo <= cage.total <= hi:
                add(
                    "cage-sum-bounds",
                    f"cage {k} size {cage.size} sum {cage.total} outside {lo}..{hi}",
                )
        else:
            add("cage-size", f"cage {k} holds {cage.size} cells, above {p.n} digits")

    if entry.censored != (entry.verdict == "SearchAbandoned"):
        add(
            "censored-flag",
            f"censored={entry.censored} but verdict={entry.verdict}",
        )
    # README section 4: when censored, nodesVisited equals budgetNodes EXACTLY
    # by construction -- the budget check runs before the counter increments.
    if entry.censored and entry.nodes_visited != entry.budget_nodes:
        add(
            "censored-node-exactness",
            f"nodesVisited={entry.nodes_visited} != budgetNodes={entry.budget_nodes}",
        )
    # README section 4: solutionsFound appears ONLY on SearchAbandoned.
    if entry.solutions_found is not None and not entry.censored:
        add(
            "solutions-found-placement",
            f"solutionsFound={entry.solutions_found} on a decided entry",
        )
    if entry.recorded_verdict is not None and entry.recorded_verdict != entry.verdict:
        add(
            "recorded-verdict",
            f"recorded={entry.recorded_verdict} but verdict={entry.verdict}",
        )
    return out


def check_solution(entry: Entry) -> list[Violation]:
    """Checks that need a stored solution. Skipped where there is none.

    This is the load-bearing half of Phase 0: it re-derives rows, columns,
    boxes and cages from the geometry THIS reader parsed, and confirms the
    engine's own stored solution satisfies them. A boxRows/boxCols transpose or
    an [r,c]/[c,r] flip cannot survive it, which is what lets a Phase 1
    disagreement be attributed to the model rather than the parser.
    """
    out: list[Violation] = []
    p = entry.puzzle
    solution = p.solution
    if solution is None:
        return out

    def add(check: str, detail: str) -> None:
        out.append(Violation(entry.id, check, detail))

    expected = set(range(1, p.n + 1))

    def digits(cells: list[tuple[int, int]]) -> list[int]:
        return [solution[p.index(r, c)] for r, c in cells]

    for i, unit in enumerate(p.rows()):
        if set(digits(unit)) != expected:
            add("row", f"row {i} is not a permutation of 1..{p.n}")
    for i, unit in enumerate(p.cols()):
        if set(digits(unit)) != expected:
            add("col", f"col {i} is not a permutation of 1..{p.n}")
    for i, unit in enumerate(p.boxes()):
        if set(digits(unit)) != expected:
            add(
                "box",
                f"box {i} is not a permutation of 1..{p.n} "
                f"(geometry {p.box_rows}h x {p.box_cols}w)",
            )

    for k, cage in enumerate(p.cages):
        vals = digits(list(cage.cells))
        if sum(vals) != cage.total:
            add("cage-sum", f"cage {k} sums to {sum(vals)}, target {cage.total}")
        if len(set(vals)) != len(vals):
            add("cage-no-repeat", f"cage {k} repeats a digit in the solution")

    for r, c, v in p.givens():
        if solution[p.index(r, c)] != v:
            add(
                "given",
                f"given ({r},{c})={v} but solution has {solution[p.index(r, c)]}",
            )
    return out


def check_duplicate_pairs(corpora: tuple[Corpus, ...]) -> list[Violation]:
    """Entries carrying `duplicateOf` must really hold the same puzzle.

    Cross-file, so it exercises the parser on both files at once: a payload
    that parses differently depending on which file it came from shows up here
    and nowhere else.
    """
    by_id = {e.id: e for corpus in corpora for e in corpus.entries}
    out: list[Violation] = []
    for entry in by_id.values():
        if entry.duplicate_of is None:
            continue
        other = by_id.get(entry.duplicate_of)
        if other is None:
            out.append(
                Violation(
                    entry.id,
                    "duplicate-missing",
                    f"duplicateOf={entry.duplicate_of} not present in either file",
                )
            )
        elif entry.puzzle != other.puzzle:
            out.append(
                Violation(
                    entry.id,
                    "duplicate-mismatch",
                    f"payload differs from {entry.duplicate_of}",
                )
            )
    return out
