"""Spike runner.

    ../.venv/bin/python run_spike.py selftest

⛔ CP-SAT is a LEAD, not a plan. A one-day spike is OWED and the decision is
Amit's. This tool RUNS that spike to produce a measured verdict; it adopts
nothing, ships nothing, and nothing in `engine/` or `app/` reads it.

Phases, in the only order they are allowed to run:

  0  selftest  parser + corpus self-check.  NO CP-SAT -- this module's Phase 0
               path imports only `corpus_io`, which is pure stdlib, so a red
               run here can only mean a parse bug.
  1  gate      correctness on the DECIDED set, 108 entries, 6x6 first.
               The FIRST CP-SAT execution. `import model` is deferred into
               the gate path so Phase 0 keeps its no-ortools isolation.
  2  tail      timing, scored against the prediction committed at
               spike/corpus/README.md §7. Licensed by Phase 1 passing.
               TWO populations: the 43 characterization entries carry the
               p99/max bars, tail_entries() == 10 carries the all-decided
               bar. A ratio against our engine exists ONLY on the decided
               entries -- the tail has no completion time to divide by.

Exit codes: 0 clean, 1 any violation. Anything non-zero means STOP.
"""

from __future__ import annotations

import argparse
import math
import re
import statistics
import sys
from dataclasses import dataclass
from pathlib import Path

import corpus_io
from corpus_io import Corpus, Entry, Violation


def rule(title: str) -> None:
    print(f"\n── {title} " + "─" * max(0, 74 - len(title)))


def show_bounds_demo() -> bool:
    """Demonstrate the cage-sum-bounds arithmetic. Runs FIRST, aborts on fail.

    Every `cage-sum-bounds` violation below depends on this formula being
    right, so a wrong formula would make the rest of the run meaningless
    rather than merely incomplete.
    """
    rule("cage-sum-bounds arithmetic, demonstrated on hand-worked cases")
    rows = corpus_io.demonstrate_cage_sum_bounds()
    for row in rows:
        note = (
            "   <- Rule of 45: a full region admits one sum"
            if row.size == row.n
            else ""
        )
        print(
            f"  {row.n}x{row.n}  size {row.size}   "
            f"lo={row.got_lo:<3} hi={row.got_hi:<3}   "
            f"expected {row.expected_lo} / {row.expected_hi}   "
            f"{'ok' if row.ok else 'MISMATCH'}{note}"
        )
    bad = [r for r in rows if not r.ok]
    if bad:
        print(
            f"\n  {len(bad)} of {len(rows)} cases MISMATCH -- aborting before"
            " any entry is validated."
        )
        return False
    print(f"\n  {len(rows)} of {len(rows)} cases ok.")
    return True


def show_envelopes(corpora: tuple[Corpus, ...]) -> None:
    rule("corpus envelopes")
    for c in corpora:
        print(f"  {c.corpus_id}")
        print(f"    file                 {c.path.name}")
        print(f"    entries              {len(c.entries)}")
        print(
            f"    engineCommit         {c.engine_commit}  (the solver that judged these)"
        )
        print(f"    fixturesRecordedAt   {c.fixtures_recorded_at}")


def show_populations(golden: Corpus, proxy: Corpus) -> tuple[int, int]:
    """Derive and PRINT every population split. Nothing here is asserted.

    Returns (structure_population, solution_population) so the caller reports
    what it actually ran rather than a number written down in advance.
    """
    rule("populations, derived from the files (not asserted)")
    g_sol = sum(1 for e in golden.entries if e.puzzle.solution is not None)
    p_sol = sum(1 for e in proxy.entries if e.puzzle.solution is not None)
    structure_pop = len(golden.entries) + len(proxy.entries)
    solution_pop = g_sol + p_sol

    print(f"  golden_agreement            {len(golden.entries):>3} entries")
    print(f"    with a stored solution    {g_sol:>3}")
    print(
        f"    without                   {len(golden.entries) - g_sol:>3}"
        "   (hand-built traps; structure-checked only)"
    )
    print(f"  characterization_9x9_proxy  {len(proxy.entries):>3} entries")
    print(f"    with a stored solution    {p_sol:>3}")
    print(f"    without                   {len(proxy.entries) - p_sol:>3}")
    print()
    print(
        f"  check_structure population  {len(golden.entries)} + {len(proxy.entries)}"
        f" = {structure_pop}   (every entry)"
    )
    print(
        f"  check_solution population   {g_sol} + {p_sol}"
        f" = {solution_pop}   (entries with a stored solution)"
    )
    return structure_pop, solution_pop


def show_instrument_note(corpora: tuple[Corpus, ...]) -> None:
    """The exclusion is PHASE 1's. Phase 0 validates the entry like any other.

    Conflating the two would quietly shrink Phase 0's population by one and
    leave a corpus entry never structurally checked at all.
    """
    rule("gate exclusions -- a PHASE 1 matter, stated here so it is not conflated")
    by_id = {e.id: e for c in corpora for e in c.entries}
    for entry_id, reason in corpus_io.GATE_EXCLUSIONS.items():
        entry = by_id.get(entry_id)
        where = "PRESENT" if entry is not None else "MISSING FROM THE CORPUS"
        print(f"  {entry_id}   [{where}]")
        print(f"    reason   {reason}")
        print("    PHASE 0  INCLUDED -- structurally validated with every other entry.")
        print("    PHASE 1  EXCLUDED -- its verdict cannot be compared against.")

    # ONE PLACE COMPUTES THE GATE POPULATION. This used to recompute the
    # filter inline, which would drift from corpus_io the moment either moved.
    decided = [e for c in corpora for e in c.entries if e.is_decided]
    gate = corpus_io.gate_entries(corpora)
    tail = corpus_io.tail_entries(corpora)
    censored = sum(1 for c in corpora for e in c.entries if not e.is_decided)
    print()
    print("  Phase 1 gate population, derived here but NOT RUN:")
    print(f"    decided entries           {len(decided)}")
    print(f"    minus gate exclusions     {len(decided) - len(gate)}")
    print(f"    gate population           {len(gate)}")
    print(
        f"    censored (no known answer){censored:>4}   -- a TIMING set, never a"
        " correctness set"
    )
    print(
        f"    Phase 2 tail              {len(tail):>3}   -- censored MINUS"
        f" exclusions; §7 was written for {corpus_io.PREDICTION_TAIL_SIZE}"
    )


def show_coverage(corpora: tuple[Corpus, ...]) -> None:
    """Cage coverage REPORTED as a number, never assumed."""
    rule("cage coverage -- reported, not assumed")
    for c in corpora:
        complete = sum(1 for e in c.entries if e.puzzle.is_complete_partition)
        print(
            f"  {c.corpus_id:<28} complete partitions {complete:>3} of"
            f" {len(c.entries):>3}"
        )
    partial = [
        e for c in corpora for e in c.entries if not e.puzzle.is_complete_partition
    ]
    if partial:
        print(
            f"\n  {len(partial)} entries do NOT tile the grid. These carry givens"
            " and 0-2 cages;"
        )
        print("  a model that assumes cages tile the board is wrong on exactly these.")
        for e in partial[:4]:
            p = e.puzzle
            print(
                f"    {e.id:<22} cages {len(p.cages):<2} covering"
                f" {p.caged_cell_count:>2}/{p.n * p.n:<3} cells,"
                f" givens {len(p.givens())}"
            )
        if len(partial) > 4:
            print(f"    ... and {len(partial) - 4} more")


def run_checks(corpora: tuple[Corpus, ...]) -> tuple[list[Violation], int, int]:
    entries: list[Entry] = [e for c in corpora for e in c.entries]
    violations: list[Violation] = []
    structure_ran = 0
    solution_ran = 0
    for entry in entries:
        violations.extend(corpus_io.check_structure(entry))
        structure_ran += 1
        if entry.puzzle.solution is not None:
            violations.extend(corpus_io.check_solution(entry))
            solution_ran += 1
    violations.extend(corpus_io.check_duplicate_pairs(corpora))
    return violations, structure_ran, solution_ran


def selftest() -> int:
    print("PHASE 0 -- parser and corpus self-check.  No CP-SAT is imported or run.")

    if not show_bounds_demo():
        return 1

    golden, proxy = corpus_io.load_all()
    corpora = (golden, proxy)

    show_envelopes(corpora)
    structure_pop, solution_pop = show_populations(golden, proxy)
    show_instrument_note(corpora)
    show_coverage(corpora)

    rule("validation")
    violations, structure_ran, solution_ran = run_checks(corpora)
    print(
        f"  check_structure ran on   {structure_ran} entries"
        f"   (population {structure_pop})"
    )
    print(
        f"  check_solution  ran on   {solution_ran} entries"
        f"   (population {solution_pop})"
    )
    print("  check_duplicate_pairs    cross-file, on every entry carrying duplicateOf")

    if structure_ran != structure_pop or solution_ran != solution_pop:
        print("\n  RAN-COUNT MISMATCH -- a check was skipped. Treating as failure.")
        return 1

    rule("result")
    if violations:
        print(f"  FAIL -- {len(violations)} violation(s):\n")
        for v in violations:
            print(f"    {v}")
        print("\n  Phase 0 is RED. The parser does not agree with the corpus.")
        print("  Do NOT write or run the CP-SAT model until this is clean:")
        print("  a Phase 1 disagreement could not be attributed to the model.")
        return 1

    print(
        f"  PASS -- {solution_ran} stored solutions re-validated against parsed"
        " geometry, 0 violations."
    )
    print(f"          {structure_ran} entries structurally checked, 0 violations.")
    print("\n  Phase 0 is GREEN. Parse bugs are excluded, so a Phase 1")
    print("  disagreement is attributable to the model.")
    return 0


# -- Phase 1: the correctness gate ---------------------------------------------


@dataclass(frozen=True)
class GateRow:
    entry: Entry
    ours: str
    theirs: str
    wall_seconds: float
    status_name: str
    solutions_found: int
    cells_match: bool | None

    @property
    def agrees(self) -> bool:
        return self.ours == self.theirs

    @property
    def undecided(self) -> bool:
        return self.theirs == "CpSatAbandoned"


def gate_order(entries: list[Entry]) -> list[Entry]:
    """6x6 FIRST, then 9x9; stable by id within a size.

    Cheapest and most numerous first: 72 of the 108 are 6x6, and a modelling
    error surfaces there in seconds rather than after the 9x9 half has run.
    """
    return sorted(entries, key=lambda e: (e.puzzle.n, e.id))


def run_gate(entries: list[Entry], time_limit: float) -> list[GateRow]:
    import model  # deferred: importing it pulls in ortools, which Phase 0 forbids

    rows: list[GateRow] = []
    current_size: int | None = None
    for entry in entries:
        if entry.puzzle.n != current_size:
            current_size = entry.puzzle.n
            same = [e for e in entries if e.puzzle.n == current_size]
            rule(f"{current_size}x{current_size} -- {len(same)} entries")
        result = model.solve_uniqueness(entry.puzzle, time_limit_seconds=time_limit)

        cells_match: bool | None = None
        stored = entry.puzzle.solution
        if (
            entry.verdict == model.VERDICT_UNIQUE
            and result.verdict == model.VERDICT_UNIQUE
            and stored is not None
        ):
            cells_match = result.first_solution == stored

        row = GateRow(
            entry=entry,
            ours=entry.verdict,
            theirs=result.verdict,
            wall_seconds=result.wall_seconds,
            status_name=result.status_name,
            solutions_found=result.solutions_found,
            cells_match=cells_match,
        )
        rows.append(row)

        mark = "==" if row.agrees else "!=  <<< DISAGREEMENT"
        cells = (
            ""
            if cells_match is None
            else ("  cells ok" if cells_match else "  CELLS DIFFER <<<")
        )
        print(
            f"  {entry.id:<22} {row.ours:<18} {mark} {row.theirs:<18}"
            f" {result.wall_seconds:7.3f}s  [{result.status_name}]{cells}"
        )
    return rows


def report_named_checks(rows: list[GateRow]) -> list[str]:
    """The three checks that are reported BY NAME, not folded into a pass rate.

    Returns a list of failure descriptions; empty means all three held.
    """
    failures: list[str] = []

    # The star entries are DERIVED from the corpus labels, not a pasted list of
    # ids -- the corpus marks them itself, so this cannot drift from it.
    rule("★ separating-cage entries -- cage-aware vs cage-aware-AND-sum-aware")
    stars = [r for r in rows if "★" in r.entry.label]
    print(f"  {len(stars)} entries carry ★ in their corpus label.")
    for r in stars:
        verdict = "ok" if r.agrees else "FAIL"
        print(
            f"    {r.entry.id:<22} {r.ours:<18} vs {r.theirs:<18} {verdict}"
            f"   {r.entry.label}"
        )
        if not r.agrees:
            failures.append(f"★ {r.entry.id}: ours {r.ours}, theirs {r.theirs}")
    if not stars:
        failures.append(
            "no ★ entries found -- the label marker moved; check the corpus"
        )

    rule("cell-for-cell, where both call it unique and a solution is stored")
    checked = [r for r in rows if r.cells_match is not None]
    print(f"  {len(checked)} entries comparable cell-for-cell.")
    for r in checked:
        print(
            f"    {r.entry.id:<22} {'identical' if r.cells_match else 'DIFFERENT <<<'}"
            f"   {r.entry.grid}"
        )
        if not r.cells_match:
            failures.append(f"cells differ at {r.entry.id}")

    rule("cross-file duplicates -- the same puzzle judged from both files")
    dupes = [r for r in rows if r.entry.duplicate_of is not None]
    by_id = {r.entry.id: r for r in rows}
    for r in dupes:
        other = by_id.get(r.entry.duplicate_of)
        if other is None:
            print(
                f"    {r.entry.id:<22} partner {r.entry.duplicate_of} not in the gate"
            )
            continue
        same = r.theirs == other.theirs
        print(
            f"    {r.entry.id:<22} {r.theirs:<18} vs {other.entry.id:<14}"
            f" {other.theirs:<18} {'ok' if same else 'DIFFER <<<'}"
        )
        if not same:
            failures.append(
                f"{r.entry.id} and {other.entry.id} disagree with each other"
            )
    return failures


def gate(time_limit: float, only: str | None) -> int:
    print("PHASE 1 -- correctness gate on the DECIDED set.  Agreement first,")
    print("speed second: NO timing claim is trusted until this passes at 100%.")

    golden, proxy = corpus_io.load_all()
    corpora = (golden, proxy)
    entries = gate_order(corpus_io.gate_entries(corpora))
    if only is not None:
        entries = [e for e in entries if e.grid == only]

    rule("population")
    print(f"  gate population        {len(entries)}   (derived by gate_entries)")
    print(f"  time limit per entry   {time_limit}s")
    if only is not None:
        print(f"  RESTRICTED to {only} -- this is a SUBSET; a clean run here is not")
        print("  the gate. The gate is every decided entry.")

    rows = run_gate(entries, time_limit)

    disagreements = [r for r in rows if not r.agrees]
    undecided = [r for r in rows if r.undecided]
    failures = report_named_checks(rows)

    rule("result")
    print(f"  entries run            {len(rows)}")
    print(f"  agreements             {len(rows) - len(disagreements)}")
    print(f"  disagreements          {len(disagreements)}")
    print(f"  CP-SAT undecided       {len(undecided)}")
    if rows:
        slowest = max(rows, key=lambda r: r.wall_seconds)
        total = sum(r.wall_seconds for r in rows)
        print(f"  total wall clock       {total:.3f}s")
        print(
            f"  slowest entry          {slowest.entry.id} at {slowest.wall_seconds:.3f}s"
        )

    if undecided:
        print("\n  ⚠️ CP-SAT returned CpSatAbandoned on a DECIDED entry:")
        for r in undecided:
            print(f"    {r.entry.id:<22} ours {r.ours:<18} status {r.status_name}")
        print("  On a KNOWN-UNIQUE entry this is the OPTIMAL/FEASIBLE reading")
        print("  failing -- model.py's exhaustion assumption would be wrong.")

    if disagreements:
        print(f"\n  {len(disagreements)} DISAGREEMENT(S):")
        for r in disagreements:
            print(
                f"    {r.entry.id:<22} ours {r.ours:<18} theirs {r.theirs:<18}"
                f" [{r.status_name}, {r.solutions_found} seen]"
            )
    for f in failures:
        print(f"  NAMED CHECK FAILED: {f}")

    if disagreements or undecided or failures:
        print("\n  PHASE 1 IS RED. Do NOT run Phase 2 and do NOT report timings:")
        print("  a solver that is fast and disagrees with us is fast and wrong.")
        return 1

    if only is not None:
        print(f"\n  {only} subset clean. NOT the gate -- run without --only.")
        return 0
    print("\n  PHASE 1 IS GREEN. Agreement on the decided set is the licence to")
    print("  trust a timing claim on the tail. Phase 2 may run.")
    return 0


# -- Phase 2: timing ------------------------------------------------------------
#
# ⚠️ TWO POPULATIONS WITH TWO DIFFERENT JOBS, and conflating them under-runs a
# committed bar. spike/corpus/README.md §7 reads:
#
#     "p99 < 5s across all 43; max < 60s (zero cliff hits); all 10 currently-
#      censored partitions return a DECIDED verdict"
#
#   TIMING set        all 43 characterization entries  -> the p99 and max bars
#   DECIDED-verdict   tail_entries() == 10             -> the "all decided" bar
#
# Scoring p99 over the 10 alone would answer a different question than the one
# committed before any model existed.


@dataclass(frozen=True)
class TimingRow:
    entry: Entry
    verdict: str
    median_seconds: float
    min_seconds: float
    max_seconds: float
    runs: int
    status_name: str
    verdict_stable: bool

    @property
    def in_tail(self) -> bool:
        return not self.entry.is_decided


def percentile(values: list[float], pct: float) -> float:
    """Nearest-rank percentile. Explicit because n=43 makes interpolation
    choices visible in the third digit, and the bar is a committed number."""
    if not values:
        return 0.0
    ordered = sorted(values)
    rank = max(1, math.ceil(pct / 100.0 * len(ordered)))
    return ordered[min(rank, len(ordered)) - 1]


def parse_engine_timings(path: Path) -> dict[str, float]:
    """Our engine's wall clock, per entry, from the extractor's own stdout.

    `engine/tool/extract_spike_corpus.dart` already prints
    `[char9] <id> <class> <n> nodes <ms> ms` for every entry, so OUR side needs
    no new Dart -- re-run the committed consume-only extractor and capture it.
    Recorded on the same machine in the same session, which is what §6 requires
    before any comparison may be stated.
    """
    pattern = re.compile(r"^\[char9\]\s+(\S+)\s+.*?([\d.]+)\s+ms")
    out: dict[str, float] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        m = pattern.match(line.strip())
        if m:
            out[m.group(1)] = float(m.group(2)) / 1000.0
    return out


def time_entries(entries: list[Entry], runs: int, time_limit: float) -> list[TimingRow]:
    import model  # deferred, as in the gate

    rows: list[TimingRow] = []
    for entry in entries:
        seconds: list[float] = []
        verdicts: set[str] = set()
        status = ""
        for _ in range(runs):
            result = model.solve_uniqueness(entry.puzzle, time_limit_seconds=time_limit)
            seconds.append(result.wall_seconds)
            verdicts.add(result.verdict)
            status = result.status_name
        row = TimingRow(
            entry=entry,
            # A deterministic pick, and it only matters when the runs DISAGREE
            # -- which `verdict_stable` reports as a bar failure rather than
            # letting this line quietly choose a winner.
            verdict=min(verdicts),
            median_seconds=statistics.median(seconds),
            min_seconds=min(seconds),
            max_seconds=max(seconds),
            runs=runs,
            status_name=status,
            verdict_stable=len(verdicts) == 1,
        )
        rows.append(row)
        tail_mark = "  TAIL" if row.in_tail else ""
        stability = "" if row.verdict_stable else "  ⚠️ VERDICT UNSTABLE ACROSS RUNS"
        print(
            f"  {entry.id:<14} {row.verdict:<18} median {row.median_seconds:7.3f}s"
            f"  (min {row.min_seconds:6.3f} max {row.max_seconds:6.3f}, n={runs})"
            f"{tail_mark}{stability}"
        )
    return rows


def score_bars(rows: list[TimingRow], tail_ids: set[str]) -> list[str]:
    """Score against §7's committed bars. Returns failures; empty means passed."""
    import model

    failures: list[str] = []
    medians = [r.median_seconds for r in rows]

    rule("§7 bars -- committed BEFORE any model existed, scored now")
    p99 = percentile(medians, 99)
    worst = max(rows, key=lambda r: r.median_seconds)
    print(f"  p99 across all {len(rows)}      {p99:.3f}s   bar < 5s")
    if p99 >= 5.0:
        failures.append(f"p99 {p99:.3f}s is not under 5s")
    print(
        f"  max across all {len(rows)}      {worst.median_seconds:.3f}s"
        f"   bar < 60s   ({worst.entry.id})"
    )
    if worst.median_seconds >= model.CLIFF_SECONDS:
        failures.append(f"max {worst.median_seconds:.3f}s reached the 60s cliff")

    cliffs = [r for r in rows if r.verdict == model.VERDICT_ABANDONED]
    print(f"  cliff hits                {len(cliffs)}   bar 0")
    for r in cliffs:
        failures.append(f"cliff hit at {r.entry.id}")

    tail_rows = [r for r in rows if r.entry.id in tail_ids]
    undecided_tail = [r for r in tail_rows if r.verdict == model.VERDICT_ABANDONED]
    print(
        f"  tail entries decided      {len(tail_rows) - len(undecided_tail)}"
        f" of {len(tail_rows)}   bar all {corpus_io.PREDICTION_TAIL_SIZE}"
    )
    if len(tail_rows) != corpus_io.PREDICTION_TAIL_SIZE:
        failures.append(
            f"tail is {len(tail_rows)}, but §7 was written for "
            f"{corpus_io.PREDICTION_TAIL_SIZE} -- REFUSING to score a different "
            "population against these bars"
        )
    for r in undecided_tail:
        failures.append(f"tail entry {r.entry.id} did not decide")

    unstable = [r for r in rows if not r.verdict_stable]
    for r in unstable:
        failures.append(f"{r.entry.id} gave different verdicts across runs")
    return failures


def report_comparison(rows: list[TimingRow], engine_seconds: dict[str, float]) -> None:
    """Our engine vs CP-SAT. A RATIO EXISTS ONLY ON THE DECIDED ENTRIES.

    ⚠️ On the tail our engine never finished -- that is what censored MEANS. It
    has no completion time, so "how many times faster" is undefined there, and
    dividing a decided time by an abandonment time would manufacture a number
    that describes nothing. The tail gets a categorical statement instead.
    """
    rule("our engine vs CP-SAT -- same machine, both re-timed (§6)")
    if not engine_seconds:
        print("  NOT MEASURED. Run the extractor, capture its stdout, and pass")
        print("  --engine-timings <file>. Without it §6 forbids stating a ratio,")
        print("  so none is printed -- absolute bars above stand on their own.")
        return

    decided = [r for r in rows if r.entry.is_decided and r.entry.id in engine_seconds]
    print(f"  RATIO, on the {len(decided)} DECIDED entries only:")
    ratios: list[float] = []
    for r in sorted(decided, key=lambda r: r.median_seconds, reverse=True)[:8]:
        ours = engine_seconds[r.entry.id]
        ratio = ours / r.median_seconds if r.median_seconds > 0 else float("inf")
        ratios.append(ratio)
        print(
            f"    {r.entry.id:<14} ours {ours:8.3f}s   theirs {r.median_seconds:7.3f}s"
            f"   {ratio:8.1f}x"
        )
    all_ratios = [
        engine_seconds[r.entry.id] / r.median_seconds
        for r in decided
        if r.median_seconds > 0
    ]
    if all_ratios:
        print(
            f"    median ratio across the {len(all_ratios)} decided entries:"
            f" {statistics.median(all_ratios):.1f}x"
        )

    tail = [r for r in rows if r.in_tail and r.entry.id in engine_seconds]
    print(f"\n  THE TAIL -- {len(tail)} entries, and NO RATIO IS DEFINED HERE:")
    print("  our engine did not finish these. It spent the time below and")
    print("  returned SearchAbandoned, which proves nothing either way.")
    # ⚠️ OUR SIDE IS A FLOOR, NOT A COMPLETION TIME -- rendered with a leading
    # '>' for that reason. The corpus limitation is explicit: when censored,
    # "the true cost is GREATER than that number, never equal to it". These
    # ten rows are the most quotable numbers in the spike, so the floor
    # semantics travel WITH each number rather than only in the preamble
    # above, which a reader quoting one row would never carry along.
    for r in tail:
        ours = f">{engine_seconds[r.entry.id]:.3f}s"
        print(
            f"    {r.entry.id:<14} ours {ours:>10} (ABANDONED, true cost GREATER)"
            f"   theirs {r.median_seconds:7.3f}s {r.verdict}"
        )


def tail_phase(runs: int, time_limit: float, engine_timings: str | None) -> int:
    print("PHASE 2 -- timing.  Licensed by Phase 1 passing at 108/108:")
    print("agreement on the decided set is what makes a timing claim meaningful.")

    golden, proxy = corpus_io.load_all()
    corpora = (golden, proxy)
    timing_set = sorted(proxy.entries, key=lambda e: e.id)
    tail = corpus_io.tail_entries(corpora)
    tail_ids = {e.id for e in tail}

    rule("populations -- two roles, deliberately distinct")
    print(
        f"  TIMING set        {len(timing_set):>3}   all characterization entries"
        " -> p99 and max bars"
    )
    print(
        f"  DECIDED-verdict   {len(tail):>3}   tail_entries() -> the all-decided"
        f" bar (§7 wrote {corpus_io.PREDICTION_TAIL_SIZE})"
    )
    print(f"  runs per entry    {runs:>3}   median reported; CLAUDE.md's ~15% noise")
    print("                          floor makes a single measurement worthless")
    print(f"  time limit        {time_limit}s per run")

    rule(f"timing -- {len(timing_set)} entries x {runs} runs")
    rows = time_entries(timing_set, runs, time_limit)

    failures = score_bars(rows, tail_ids)
    engine_seconds = (
        parse_engine_timings(Path(engine_timings)) if engine_timings else {}
    )
    report_comparison(rows, engine_seconds)

    rule("result")
    if failures:
        print(
            f"  {len(failures)} BAR FAILURE(S) -- the prediction is falsified in"
            " part or whole:"
        )
        for f in failures:
            print(f"    {f}")
        print("\n  Record this as a finding. A falsified prediction is a RESULT,")
        print("  not an error -- §7 exists to be scored honestly either way.")
        return 1
    print("  Every §7 bar passed.")
    print("  ⚠️ This is a SPIKE RESULT, not an adoption. CP-SAT remains a LEAD;")
    print("  the decision is Amit's, and tier stays ours (invariant #3).")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="run_spike.py", description="CP-SAT spike runner (throwaway)."
    )
    sub = parser.add_subparsers(dest="phase", required=True)
    sub.add_parser("selftest", help="Phase 0: parser and corpus self-check")
    gate_parser = sub.add_parser("gate", help="Phase 1: correctness on the decided set")
    gate_parser.add_argument("--time-limit", type=float, default=60.0)
    gate_parser.add_argument("--only", choices=["6x6", "9x9"], default=None)
    tail_parser = sub.add_parser("tail", help="Phase 2: timing, scored against §7")
    tail_parser.add_argument("--runs", type=int, default=5)
    tail_parser.add_argument("--time-limit", type=float, default=60.0)
    tail_parser.add_argument(
        "--engine-timings",
        default=None,
        help="captured stdout of engine/tool/extract_spike_corpus.dart; "
        "without it no ratio is printed (§6)",
    )
    args = parser.parse_args()
    if args.phase == "selftest":
        return selftest()
    if args.phase == "gate":
        return gate(args.time_limit, args.only)
    if args.phase == "tail":
        return tail_phase(args.runs, args.time_limit, args.engine_timings)
    parser.error(f"unknown phase {args.phase!r}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
