#!/usr/bin/env python3
"""t_score.py — the T-gate scorer.

Scores the three bars LOCKED in `docs/t_calibration_prediction.md` (commit
b237b4d) against the built pool. Where this tool restates a bar, THE LOCKED DOC
WINS.

    BAR D — drift tripwire.       Three sub-checks, each exactly 0.
    BAR A — health floor.         Six listed buckets, non-empty, target order.
    BAR B — cut-point separation. Both rungs adjacent to each shipping cut
                                  populated. THE LOAD-BEARING BAR.

── WHAT THIS TOOL DELIBERATELY DOES NOT DO ─────────────────────────────────

  * NO REGRADE. T reads the BAKED `r` off each record and never re-derives it.
    `Grader` is not invoked, no KPZ1 payload is decoded, `p` and `s` are never
    touched. A re-grade would be check 8's job, and check 8 already ran in PG4.
  * NO CP-SAT. Uniqueness is not T's question; PG4 settled it.
  * NO WRITES ANYWHERE UNDER pool/out. Read-only, no manifest rewrite, no shard
    replay. There is no write-hazard tier here, unlike PG4 checks 4/6/7.

── ⚠️ THE TRANSCRIPTION, AND WHY IT SELF-VERIFIES ──────────────────────────

`tierFor` is TRANSCRIBED here rather than called through a Dart build (CLAUDE.md
reserves `dart run` to Rohan's terminal). A transcription can drift from source,
and a drift checker running against a drifted transcription is worthless — so
`verify_transcription()` PARSES `engine/lib/src/tier_table.dart` and aborts
unless the parsed `_byRung` and `_capFor` match the constants below exactly.
The transcription is therefore checked against source on every run, not trusted.

── ⚠️ BAR D SUB-CHECK 2 PARSES THE ID. MEASUREMENT ONLY. ───────────────────

`pack_format.dart` states that the id has NO parser by design and must never be
decomposed in production. Reading the tier segment out of an id is legitimate as
a one-off cross-check and must NEVER harden into a shipped parser: the loader
keys seen-state on the id as an opaque string, and that stays true.

Usage:  python3 spike/t_score.py [--root pool/out]
"""

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

# ── The transcription under test (verified against source at run time) ──────

TIER_ORDER = ["beginner", "easy", "medium", "hard", "expert"]

BY_RUNG = {
    0: "beginner",
    1: "beginner",
    2: "easy",
    3: "medium",
    4: "medium",
    5: "hard",
    6: "expert",
}
FALLBACK = "hard"          # _byRung[r] ?? Difficulty.hard
CAP_SIZE_6 = "hard"        # _capFor: config.size == 6 ? hard : expert
CAP_OTHER = "expert"

SHIPPING_TIERS = ("easy", "medium", "hard")
TARGET_ORDER = 4000        # kPerBucketTarget


def tier_for(rung: int, size: int) -> str:
    """A literal transcription of TierTable.tierFor."""
    base = BY_RUNG.get(rung, FALLBACK)
    cap = CAP_SIZE_6 if size == 6 else CAP_OTHER
    return base if TIER_ORDER.index(base) <= TIER_ORDER.index(cap) else cap


def verify_transcription(repo_root: Path) -> None:
    """Abort unless the constants above match tier_table.dart exactly."""
    src = (repo_root / "engine/lib/src/tier_table.dart").read_text()

    body = re.search(r"_byRung\s*=\s*\{(.*?)\};", src, re.S)
    if not body:
        abort("could not locate _byRung in tier_table.dart")
    parsed = {
        int(k): v
        for k, v in re.findall(r"(\d+)\s*:\s*Difficulty\.(\w+)", body.group(1))
    }
    if parsed != BY_RUNG:
        abort(f"TRANSCRIPTION DRIFT: source _byRung is {parsed}, "
              f"this tool transcribes {BY_RUNG}")

    if not re.search(r"_byRung\[hardestRung\]\s*\?\?\s*Difficulty\.hard", src):
        abort("TRANSCRIPTION DRIFT: the '?? Difficulty.hard' fallback is not "
              "in tier_table.dart as transcribed")

    cap = re.search(
        r"_capFor\(GridConfig config\)\s*=>\s*"
        r"config\.size == 6 \? Difficulty\.(\w+) : Difficulty\.(\w+);", src)
    if not cap:
        abort("could not locate _capFor in tier_table.dart")
    if (cap.group(1), cap.group(2)) != (CAP_SIZE_6, CAP_OTHER):
        abort(f"TRANSCRIPTION DRIFT: source _capFor is {cap.groups()}, "
              f"this tool transcribes {(CAP_SIZE_6, CAP_OTHER)}")

    print("  transcription verified against engine/lib/src/tier_table.dart "
          f"— _byRung {BY_RUNG}, fallback ?? {FALLBACK}, "
          f"cap 6x6={CAP_SIZE_6} else {CAP_OTHER}")


def shipping_cuts() -> list[tuple[int, int]]:
    """Cut points DERIVED from the table, never hardcoded.

    A cut sits between rungs k and k+1 whenever they map to different tiers and
    BOTH tiers ship. Derived so the scorer cannot smuggle in the answer: if the
    table moved, the cuts scored would move with it.
    """
    cuts = []
    for k in range(0, max(BY_RUNG) + 1):
        below, above = tier_for(k, 9), tier_for(k + 1, 9)
        if below != above and below in SHIPPING_TIERS and above in SHIPPING_TIERS:
            cuts.append((k, k + 1))
    return cuts


def abort(message: str) -> None:
    print(f"\n⛔ ABORT — {message}", file=sys.stderr)
    print("   ABORT IS NOT A BAR FAILURE. Nothing was scored.", file=sys.stderr)
    sys.exit(2)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", default="pool/out")
    args = ap.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    root = Path(args.root)
    if not root.is_absolute():
        root = repo_root / root

    print("═" * 78)
    print("T-GATE SCORED RUN — bars locked in docs/t_calibration_prediction.md "
          "(b237b4d)")
    print("═" * 78)
    print("\nPRE-FLIGHT")
    verify_transcription(repo_root)

    manifest_path = root / "manifest.json"
    if not manifest_path.exists():
        abort(f"no manifest at {manifest_path}")
    manifest = json.loads(manifest_path.read_text())
    listed = manifest["packs"]
    print(f"  manifest {manifest_path} — {len(listed)} LISTED packs "
          f"(reserve packs are scored out; see honest scope)")

    cuts = shipping_cuts()
    print(f"  shipping cuts derived from the table: "
          f"{', '.join(f'{a}/{b}' for a, b in cuts)}")

    # ── read ────────────────────────────────────────────────────────────────
    d1 = []   # pack tier vs tierFor(r)
    d2 = []   # id tier segment vs pack tier
    d3 = []   # pack header vs manifest entry
    rungs_all = Counter()
    per_bucket = defaultdict(lambda: {"n": 0, "packs": 0, "rungs": Counter()})
    per_geometry_rungs = defaultdict(Counter)
    total = 0

    for entry in listed:
        size = entry["boxRows"] * entry["boxCols"]
        bucket = f"{size}x{size}-{entry['tier']}"
        pack = json.loads((root / entry["file"]).read_text())

        # ── BAR D sub-check 3 — pack header vs manifest entry ───────────────
        for field in ("packId", "tier", "boxRows", "boxCols", "count"):
            if pack.get(field) != entry.get(field):
                d3.append(f"{entry['packId']}: header {field}="
                          f"{pack.get(field)!r} vs manifest {entry.get(field)!r}")
        if pack.get("count") != len(pack.get("puzzles", [])):
            d3.append(f"{entry['packId']}: count={pack.get('count')} but "
                      f"{len(pack.get('puzzles', []))} records present")

        b = per_bucket[bucket]
        b["packs"] += 1
        for rec in pack["puzzles"]:
            r = rec["r"]                       # ⭐ THE BAKED RUNG. No regrade.
            total += 1
            rungs_all[r] += 1
            b["n"] += 1
            b["rungs"][r] += 1
            per_geometry_rungs[size][r] += 1

            # ── BAR D sub-check 1 — declared tier vs tierFor(stored r) ──────
            derived = tier_for(r, size)
            if derived != pack["tier"]:
                d1.append(f"{rec['id']}: r={r} re-derives {derived!r} but pack "
                          f"is {pack['tier']!r}")

            # ── BAR D sub-check 2 — id tier segment vs pack tier ────────────
            # ⚠️ MEASUREMENT-ONLY PARSE. Never a shipped parser.
            parts = rec["id"].split("-")
            if len(parts) != 4 or parts[1] != pack["tier"]:
                d2.append(f"{rec['id']}: tier segment disagrees with pack tier "
                          f"{pack['tier']!r}")

    # ── VERDICT FIRST ───────────────────────────────────────────────────────
    d_green = not (d1 or d2 or d3)
    buckets_expected = [f"{s}x{s}-{t}" for s in (9, 6) for t in SHIPPING_TIERS]
    missing = [b for b in buckets_expected if per_bucket[b]["n"] == 0]
    a_green = not missing
    cut_counts = {r: rungs_all.get(r, 0) for a, b in cuts for r in (a, b)}
    b_green = all(v > 0 for v in cut_counts.values())

    def mark(ok):
        return "✅ PASS" if ok else "❌ FAIL"

    print("\n" + "═" * 78)
    print("SCOREBOARD — verdict first")
    print("═" * 78)
    print(f"  BAR D  drift tripwire        exactly 0, three ways   "
          f"{len(d1)} / {len(d2)} / {len(d3)}        {mark(d_green)}")
    print(f"  BAR A  health floor (weak)   six buckets, non-empty  "
          f"{len(buckets_expected) - len(missing)} of 6 populated  "
          f"{mark(a_green)}")
    print(f"  BAR B  cut-point separation  both sides of each cut  "
          f"{sum(1 for v in cut_counts.values() if v > 0)} of "
          f"{len(cut_counts)} rungs populated  {mark(b_green)}   "
          f"⭐ LOAD-BEARING")
    print(f"\n  scored over {total:,} listed records in {len(listed)} listed "
          f"packs")

    # ── detail ──────────────────────────────────────────────────────────────
    print("\n" + "─" * 78)
    print("BAR D — drift tripwire (bar: exactly 0 on each sub-check)")
    print("─" * 78)
    for name, fails in (
        ("1. pack tier == tierFor(record.r, config)", d1),
        ("2. id tier segment == pack tier  [measurement-only parse]", d2),
        ("3. pack header == manifest entry", d3),
    ):
        print(f"  {name}: {len(fails)} disagreements of {total:,}")
        for f in fails[:5]:
            print(f"       {f}")
        if len(fails) > 5:
            print(f"       … and {len(fails) - 5} more")

    print("\n" + "─" * 78)
    print("BAR A — health floor (bar: six buckets, non-empty, target order)")
    print("─" * 78)
    for name in buckets_expected:
        b = per_bucket[name]
        flag = "" if b["n"] >= TARGET_ORDER else "   ⚠️ below target order"
        print(f"  {name:<12} {b['n']:>6,} records   {b['packs']:>3} packs{flag}")
    if missing:
        print(f"  MISSING/EMPTY: {missing}")

    print("\n" + "─" * 78)
    print("BAR B — cut-point separation, adjacent-rung (⭐ THE LOAD-BEARING BAR)")
    print("─" * 78)
    for a, b in cuts:
        below, above = rungs_all.get(a, 0), rungs_all.get(b, 0)
        ok = "✅" if below > 0 and above > 0 else "❌"
        print(f"  cut {a}/{b} — {tier_for(a, 9)} | {tier_for(b, 9)}:  "
              f"r{a} = {below:,} records   r{b} = {above:,} records   {ok}")

    # ── diagnostics — ⛔ NOT BARS ────────────────────────────────────────────
    print("\n" + "─" * 78)
    print("🔍 DIAGNOSTICS — ⛔ NOT BARS. Reported because they were measured.")
    print("─" * 78)
    print("  band occupancy (the demoted clause — scores nothing):")
    for size in (9, 6):
        for tier in SHIPPING_TIERS:
            band = sorted(r for r in BY_RUNG if tier_for(r, size) == tier)
            filled = [r for r in band if per_geometry_rungs[size].get(r, 0) > 0]
            note = "" if filled == band else "   ← band wider than the pool fills"
            print(f"    {size}x{size}-{tier:<7} band {{{','.join(map(str, band))}}}"
                  f"  populated {{{','.join(map(str, filled))}}}{note}")
    print("\n  rung histogram per listed bucket:")
    for name in buckets_expected:
        h = per_bucket[name]["rungs"]
        n = per_bucket[name]["n"]
        parts = "  ".join(f"r{r}: {h[r]:,} ({100.0 * h[r] / n:.1f}%)"
                          for r in sorted(h))
        print(f"    {name:<12} {parts}")
    print("\n  pool-wide rung values present: "
          f"{{{','.join(map(str, sorted(rungs_all)))}}}")

    print("\n" + "═" * 78)
    if d_green and a_green and b_green:
        print("ALL THREE BARS GREEN.")
    else:
        print("⛔ AT LEAST ONE BAR IS RED — see the scoreboard. This is a "
              "STOP-and-report.")
    print("═" * 78)
    return 0 if (d_green and a_green and b_green) else 1


if __name__ == "__main__":
    sys.exit(main())
