"""HARD-YIELD RUN -- PHASE B: adjudicate uniqueness with CP-SAT.

    ../.venv/bin/python run_hard_yield.py <candidates.jsonl> [--time-limit 60]

Reads Phase A's candidates, runs `model.solve_uniqueness` on each in ONE
long-lived process, and writes one verdict row per candidate. Phase C grades
only what comes back `UniqueSolution`, which preserves the generator's
correctness ordering -- uniqueness BEFORE grading -- across the phase split.

`model.py` is reused UNCHANGED. Its `time_limit_seconds` parameter is the
per-call ceiling, so one pathological candidate cannot hang the batch.

⚠️ CP-SAT IS A BUILD-TIME TOOL. Nothing here ships, nothing in `engine/` or
`app/` reads it, and `engine/` stays pure Dart. This adjudicates uniqueness
offline so a yield can be measured; it is not a runtime dependency and must
never be described as one.

⚠️ TIER IS NOT DECIDED HERE AND CANNOT BE. Difficulty is the hardest technique
REQUIRED, measured by our own rung ladder on our own CandidateGrid (CLAUDE.md
invariant #3). No external solver can supply our tier, and CP-SAT is not asked
to. It answers exactly one question: how many solutions?

## ⛔ CpSatAbandoned IS NOT SearchAbandoned

`model.py` names its cap-hit verdict `CpSatAbandoned` deliberately: the
engine's `SearchAbandoned` means a NODE budget was exhausted, this means a WALL
CLOCK limit was, and they are different quantities from different search
architectures. They are never summed here.

⭐ In THIS run the conflation risk is structurally absent, not merely avoided:
our engine never ran on these candidates at all (Phase A carries
`uniquenessRun: "none"`), so there is no `SearchAbandoned` in the data to
confuse one with. Stated because a future run that DOES carry both would not
have that protection.

## The loud gate, and why it is loud

For any candidate CP-SAT calls `UniqueSolution`, its `first_solution` MUST
equal the candidate's stored solution -- the solved grid the cage sums were
computed from. CP-SAT proved exactly one solution exists; we know that grid is
A solution; therefore they must be the same grid. A mismatch is a model or
geometry bug, never a bad candidate, so it exits non-zero rather than printing
a data-quality flag. Same shape as `KillerGenerator`'s cross-solver StateError.

⚠️ A GATE THAT NEVER RAN IS NOT A GATE THAT PASSED. The check only fires on
unique candidates, so if the population contains none, coverage is ZERO and
this exits non-zero saying so. Silence there would read as a pass.

## Presolve contamination probe

One FIXED candidate is solved at the START and again at the END of the batch.
A verdict that changes is a hard failure -- with `num_workers=1` and
`random_seed=0` the solve is deterministic, so a flip invalidates the whole
batch. A wall-clock divergence is a FLAG, not a failure: timing is noisy, and
this is a coarse detector of batch-position effects, not a precision
instrument. The probe's own solves are excluded from the batch statistics so
they cannot double-count.

## Report only

Nothing about cost is asserted (PG0's rule). Verdict counts, timings and cap
hits are OBSERVED and PRINTED. The only non-zero exits are the correctness gate
and the probe's verdict check.

Exit codes: 0 clean, 1 any gate failure.
"""

from __future__ import annotations

import argparse
import json
import math
import statistics
import sys
import time
from dataclasses import dataclass
from pathlib import Path

import candidates_io
from candidates_io import Candidate, CandidateFile

# Rides on the Phase B envelope AND on every row. Carried at both levels for
# the reason the spike corpus carries its proxy label at five sites: a consumer
# that greps rows and never reads the envelope must still see it.
#
# ⚠️ THIS WORDING IS NOW TRUE AND PHASE A's WAS NOT. Phase A wrote "UNVERIFIED"
# because nothing had adjudicated its rows yet. Here CP-SAT has run, so
# "CP-SAT-adjudicated" is a statement of fact rather than an anticipation --
# and "not verified for SERVING by our engine" stays, because it is a different
# claim that CP-SAT running does not discharge.
LABEL = (
    "CP-SAT-ADJUDICATED CANDIDATE — uniqueness decided offline by a BUILD-TIME "
    "tool. NOT pool inventory. NOT verified for SERVING by our engine. NOT the "
    "PG1 pack format."
)

OUTPUT_SCHEMA_VERSION = 1

# Wall-clock ratio between the two probe solves above which batch position is
# flagged as possibly contaminating the measurement. Deliberately loose: the
# spike measured ~2% run-to-run jitter on CP-SAT, so 2x is far outside noise
# while staying immune to ordinary scheduling variance. A FLAG, never a gate.
PROBE_DIVERGENCE_FACTOR = 2.0


def rule(title: str) -> None:
    print(f"\n── {title} " + "─" * max(0, 74 - len(title)))


def percentile(values: list[float], pct: float) -> float:
    """Nearest-rank percentile.

    Deliberately identical to `run_spike.percentile` rather than imported from
    it: `run_spike` is the FINISHED spike runner, and coupling a new tool to it
    would mean edits here could disturb a committed experiment. A four-line
    standard formula is the cheaper duplication.
    """
    if not values:
        return 0.0
    ordered = sorted(values)
    rank = max(1, math.ceil(pct / 100.0 * len(ordered)))
    return ordered[min(rank, len(ordered)) - 1]


@dataclass(frozen=True)
class VerdictRow:
    candidate: Candidate
    verdict: str
    solutions_found: int
    status_name: str
    cpsat_wall_seconds: float
    call_seconds: float
    time_limit_seconds: float
    cells_match: bool | None

    @property
    def harness_overhead_seconds(self) -> float:
        """Python-side model construction and marshalling.

        `cpsat_wall_seconds` is CP-SAT's own internal clock; `call_seconds`
        wraps `build_model` + `solve` + the solution callback. The difference
        is OURS, and it is reported separately so a "CP-SAT is fast" claim can
        never quietly absorb model-build cost.
        """
        return max(0.0, self.call_seconds - self.cpsat_wall_seconds)

    @property
    def cap_hit(self) -> bool:
        import model

        return self.verdict == model.VERDICT_ABANDONED


def solve_one(candidate: Candidate, time_limit: float) -> VerdictRow:
    import model  # deferred: importing it pulls in ortools

    started = time.perf_counter()
    result = model.solve_uniqueness(candidate.puzzle, time_limit_seconds=time_limit)
    call_seconds = time.perf_counter() - started

    # The gate's raw material. Comparable ONLY when CP-SAT proved uniqueness
    # AND a solution was stored; None means "not comparable", which is counted
    # as coverage rather than silently treated as a pass.
    cells_match: bool | None = None
    stored = candidate.puzzle.solution
    if result.verdict == model.VERDICT_UNIQUE and stored is not None:
        cells_match = result.first_solution == stored

    return VerdictRow(
        candidate=candidate,
        verdict=result.verdict,
        solutions_found=result.solutions_found,
        status_name=result.status_name,
        cpsat_wall_seconds=result.wall_seconds,
        call_seconds=call_seconds,
        time_limit_seconds=time_limit,
        cells_match=cells_match,
    )


def show_input(data: CandidateFile) -> None:
    env = data.envelope
    rule("phase A input -- reported from the file, not assumed")
    print(f"  file                  {data.path.name}")
    print(f"  run                   {env.run}")
    print(f"  written by            {env.written_by}")
    print(f"  grid / profile        {env.grid} / {env.difficulty_profile}")
    print(f"  base seed             {env.base_seed}")
    print(f"  started at            {env.started_at}")
    print(f"  candidates            {len(data.candidates)}")
    print(f"    warmup-flagged      {data.warmup_count}   (Phase A timing only;")
    print("                          they are real candidates and ARE solved here)")
    print(
        f"  complete partitions   {data.complete_partitions} of {len(data.candidates)}"
    )
    print(f"  partitions per grid   {env.partitions_per_grid}")
    if env.fresh_grid_per_candidate:
        print("    ⭐ FRESH GRID PER CANDIDATE — this is PG0's real population,")
        print("       not the spike corpus's one-grid proxy.")
    else:
        print("    ⚠️ AMORTIZED GRIDS — many partitions per grid re-creates the")
        print("       spike corpus's proxy problem in miniature. Read results with")
        print("       that in mind.")

    trailer = data.trailer
    print(f"  draw attempts         {trailer.draw_attempts}")
    print(f"  partitioner rejected  {trailer.partition_rejected}")
    print(f"  solved grids built    {trailer.solved_grids_built}")
    if not trailer.complete:
        print()
        print("  ⚠️⚠️ PHASE A RECORDS complete:false — its attempt cap tripped and")
        print("       the run stopped SHORT of its target. The population is")
        print("       smaller than intended. Proceeding, but this is stamped onto")
        print("       the Phase B envelope so the result carries it.")


def show_coverage(data: CandidateFile) -> None:
    """Cage coverage, re-derived by THIS reader from what it actually parsed.

    Phase A throws on a partition that does not tile the grid, so this should
    be total. It is re-derived rather than trusted because it is free: it
    cross-checks the JSON round trip, not the partitioner.
    """
    rule("cage coverage -- re-derived in Python, not trusted from Dart")
    complete = data.complete_partitions
    total = len(data.candidates)
    print(f"  complete partitions   {complete} of {total}")
    if complete != total:
        print("  ⚠️⚠️ DATA QUALITY — a partition that does not tile the grid should")
        print("       have thrown in Phase A. The round trip is suspect.")


def write_envelope(out: Path, data: CandidateFile, time_limit: float) -> None:
    envelope = {
        "kind": "envelope",
        "outputSchemaVersion": OUTPUT_SCHEMA_VERSION,
        "run": "hard-yield phase B (CP-SAT uniqueness adjudication)",
        "writtenBy": "spike/cpsat/run_hard_yield.py",
        "adjudicatedBy": "OR-Tools CP-SAT — a BUILD-TIME tool; nothing ships",
        "tierDecidedHere": False,
        "tierNote": (
            "tier is the hardest technique REQUIRED, measured by our own rung "
            "ladder in phase C (CLAUDE.md invariant #3). CP-SAT is not asked "
            "for it and could not supply it."
        ),
        "sourceFile": data.path.name,
        "sourceEnvelope": data.envelope.raw,
        "sourceTrailer": data.trailer.raw,
        "sourceComplete": data.trailer.complete,
        "timeLimitSeconds": time_limit,
        "abandonmentSemantics": (
            "CpSatAbandoned == a WALL CLOCK cap hit. It is NOT the engine's "
            "SearchAbandoned (a NODE budget) and the two are never summed."
        ),
        "label": LABEL,
        "completenessSignal": (
            'a finished file ends with {"kind":"trailer","complete":true}; '
            "no trailer means a PARTIAL run"
        ),
    }
    out.write_text(f"{json.dumps(envelope)}\n", encoding="utf-8")


def append_row(out: Path, row: VerdictRow) -> None:
    """One durable append per verdict, so a killed batch keeps its work.

    Same discipline as Phase A, and for the same reason: a long run that is
    interrupted must leave completed work on disk, not only on screen.
    """
    candidate = row.candidate
    record = {
        "kind": "verdict",
        "id": candidate.id,
        "label": LABEL,
        "verdict": row.verdict,
        "solutionsFound": row.solutions_found,
        "statusName": row.status_name,
        "cpsatWallSeconds": row.cpsat_wall_seconds,
        "callSeconds": row.call_seconds,
        "harnessOverheadSeconds": row.harness_overhead_seconds,
        "timeLimitSeconds": row.time_limit_seconds,
        "capHit": row.cap_hit,
        "cellsMatch": row.cells_match,
        "warmup": candidate.warmup,
        "gridId": candidate.grid_id,
        "gridSeed": candidate.grid_seed,
        "cageCount": candidate.cage_count,
        # Carried forward so Phase C has ONE input file and cannot pair a
        # verdict with the wrong puzzle by joining two files on an id.
        "puzzle": candidate.puzzle_raw,
    }
    with out.open("a", encoding="utf-8") as handle:
        handle.write(f"{json.dumps(record)}\n")


def score_gate(rows: list[VerdictRow]) -> list[str]:
    """The LOUD correctness gate. Returns failures; empty means it passed."""
    import model

    failures: list[str] = []

    rule("correctness gate -- CP-SAT's unique solution vs the stored solution")
    unique = [r for r in rows if r.verdict == model.VERDICT_UNIQUE]
    comparable = [r for r in rows if r.cells_match is not None]
    print(f"  UniqueSolution verdicts   {len(unique)}")
    print(f"  cells-comparable          {len(comparable)}")

    for row in comparable:
        if not row.cells_match:
            print(f"    {row.candidate.id:<22} CELLS DIFFER <<<")
            failures.append(
                f"{row.candidate.id}: CP-SAT's unique solution differs from the "
                "solved grid the cage sums came from"
            )

    if not comparable:
        print()
        print("  ⚠️⚠️ THE GATE NEVER RAN. No candidate was cells-comparable, so")
        print("       nothing checked CP-SAT against our geometry. That is NOT a")
        print("       pass — a gate with zero coverage proves nothing.")
        failures.append(
            "correctness gate had ZERO coverage: no candidate produced a "
            "UniqueSolution with a stored solution to compare against"
        )
    elif not failures:
        print(f"  {len(comparable)} of {len(comparable)} identical, cell for cell.")

    missing_solution = [r for r in unique if r.candidate.puzzle.solution is None]
    if missing_solution:
        print(
            f"  ⚠️ {len(missing_solution)} unique verdict(s) had no stored "
            "solution and could not be compared."
        )
    return failures


def report_verdicts(rows: list[VerdictRow], time_limit: float) -> None:
    import model

    rule("verdict histogram")
    counts: dict[str, int] = {}
    for row in rows:
        counts[row.verdict] = counts.get(row.verdict, 0) + 1
    for verdict in sorted(counts):
        share = 100.0 * counts[verdict] / len(rows) if rows else 0.0
        print(f"  {verdict:<20} {counts[verdict]:>5}   {share:5.1f}%")

    caps = [r for r in rows if r.verdict == model.VERDICT_ABANDONED]
    print()
    print(f"  cap hits ({time_limit}s)      {len(caps)}")
    if caps:
        print("    ⚠️ CpSatAbandoned == a WALL CLOCK cap. NOT the engine's")
        print("       SearchAbandoned, and never summed with it.")
        for row in caps[:8]:
            print(f"      {row.candidate.id:<22} [{row.status_name}]")
        if len(caps) > 8:
            print(f"      ... and {len(caps) - 8} more")

    rule("timing -- CP-SAT's own clock, and the harness overhead beside it")
    cpsat = [r.cpsat_wall_seconds for r in rows]
    call = [r.call_seconds for r in rows]
    overhead = [r.harness_overhead_seconds for r in rows]
    if not rows:
        print("  no rows")
        return
    print(
        f"  cpsat wall s      median {statistics.median(cpsat):8.4f}"
        f"  p99 {percentile(cpsat, 99):8.4f}  max {max(cpsat):8.4f}"
    )
    print(
        f"  call s (build+solve) median {statistics.median(call):5.4f}"
        f"  p99 {percentile(call, 99):8.4f}  max {max(call):8.4f}"
    )
    print(
        f"  harness overhead s median {statistics.median(overhead):7.4f}"
        f"  total {sum(overhead):8.4f}   ← OURS, not CP-SAT's"
    )
    slowest = max(rows, key=lambda r: r.cpsat_wall_seconds)
    print(
        f"  slowest           {slowest.candidate.id} at {slowest.cpsat_wall_seconds:.4f}s"
    )


def report_probe(first: VerdictRow | None, last: VerdictRow | None) -> list[str]:
    """Compare the two probe solves. Verdict flip fails; time divergence flags."""
    rule("presolve-contamination probe -- same candidate, start and end")
    failures: list[str] = []
    if first is None or last is None:
        print("  NOT RUN — the batch had no candidate to probe with.")
        return failures

    print(f"  probe candidate   {first.candidate.id}")
    print(f"  start             {first.verdict:<20} {first.cpsat_wall_seconds:.4f}s")
    print(f"  end               {last.verdict:<20} {last.cpsat_wall_seconds:.4f}s")

    if first.verdict != last.verdict:
        print("  ⚠️⚠️ VERDICT FLIPPED on the SAME puzzle. With num_workers=1 and")
        print("       random_seed=0 the solve is deterministic, so this")
        print("       invalidates the whole batch.")
        failures.append(
            f"probe verdict flipped: {first.verdict} at the start, "
            f"{last.verdict} at the end"
        )
        return failures

    lo = min(first.cpsat_wall_seconds, last.cpsat_wall_seconds)
    hi = max(first.cpsat_wall_seconds, last.cpsat_wall_seconds)
    if lo > 0 and hi / lo > PROBE_DIVERGENCE_FACTOR:
        print(
            f"  ⚠️ TIME DIVERGED by {hi / lo:.1f}x (flag threshold "
            f"{PROBE_DIVERGENCE_FACTOR}x). Batch position may be contaminating"
        )
        print("     the measurement. A FLAG, not a gate — timing is noisy.")
    else:
        print("  verdict identical and time comparable — no contamination signal.")
    print("  (both probe solves are EXCLUDED from the statistics above.)")
    return failures


def write_trailer(
    out: Path,
    rows: list[VerdictRow],
    failures: list[str],
    total_seconds: float,
    probe: tuple[VerdictRow | None, VerdictRow | None],
) -> None:
    first, last = probe
    counts: dict[str, int] = {}
    for row in rows:
        counts[row.verdict] = counts.get(row.verdict, 0) + 1
    trailer = {
        "kind": "trailer",
        "complete": True,
        "label": LABEL,
        "verdictsWritten": len(rows),
        "verdictCounts": counts,
        "gateFailures": failures,
        "gatePassed": not failures,
        "cellsComparable": sum(1 for r in rows if r.cells_match is not None),
        "totalWallSeconds": total_seconds,
        "probeStart": None
        if first is None
        else {
            "id": first.candidate.id,
            "verdict": first.verdict,
            "cpsatWallSeconds": first.cpsat_wall_seconds,
        },
        "probeEnd": None
        if last is None
        else {
            "id": last.candidate.id,
            "verdict": last.verdict,
            "cpsatWallSeconds": last.cpsat_wall_seconds,
        },
    }
    with out.open("a", encoding="utf-8") as handle:
        handle.write(f"{json.dumps(trailer)}\n")


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="run_hard_yield.py",
        description="Hard-yield phase B: CP-SAT uniqueness adjudication.",
    )
    parser.add_argument("candidates", type=Path, help="Phase A JSONL file")
    parser.add_argument(
        "--time-limit",
        type=float,
        default=60.0,
        help="per-call wall-clock ceiling in seconds; a hit is CpSatAbandoned",
    )
    parser.add_argument(
        "--out",
        type=Path,
        default=None,
        help="output JSONL (default: verdicts_<input stem>.jsonl beside the input)",
    )
    parser.add_argument(
        "--parse-only",
        action="store_true",
        help="validate the input and report it, WITHOUT importing or running "
        "ortools — so a parse failure can only mean a parse bug",
    )
    args = parser.parse_args()

    print("PHASE B — CP-SAT adjudicates uniqueness on Phase A's candidates.")
    print("Tier is NOT decided here (invariant #3); phase C grades.")

    try:
        data = candidates_io.load_candidates(args.candidates)
    except candidates_io.CandidatesError as bad:
        print(f"\n  REFUSED: {bad}")
        return 1

    show_input(data)
    show_coverage(data)

    if args.parse_only:
        rule("result")
        print("  --parse-only: input is well-formed. No CP-SAT was imported or run.")
        return 0

    out = args.out or args.candidates.with_name(
        f"verdicts_{args.candidates.stem}.jsonl"
    )
    write_envelope(out, data, args.time_limit)
    print(f"\n  writing verdicts to {out}")

    # The probe candidate: the first NON-warmup one, falling back to the first
    # of any kind. Chosen deterministically so a re-run probes the same puzzle.
    probe_candidate = next(
        (c for c in data.candidates if not c.warmup),
        data.candidates[0] if data.candidates else None,
    )

    rule("presolve probe -- start of batch")
    probe_first = (
        None if probe_candidate is None else solve_one(probe_candidate, args.time_limit)
    )
    if probe_first is not None:
        print(
            f"  {probe_first.candidate.id:<22} {probe_first.verdict:<20}"
            f" {probe_first.cpsat_wall_seconds:.4f}s"
        )

    rule(f"adjudicating {len(data.candidates)} candidates")
    started = time.perf_counter()
    rows: list[VerdictRow] = []
    for index, candidate in enumerate(data.candidates, 1):
        row = solve_one(candidate, args.time_limit)
        rows.append(row)
        append_row(out, row)
        cells = (
            ""
            if row.cells_match is None
            else ("  cells ok" if row.cells_match else "  CELLS DIFFER <<<")
        )
        warm = "  [phase-A warmup]" if candidate.warmup else ""
        print(
            f"  {index:>5}/{len(data.candidates)}  {candidate.id:<22}"
            f" {row.verdict:<20} {row.cpsat_wall_seconds:7.4f}s"
            f" (call {row.call_seconds:6.4f}s) [{row.status_name}]{cells}{warm}"
        )
    total_seconds = time.perf_counter() - started

    rule("presolve probe -- end of batch")
    probe_last = (
        None if probe_candidate is None else solve_one(probe_candidate, args.time_limit)
    )
    if probe_last is not None:
        print(
            f"  {probe_last.candidate.id:<22} {probe_last.verdict:<20}"
            f" {probe_last.cpsat_wall_seconds:.4f}s"
        )

    report_verdicts(rows, args.time_limit)
    failures = score_gate(rows)
    failures.extend(report_probe(probe_first, probe_last))
    write_trailer(out, rows, failures, total_seconds, (probe_first, probe_last))

    rule("result")
    print(f"  candidates adjudicated  {len(rows)}")
    print(f"  batch wall clock        {total_seconds:.3f}s")
    print(f"  output                  {out}")
    print()
    print("  ⚠️ NOTHING ABOUT COST IS ASSERTED — observations on one machine.")
    print(f"  ⚠️ {LABEL}")

    if failures:
        print(f"\n  {len(failures)} GATE FAILURE(S):")
        for failure in failures:
            print(f"    {failure}")
        print("\n  PHASE B IS RED. Do NOT run phase C and do NOT report a yield:")
        print("  a uniqueness verdict we cannot corroborate is not a verdict.")
        return 1

    print("\n  PHASE B IS GREEN. Phase C may grade the UniqueSolution candidates.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
