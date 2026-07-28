"""Loader and structural reader for a PHASE A candidate file (JSONL).

Pure standard library -- this module deliberately does NOT import ortools, for
the same reason `corpus_io` does not: a file that fails to parse must fail for
parse reasons alone, so a red run points at one half rather than two.

⚠️ THE PUZZLE PAYLOAD IS NOT PARSED HERE. It is delegated to
`corpus_io.parse_puzzle`, which is the SAME parser the spike corpus is read
with and which Phase 0 validated against 119 entries. A second parser is
exactly how an [r,c]/transpose bug gets reintroduced, so this module reads the
ENVELOPE around the payload and nothing inside it.

## What a Phase A file looks like

Written by `engine/tool/hard_yield_draw.dart`, one JSON object per line:

    line 1     {"kind": "envelope", ...}   run parameters
    lines 2..n {"kind": "candidate", ...}  one drawn partition each
    last line  {"kind": "trailer", ...}    observed counts and timings

## ⛔ NO TRAILER MEANS THE RUN WAS KILLED, AND THAT IS REFUSED

Phase A appends each row durably as it is produced, so a killed run leaves a
file that is perfectly well-formed and SILENTLY SHORT. The trailer is the only
thing a killed process structurally cannot write, which is what makes its
absence a reliable signal rather than a convention. `load_candidates` raises
rather than returning a partial population: scoring a yield against a truncated
denominator is the failure this refusal exists to prevent.

`complete: false` in a PRESENT trailer is a different and weaker thing -- Phase
A's own attempt cap tripped. That is surfaced on the returned object and left
for the caller to decide about loudly; it is not refused here.
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from pathlib import Path

from corpus_io import Puzzle, parse_puzzle

# Phase A's `kRunSchemaVersion`. Distinct from the PUZZLE schema version, which
# rides inside each payload and is checked by `corpus_io.parse_puzzle`.
SUPPORTED_RUN_SCHEMA_VERSION = 1


class CandidatesError(Exception):
    """Raised when a candidate file does not match the shape this reader expects."""


def _require(condition: bool, message: str) -> None:
    if not condition:
        raise CandidatesError(message)


@dataclass(frozen=True)
class Envelope:
    """Phase A's run parameters, as recorded by the run itself."""

    run: str
    written_by: str
    grid: str
    difficulty_profile: str
    base_seed: int
    candidate_target: int
    warmup_candidates: int
    partitions_per_grid: int
    started_at: str
    label: str
    raw: dict

    @property
    def fresh_grid_per_candidate(self) -> bool:
        """True when Phase A drew a FRESH solved grid per candidate.

        This is the property that makes the population PG0's rather than the
        spike corpus's one-grid proxy, so it is derived and reported rather
        than assumed from a comment.
        """
        return self.partitions_per_grid == 1


@dataclass(frozen=True)
class Trailer:
    """Phase A's observed counts. Its PRESENCE is the completeness signal."""

    complete: bool
    candidates_written: int
    draw_attempts: int
    partition_rejected: int
    solved_grids_built: int
    attempt_cap_tripped: bool
    total_wall_ms: float
    raw: dict


@dataclass(frozen=True)
class Candidate:
    """One drawn partition. NO uniqueness verdict -- Phase A ran none."""

    id: str
    grid_id: int
    grid_seed: int
    partition_index_in_grid: int
    warmup: bool
    cage_count: int
    grid_build_ms: float
    partition_ms: float
    label: str
    puzzle: Puzzle
    puzzle_raw: dict


@dataclass(frozen=True)
class CandidateFile:
    envelope: Envelope
    candidates: tuple[Candidate, ...]
    trailer: Trailer
    path: Path

    @property
    def warmup_count(self) -> int:
        return sum(1 for c in self.candidates if c.warmup)

    @property
    def complete_partitions(self) -> int:
        """Candidates whose cages tile the grid.

        Phase A throws a StateError on any partition that does not, so this
        should equal the candidate count. Reported anyway, as a cheap
        round-trip cross-check: Dart asserted it before serializing, and this
        re-derives it from what Python actually parsed.
        """
        return sum(1 for c in self.candidates if c.puzzle.is_complete_partition)


def _parse_envelope(raw: dict, where: str) -> Envelope:
    _require(
        raw.get("runSchemaVersion") == SUPPORTED_RUN_SCHEMA_VERSION,
        f"{where}: runSchemaVersion={raw.get('runSchemaVersion')!r}, "
        f"expected {SUPPORTED_RUN_SCHEMA_VERSION}",
    )
    try:
        return Envelope(
            run=raw["run"],
            written_by=raw["writtenBy"],
            grid=raw["grid"],
            difficulty_profile=raw["difficultyProfile"],
            base_seed=raw["baseSeed"],
            candidate_target=raw["candidateTarget"],
            warmup_candidates=raw["warmupCandidates"],
            partitions_per_grid=raw["partitionsPerGrid"],
            started_at=raw["startedAt"],
            label=raw["label"],
            raw=raw,
        )
    except KeyError as missing:
        raise CandidatesError(f"{where}: envelope missing {missing}") from missing


def _parse_trailer(raw: dict, where: str) -> Trailer:
    try:
        return Trailer(
            complete=raw["complete"],
            candidates_written=raw["candidatesWritten"],
            draw_attempts=raw["drawAttempts"],
            partition_rejected=raw["partitionRejected"],
            solved_grids_built=raw["solvedGridsBuilt"],
            attempt_cap_tripped=raw["attemptCapTripped"],
            total_wall_ms=raw["totalWallMs"],
            raw=raw,
        )
    except KeyError as missing:
        raise CandidatesError(f"{where}: trailer missing {missing}") from missing


def _parse_candidate(raw: dict, where: str) -> Candidate:
    try:
        payload = raw["puzzle"]
        return Candidate(
            id=raw["id"],
            grid_id=raw["gridId"],
            grid_seed=raw["gridSeed"],
            partition_index_in_grid=raw["partitionIndexInGrid"],
            warmup=raw["warmup"],
            cage_count=raw["cageCount"],
            grid_build_ms=raw["gridBuildMs"],
            partition_ms=raw["partitionMs"],
            label=raw["label"],
            # ⭐ DELEGATED, NEVER REIMPLEMENTED. See the module docstring.
            puzzle=parse_puzzle(payload, where),
            puzzle_raw=payload,
        )
    except KeyError as missing:
        raise CandidatesError(f"{where}: candidate missing {missing}") from missing


def load_candidates(path: Path) -> CandidateFile:
    """Read a Phase A JSONL file, or raise `CandidatesError`.

    Refuses, rather than returning something partial:
      * a file with no lines, or whose first line is not the envelope;
      * a file with NO TRAILER -- a killed Phase A run (see the docstring);
      * a trailer that is not the LAST line;
      * a candidate count disagreeing with the trailer's `candidatesWritten`.

    That last check is the one that catches truncation the trailer alone would
    miss: a file can only satisfy it if every row between the two markers
    survived.
    """
    lines = [
        (number, text)
        for number, text in enumerate(path.read_text(encoding="utf-8").splitlines(), 1)
        if text.strip()
    ]
    _require(bool(lines), f"{path.name}: file is empty")

    records: list[tuple[int, dict]] = []
    for number, text in lines:
        try:
            record = json.loads(text)
        except json.JSONDecodeError as bad:
            raise CandidatesError(
                f"{path.name}:{number}: not valid JSON: {bad}"
            ) from bad
        _require(
            isinstance(record, dict),
            f"{path.name}:{number}: expected a JSON object, got {type(record).__name__}",
        )
        records.append((number, record))

    first_number, first = records[0]
    _require(
        first.get("kind") == "envelope",
        f"{path.name}:{first_number}: first line is kind="
        f"{first.get('kind')!r}, expected 'envelope'",
    )
    envelope = _parse_envelope(first, f"{path.name}:{first_number}")

    last_number, last = records[-1]
    _require(
        last.get("kind") == "trailer",
        f"{path.name}: last line is kind={last.get('kind')!r}, expected 'trailer'. "
        "A file with no trailer is a PARTIAL Phase A run -- the process was "
        "killed. REFUSING to score a truncated population.",
    )
    trailer = _parse_trailer(last, f"{path.name}:{last_number}")

    candidates: list[Candidate] = []
    for number, record in records[1:-1]:
        kind = record.get("kind")
        _require(
            kind == "candidate",
            f"{path.name}:{number}: kind={kind!r} between the envelope and the "
            "trailer, expected 'candidate'",
        )
        candidates.append(_parse_candidate(record, f"{path.name}:{number}"))

    _require(
        len(candidates) == trailer.candidates_written,
        f"{path.name}: {len(candidates)} candidate rows but the trailer records "
        f"candidatesWritten={trailer.candidates_written} -- the file is truncated "
        "or interleaved.",
    )

    seen: set[str] = set()
    for candidate in candidates:
        _require(
            candidate.id not in seen,
            f"{path.name}: duplicate candidate id {candidate.id!r}",
        )
        seen.add(candidate.id)

    return CandidateFile(
        envelope=envelope,
        candidates=tuple(candidates),
        trailer=trailer,
        path=path,
    )
