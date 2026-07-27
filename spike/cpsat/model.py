"""A CP-SAT uniqueness model for one Killer Sudoku puzzle.

⛔ CP-SAT is a LEAD, not a plan. A one-day spike is OWED and the decision is
Amit's. This module exists to MEASURE, and measures one thing: how many
solutions a puzzle has. It never assigns difficulty -- tier is the hardest
technique REQUIRED, measured by our own rung ladder on our own CandidateGrid
(CLAUDE.md invariant #3), and no external solver can supply it. Nothing here
ships; `engine/` is pure Dart and stays that way.

This module knows about ONE puzzle at a time. It holds no corpus knowledge, no
population logic and no phase ordering -- those live in `corpus_io` and
`run_spike` so the model can be reviewed on its own terms.

⚠️ IMPORTING THIS MODULE IMPORTS ortools. Phase 0 must stay able to fail for
parse reasons alone, so `run_spike`'s selftest path must NOT import it at
module scope.

GEOMETRY IS READ FROM THE PUZZLE, NEVER ASSUMED (CLAUDE.md invariant #4).
Nothing below contains a 9. The same code models 6x6 and 9x9, and 72 of the
gate's entries are 6x6, so that is exercised rather than argued.
"""

from __future__ import annotations

from dataclasses import dataclass

from ortools.sat.python import cp_model

from corpus_io import Puzzle

# Verdicts. The first three deliberately reuse the engine's own sealed
# `SolutionCount` names so a comparison is string-equality with nothing lost in
# translation.
VERDICT_UNIQUE = "UniqueSolution"
VERDICT_MULTIPLE = "MultipleSolutions"
VERDICT_NONE = "NoSolution"

# ⚠️ OURS, AND DELIBERATELY NOT THE ENGINE'S NAME. The engine's
# `SearchAbandoned` means a NODE budget was exhausted; this means a WALL CLOCK
# limit was. They are different quantities from different search architectures
# and must never be compared or summed. It exists so the §7 prediction stays
# falsifiable: "zero cliff hits" is only a claim if a cliff hit is expressible.
VERDICT_ABANDONED = "CpSatAbandoned"

# The failure cliff from spike/corpus/README.md §7. A run that reaches this has
# not merely been slow -- it has falsified a committed bar.
CLIFF_SECONDS = 60.0


class ModelError(Exception):
    """Raised when CP-SAT reports something this mapping does not account for."""


@dataclass(frozen=True)
class SolveResult:
    """One uniqueness call. Timing is wall clock, and machine-specific.

    `first_solution` is a flat tuple in the corpus's own layout (row-major,
    1..n) so it can be compared cell-for-cell against a stored solution
    without either side reshaping.
    """

    verdict: str
    solutions_found: int
    status_name: str
    wall_seconds: float
    time_limit_seconds: float
    first_solution: tuple[int, ...] | None

    @property
    def is_decided(self) -> bool:
        return self.verdict != VERDICT_ABANDONED

    @property
    def hit_cliff(self) -> bool:
        return (
            self.verdict == VERDICT_ABANDONED
            and self.time_limit_seconds >= CLIFF_SECONDS
        )


def build_model(puzzle: Puzzle) -> tuple[cp_model.CpModel, list[cp_model.IntVar]]:
    """Model the puzzle. Returns the model and its vars in row-major order.

    Four constraint families, and the cage contributes TWO of them:

      row / column / box   AllDifferent, classic Sudoku
      cage                 AllDifferent  -- no repeat within a cage
      cage                 sum == target -- the genuinely Killer part

    ⚠️ BOTH cage constraints, ALWAYS. A model that encodes cages as
    AllDifferent alone passes most of the corpus and fails exactly the ★
    entries: golden/S1/04, /05 and /06 put the same two-cell geometry at
    targets 5, 6 and 7 for verdicts unique / unique / NoSolution, where both
    candidate fillings are repeat-free. Only the SUM separates them.

    ⚠️ CAGES ARE NOT ASSUMED TO TILE THE GRID. 14 golden entries carry 0, 1 or
    2 cages alongside real givens. Uncovered cells are constrained by row,
    column and box alone -- which is correct, and is what those entries test.
    """
    n = puzzle.n
    model = cp_model.CpModel()
    cells = [model.new_int_var(1, n, f"x_{r}_{c}") for r in range(n) for c in range(n)]

    def var(r: int, c: int) -> cp_model.IntVar:
        return cells[puzzle.index(r, c)]

    for unit in puzzle.rows() + puzzle.cols() + puzzle.boxes():
        model.add_all_different([var(r, c) for r, c in unit])

    for cage in puzzle.cages:
        cage_vars = [var(r, c) for r, c in cage.cells]
        model.add_all_different(cage_vars)
        model.add(sum(cage_vars) == cage.total)

    for r, c, digit in puzzle.givens():
        model.add(var(r, c) == digit)

    return model, cells


class _CountToTwo(cp_model.CpSolverSolutionCallback):
    """Count solutions, stopping the instant a second is found.

    Mirrors the engine's short-circuit: `KillerSolver` stops the moment a
    second full solution exists, because counting further cannot change the
    answer. SOLVER_DESIGN.md §4.1 correction 3 is the reference.
    """

    def __init__(self, cells: list[cp_model.IntVar]) -> None:
        super().__init__()
        self._cells = cells
        self.count = 0
        self.first_solution: tuple[int, ...] | None = None

    def on_solution_callback(self) -> None:
        self.count += 1
        if self.count == 1:
            self.first_solution = tuple(self.value(v) for v in self._cells)
        if self.count >= 2:
            self.stop_search()


def solve_uniqueness(
    puzzle: Puzzle, time_limit_seconds: float = CLIFF_SECONDS
) -> SolveResult:
    """How many solutions? Wall-clock bounded, deterministic, single-worker.

    ⚠️ COUNT IS READ BEFORE STATUS, AND THAT ORDERING IS THE ONLY CORRECT ONE
    -- measured, not assumed. Stopping at the second solution returns status
    FEASIBLE, which is the SAME status a time-limit abort returns. Status alone
    therefore cannot distinguish "found two" from "ran out of clock", so a
    status-first mapping would report a proven non-unique puzzle as undecided.

    This is the same subordination the engine already makes deliberately:
    `MultipleSolutions` is checked BEFORE the budget, because a solution
    already found cannot be un-found by the subtree the limit stopped us from
    exploring. A proof of non-uniqueness survives an abandonment.
    """
    model, cells = build_model(puzzle)
    solver = cp_model.CpSolver()
    # Enumeration is only supported single-threaded, and one worker also makes
    # the run reproducible -- the engine is deterministic and a spike that is
    # not cannot be compared against it.
    solver.parameters.num_workers = 1
    solver.parameters.enumerate_all_solutions = True
    solver.parameters.random_seed = 0
    solver.parameters.max_time_in_seconds = time_limit_seconds

    callback = _CountToTwo(cells)
    status = solver.solve(model, callback)
    status_name = solver.status_name(status)

    if status == cp_model.MODEL_INVALID:
        raise ModelError(f"CP-SAT rejected the model: {model.validate()}")

    verdict = _verdict_for(callback.count, status, status_name)
    return SolveResult(
        verdict=verdict,
        solutions_found=callback.count,
        status_name=status_name,
        wall_seconds=solver.wall_time,
        time_limit_seconds=time_limit_seconds,
        first_solution=callback.first_solution,
    )


def _verdict_for(count: int, status: int, status_name: str) -> str:
    """Map (solutions seen, status) to a verdict. Count first, then status.

    OPTIMAL on a satisfaction model under enumeration means the search space
    was EXHAUSTED, which is what makes "exactly one" a proof rather than a
    report. That reading is checked by the gate itself rather than trusted: if
    it were wrong, the corpus's UniqueSolution entries would come back
    CpSatAbandoned and Phase 1 would go red on them specifically.
    """
    if count >= 2:
        return VERDICT_MULTIPLE
    if status == cp_model.INFEASIBLE:
        if count != 0:
            raise ModelError(f"INFEASIBLE after {count} solution(s) -- impossible")
        return VERDICT_NONE
    if status == cp_model.OPTIMAL:
        if count == 1:
            return VERDICT_UNIQUE
        raise ModelError(
            f"status OPTIMAL with {count} solution(s) and not INFEASIBLE "
            "-- the exhaustion reading above does not hold; STOP and re-derive"
        )
    # FEASIBLE with one solution, or UNKNOWN with none: the clock ran out
    # before the space was exhausted. Nothing is proven.
    if status in (cp_model.FEASIBLE, cp_model.UNKNOWN):
        return VERDICT_ABANDONED
    raise ModelError(f"unhandled CP-SAT status {status_name}")
