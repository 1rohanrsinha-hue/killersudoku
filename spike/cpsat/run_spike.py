"""Spike runner.

    ../.venv/bin/python run_spike.py selftest

⛔ CP-SAT is a LEAD, not a plan. A one-day spike is OWED and the decision is
Amit's. This tool RUNS that spike to produce a measured verdict; it adopts
nothing, ships nothing, and nothing in `engine/` or `app/` reads it.

Phases, in the only order they are allowed to run:

  0  selftest  parser + corpus self-check.  NO CP-SAT -- this module's Phase 0
               path imports only `corpus_io`, which is pure stdlib, so a red
               run here can only mean a parse bug.
  1  gate      correctness on the DECIDED set.  NOT YET BUILT.
  2  tail      timing on the censored tail.  NOT YET BUILT, and gated on
               Phase 1 passing at 100%: agreement first, speed second.

Exit codes: 0 clean, 1 any violation. Anything non-zero means STOP.
"""

from __future__ import annotations

import argparse
import sys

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

    decided = [e for c in corpora for e in c.entries if e.is_decided]
    gate = [e for e in decided if e.excluded_from_gate is None]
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


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="run_spike.py", description="CP-SAT spike runner (throwaway)."
    )
    sub = parser.add_subparsers(dest="phase", required=True)
    sub.add_parser("selftest", help="Phase 0: parser and corpus self-check")
    args = parser.parse_args()
    if args.phase == "selftest":
        return selftest()
    parser.error(f"unknown phase {args.phase!r}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
