#!/usr/bin/env bash
#
# pool/run_shard.sh — ONE PG3 shard: phases A -> B -> C -> D, one genSeed, one
# directory, nothing shared with any other shard.
#
#   bash pool/run_shard.sh --arm 9x9-mh --gen-seed 1000000000000 \
#        --shard-size 5000 --out-root pool/out
#
# ⚠️ PHASE E IS NOT HERE, AND THAT IS DELIBERATE. pg3_manifest.dart scans every
# pack on disk, checks id uniqueness across the whole pool, and ABORTS when an
# in-scope bucket is short of target — with no escape flag. On shard 1 of ~100
# every bucket is short, so a per-shard phase E would abort every shard until
# the last one, and its abort would be indistinguishable from a real failure.
# Phase E is a POOL-LEVEL finalization step, run once by run_pool.sh.
#
# ⛔ INVARIANT A — ABORT MEANS ZERO WRITTEN AND THE SEED RETIRED. Any phase
# failure, any phase-A trailer reading complete:false, and any CP-SAT cap hit
# aborts this shard: no pack, no partial pack, no manifest entry, no DONE
# marker. The re-run takes the NEXT strided seed, never this one.
#
# ⚠️ TARGETS BASH 3.2 (the macOS system bash).
#
# Every constant this script reads — PG3_EASY_GIVENS,
# PG3_CPSAT_TIME_LIMIT_DEFAULT and the rest — is defined ONCE in pool/lib.sh,
# where pool/lib_test.sh pins it. Nothing is redefined here.
#
# Read alongside docs/PG3_HARNESS.md (§1, §2, §4) and pool/README.md.
# CLAUDE.md wins on any conflict.

set -Eeuo pipefail

REPO_ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=pool/lib.sh
. "$REPO_ROOT/pool/lib.sh"

ARM=""
GEN_SEED=""
SHARD_SIZE=""
OUT_ROOT=""
RUN_LABEL=""
CPSAT_TIME_LIMIT=$PG3_CPSAT_TIME_LIMIT_DEFAULT
EMISSION_CAP=""
DIG_NODE_BUDGET=""
FORCE=0
DRY_RUN=0
SIMULATE_FAIL=""

usage() {
  cat <<'EOF'
usage: bash pool/run_shard.sh --arm <9x9-mh|9x9-easy|6x6-all>
         --gen-seed <int> --shard-size <int> --out-root <path>

required:
  --arm                9x9-mh   givens-free, Easy profile, packs medium+hard
                       9x9-easy digs to 12 givens, packs easy
                       6x6-all  givens-free, Easy profile, packs all three
  --gen-seed           this shard's genSeed. STRIDED, never base+k — see
                       invariant S. run_pool.sh computes it; passing one by
                       hand is how intervals overlap.
  --shard-size         candidates to draw (phase A --target)
  --out-root           shards land in <root>/runs/, packs in <root>/packs/

optional:
  --run-label          shard directory prefix, default = --arm. Used so a
                       tuning run's directories fall outside the production
                       glob.
  --cpsat-time-limit   phase B ceiling in seconds, default 60
  --emission-cap       phase D per-tier net; omitted means the tool's default
  --dig-node-budget    REQUIRED for 9x9-easy, no default (PG2)
  --force              the only way past the no-overwrite guard
  --dry-run            print every command and decision, execute nothing
  --simulate-fail      A|B|C|D — force the abort path at that phase. Requires
                       --dry-run.
EOF
}

die() {
  printf '\n  REFUSED: %s\n\n' "$*" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --arm)              ARM=${2:-}; shift 2 ;;
    --gen-seed)         GEN_SEED=${2:-}; shift 2 ;;
    --shard-size)       SHARD_SIZE=${2:-}; shift 2 ;;
    --out-root)         OUT_ROOT=${2:-}; shift 2 ;;
    --run-label)        RUN_LABEL=${2:-}; shift 2 ;;
    --cpsat-time-limit) CPSAT_TIME_LIMIT=${2:-}; shift 2 ;;
    --emission-cap)     EMISSION_CAP=${2:-}; shift 2 ;;
    --dig-node-budget)  DIG_NODE_BUDGET=${2:-}; shift 2 ;;
    --force)            FORCE=1; shift ;;
    --dry-run)          DRY_RUN=1; shift ;;
    --simulate-fail)    SIMULATE_FAIL=${2:-}; shift 2 ;;
    -h|--help)          usage; exit 0 ;;
    *)                  usage >&2; die "unknown option \"$1\"" ;;
  esac
done

[ -n "$ARM" ]        || { usage >&2; die "--arm is required"; }
[ -n "$GEN_SEED" ]   || { usage >&2; die "--gen-seed is required"; }
[ -n "$SHARD_SIZE" ] || { usage >&2; die "--shard-size is required"; }
[ -n "$OUT_ROOT" ]   || { usage >&2; die "--out-root is required"; }

pg3_arm_grid_size "$ARM" >/dev/null || die "unknown arm \"$ARM\""
[ -n "$RUN_LABEL" ] || RUN_LABEL=$ARM

case "$SIMULATE_FAIL" in
  ""|A|B|C|D) ;;
  *) die "--simulate-fail must be one of A, B, C, D" ;;
esac
if [ -n "$SIMULATE_FAIL" ] && [ "$DRY_RUN" -eq 0 ]; then
  die "--simulate-fail requires --dry-run. It is a review aid, not a kill switch."
fi

GRID_SIZE=$(pg3_arm_grid_size "$ARM")

# ⛔ --out-root MUST BE ABSOLUTE BEFORE ANY PHASE USES IT. Each phase runs in a
# DIFFERENT working directory — phase A and phases C/D from engine/, phase B
# from spike/cpsat/ — so a relative root would resolve to engine/pool/out and
# spike/cpsat/pool/out, silently scattering a shard across three directories
# and leaving every downstream path pointing at a file that is not there.
# Resolved against the INVOCATION cwd, which is what a relative argument means.
case "$OUT_ROOT" in
  /*) ;;
  *)  OUT_ROOT="$PWD/$OUT_ROOT" ;;
esac

# ⛔ PG2: --dig-node-budget stays REQUIRED with no default, and the reason is
# not ceremony. Forcing the operator to state the value is what puts it in the
# run trailer, and that recorded value is the only thing that makes the
# headroom finding checkable at all. A convenience default would silently
# decouple the run from SolverBudget.standard.
if pg3_arm_is_dig "$ARM"; then
  [ -n "$DIG_NODE_BUDGET" ] \
    || die "--dig-node-budget is REQUIRED for the $ARM arm and has no default (PG2)"
else
  [ -z "$DIG_NODE_BUDGET" ] \
    || die "--dig-node-budget applies only to the dig arm; $ARM draws givens-free"
fi

# ── paths ───────────────────────────────────────────────────────────────────

SHARD_DIR="$OUT_ROOT/runs/${RUN_LABEL}-s${GEN_SEED}"
PACKS_DIR="$OUT_ROOT/packs"

# The stems the phase-A tools actually produce, read off their source rather
# than guessed: hard_yield_draw.dart builds
# candidates_{size}x{size}_{profile}_s{seed}_n{target}.jsonl, and
# givens_sweep_draw.dart builds
# candidates_9x9_{profile}_n{givens}_s{seed}_t{target}.jsonl.
if pg3_arm_is_dig "$ARM"; then
  STEM="9x9_easy_n${PG3_EASY_GIVENS}_s${GEN_SEED}_t${SHARD_SIZE}"
else
  STEM="${GRID_SIZE}x${GRID_SIZE}_easy_s${GEN_SEED}_n${SHARD_SIZE}"
fi

CANDIDATES="$SHARD_DIR/candidates_${STEM}.jsonl"
VERDICTS="$SHARD_DIR/verdicts_${STEM}.jsonl"
GRADES="$SHARD_DIR/grades_${STEM}.jsonl"
PHASE_D_LOG="$SHARD_DIR/phase_d.log"

# ── reporting ───────────────────────────────────────────────────────────────

say()  { printf '%s\n' "$*"; }
show() { printf '    $ %s\n' "$*"; }

# ⛔ The invariant-A consequences, printed at every abort so an operator meets
# them at the moment they matter rather than in a README.
abort() {
  local phase=$1
  local reason=$2

  if [ "$DRY_RUN" -eq 0 ]; then
    {
      printf 'arm            %s\n' "$ARM"
      printf 'runLabel       %s\n' "$RUN_LABEL"
      printf 'genSeed        %s\n' "$GEN_SEED"
      printf 'shardSize      %s\n' "$SHARD_SIZE"
      printf 'failedPhase    %s\n' "$phase"
      printf 'reason         %s\n' "$reason"
      printf 'abortedAt      %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    } > "$SHARD_DIR/ABORTED"
  fi

  say ""
  say "  ⛔ SHARD ABORTED AT PHASE $phase — NOTHING WAS WRITTEN."
  say "     $reason"
  say ""
  say "     No pack, no partial pack, no manifest entry, no DONE marker."
  say "     A partial pack is the worst outcome available: it is the gap in the"
  say "     index sequence, made durable."
  say ""
  say "     THE SEED IS SPENT. Re-running genSeed $GEN_SEED redraws the"
  say "     identical population up to the failing candidate — same work, same"
  say "     failure — and would collide with anything that survived. The re-run"
  say "     takes the NEXT strided seed."
  say ""
  say "     The directory is KEPT: $SHARD_DIR"
  say "     Its existence is what retires this seed. Deleting it lets k regress,"
  say "     and the next resume redraws this population under a new pack id."
  say "════════════════════════════════════════════════════════════"
  exit 1
}

# The --simulate-fail hook fires at the point that phase's guard would, BEFORE
# the tool is invoked.
#
# ⭐ FOR PHASE D THAT PLACEMENT IS THE WHOLE POINT: pg3_pack.dart's writePacks
# is the LAST statement of runPhaseD, so an abort inside the tool leaves the
# out-dir untouched — and an abort BEFORE the tool runs never reaches it at
# all. Injecting here is what DEMONSTRATES "zero written + no DONE" for D
# rather than asserting it. The narration below walks each consequence.
maybe_simulate() {
  if [ "$SIMULATE_FAIL" = "$1" ]; then
    if [ "$1" = "D" ]; then
      say "    [simulate] phase D is NOT invoked."
      say "    [simulate]   -> pg3_pack.dart never runs, so writePacks is never reached"
      say "    [simulate]   -> $PACKS_DIR is untouched: zero packs, zero partial packs"
      say "    [simulate]   -> no DONE marker is written below"
      say "    [simulate]   -> run_pool.sh sees exit 1 and advances k to the next seed"
    fi
    abort "$1" "--simulate-fail $1 (dry-run injection; no tool was invoked)"
  fi
}

# ── the no-overwrite guard ──────────────────────────────────────────────────
#
# ⚠️ Phase A WARNS AND PROCEEDS on a file of the same parameters, and phase B
# APPENDS one durable record per verdict. Both are right for a measurement run
# and dangerous for an unattended production one, which is why the guard lives
# here rather than in the tools.

say "══ PG3 SHARD ══════════════════════════════════════════════"
say "[shard] arm         $ARM   (grid ${GRID_SIZE}x${GRID_SIZE}, packs $(pg3_arm_tiers "$ARM"))"
say "[shard] genSeed     $GEN_SEED"
say "[shard] shard size  $SHARD_SIZE candidates"
if pg3_arm_is_dig "$ARM"; then
  say "[shard] mode        DIG to $PG3_EASY_GIVENS givens (dig node budget $DIG_NODE_BUDGET)"
else
  say "[shard] mode        GIVENS-FREE"
fi
say "[shard] dir         $SHARD_DIR"
say "[shard] packs       $PACKS_DIR"
if [ "$DRY_RUN" -eq 1 ]; then
  say "[shard] ⚠️ DRY RUN — nothing is executed and nothing is written."
fi
say ""

BLOCKER=""
if [ -e "$SHARD_DIR/DONE" ]; then
  BLOCKER="a DONE marker (this shard already completed)"
elif [ -e "$SHARD_DIR/ABORTED" ]; then
  BLOCKER="an ABORTED marker (this seed is SPENT — take the next strided seed)"
elif [ -f "$CANDIDATES" ] && pg3_is_trailer_line "$CANDIDATES"; then
  BLOCKER="a trailer-bearing phase-A file"
fi

if [ -n "$BLOCKER" ]; then
  if [ "$FORCE" -eq 1 ]; then
    say "[shard] ⚠️ --force: proceeding into a directory holding $BLOCKER."
  else
    die "$SHARD_DIR holds $BLOCKER. Refusing to launch into it. Pass --force only if you know why."
  fi
fi

# ⭐ THE DIRECTORY IS CREATED BEFORE PHASE A RUNS, so a shard that dies for any
# reason — including a phase-A tool that never launches — still leaves the
# directory that retires its seed.
if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p "$SHARD_DIR" "$PACKS_DIR"
  rm -f "$SHARD_DIR/ABORTED"
  if pg3_arm_is_dig "$ARM"; then DIG_FLAG=yes; else DIG_FLAG=no; fi
  {
    printf 'arm            %s\n' "$ARM"
    printf 'runLabel       %s\n' "$RUN_LABEL"
    printf 'genSeed        %s\n' "$GEN_SEED"
    printf 'shardSize      %s\n' "$SHARD_SIZE"
    printf 'gridSize       %s\n' "$GRID_SIZE"
    printf 'dig            %s\n' "$DIG_FLAG"
    printf 'digNodeBudget  %s\n' "${DIG_NODE_BUDGET:-n/a}"
    printf 'cpsatTimeLimit %s\n' "$CPSAT_TIME_LIMIT"
    printf 'startedAt      %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } > "$SHARD_DIR/SHARD"
fi

# ── PHASE A — draw (+ dig on the 9x9 Easy arm) ──────────────────────────────

say "── phase A — draw"
maybe_simulate A

if pg3_arm_is_dig "$ARM"; then
  # ⛔ NEVER --max-wall-minutes. The soft wall stop writes a trailer and stops
  # mid-population, making the drawn candidate set a function of the clock —
  # the same nondeterminism as a dropped cap-hit row, one phase earlier.
  PHASE_A=(dart run --enable-asserts tool/givens_sweep_draw.dart
           --givens "$PG3_EASY_GIVENS"
           --profile easy
           --seed "$GEN_SEED"
           --target "$SHARD_SIZE"
           --dig-node-budget "$DIG_NODE_BUDGET"
           --warmup 0
           --out-dir "$SHARD_DIR")
else
  # ⚠️ profile easy on an arm that packs HARD is CORRECT, not a typo. At 9x9
  # the profile inversion is a standing production instruction — to produce
  # Hard 9x9, draw with the Easy profile. At 6x6 the Easy profile simply yields
  # a healthy spread across all three tiers, and the inversion does NOT
  # transfer. Profile names describe the BIAS APPLIED, not the TIER PRODUCED.
  #
  # --warmup 0 everywhere: warmup exists to keep JIT noise out of TIMING
  # statistics, which PG3 does not care about, and a warmup row is a perfectly
  # good puzzle that discarding would waste.
  PHASE_A=(dart run --enable-asserts tool/hard_yield_draw.dart
           --grid-size "$GRID_SIZE"
           --profile easy
           --seed "$GEN_SEED"
           --target "$SHARD_SIZE"
           --warmup 0
           --out-dir "$SHARD_DIR")
fi

show "(cd engine && ${PHASE_A[*]})"
if [ "$DRY_RUN" -eq 0 ]; then
  status=0
  ( cd "$REPO_ROOT/engine" && "${PHASE_A[@]}" ) || status=$?
  [ "$status" -eq 0 ] || abort A "phase A exited $status"

  [ -f "$CANDIDATES" ] || abort A "phase A wrote no $CANDIDATES"

  # ⚠️ THE EXIT CODE IS NOT ENOUGH. hard_yield_draw.dart sets
  # complete = !capTripped and still exits 0 when the attempt cap stopped it
  # short; givens_sweep_draw.dart does the same for its wall stop. A shard
  # drawn short is a shard whose population is a function of a limit rather
  # than of its seed.
  pg3_trailer_says "$CANDIDATES" complete true \
    || abort A "phase A trailer is not complete:true — the draw stopped short or was killed"
fi

# ── PHASE B — CP-SAT adjudicates uniqueness ─────────────────────────────────

say "── phase B — CP-SAT uniqueness"
maybe_simulate B

PHASE_B=(../.venv/bin/python run_hard_yield.py "$CANDIDATES"
         --time-limit "$CPSAT_TIME_LIMIT"
         --out "$VERDICTS")

show "(cd spike/cpsat && ${PHASE_B[*]})"
if [ "$DRY_RUN" -eq 0 ]; then
  status=0
  ( cd "$REPO_ROOT/spike/cpsat" && "${PHASE_B[@]}" ) || status=$?
  [ "$status" -eq 0 ] || abort B "phase B exited $status"

  [ -f "$VERDICTS" ] || abort B "phase B wrote no $VERDICTS"

  # ⛔ CHECK 2 OF 4, AND THE ONE THE EXIT CODE CANNOT CARRY.
  # Paraphrasing run_hard_yield.py's own header: verdict counts, timings and
  # cap hits are only OBSERVED AND PRINTED, and its non-zero exits are the
  # correctness gate and the start/end probe's verdict check. A cap hit is
  # neither, so the process returns 0. A CpSatAbandoned verdict is UNDECIDED —
  # neither unique nor multiple — and because the ceiling is WALL CLOCK the
  # verdict is not a function of the candidate: the same shard replayed can
  # decide it one time and abandon it the next.
  caps=$(pg3_cap_hit_count "$VERDICTS")
  [ "$caps" -eq 0 ] \
    || abort B "$caps CP-SAT cap hit(s). An undecided row may never be dropped and the shard continued: phase D assigns index by arrival order, so every later keeper would shift down one and the drift tripwire would fire across the whole pack."

  # ⚠️ CHECK 3 — the batch must have finished, not been killed mid-run.
  pg3_trailer_says "$VERDICTS" complete true \
    || abort B "phase B trailer is not complete:true — the batch was killed"

  # ⚠️ CHECK 4 — NOT DUPLICATION OF CHECK 1, AND DO NOT DELETE IT AS SUCH.
  # It catches what neither of the others can: a NON-CAP correctness-gate
  # failure — CP-SAT's unique solution disagreeing cell-wise with the stored
  # solved grid, or the gate running with ZERO COVERAGE (no candidate was
  # cells-comparable, and a gate that never ran would otherwise read as a gate
  # that passed). Check 1 sees only the exit status of a process that may have
  # been signalled; check 2 sees only cap hits, which this is not.
  pg3_trailer_says "$VERDICTS" gatePassed true \
    || abort B "phase B recorded a correctness-gate failure (cell mismatch or zero coverage)"
fi

# ── PHASE C — our Grader assigns tier ───────────────────────────────────────

say "── phase C — grade (tier is OURS: invariant #3)"
maybe_simulate C

PHASE_C=(dart run --enable-asserts tool/hard_yield_grade.dart "$VERDICTS" "$GRADES")

show "(cd engine && ${PHASE_C[*]})"
if [ "$DRY_RUN" -eq 0 ]; then
  status=0
  ( cd "$REPO_ROOT/engine" && "${PHASE_C[@]}" ) || status=$?
  # Phase C hard-fails on a Contradiction — a sound elimination cannot empty a
  # cell on a CP-SAT-proven-satisfiable puzzle, so that is an ENGINE BUG rather
  # than a bad puzzle — and it refuses to run at all when phase B recorded
  # sourceComplete:false. Both are belt-and-braces with the checks above.
  [ "$status" -eq 0 ] || abort C "phase C exited $status"

  [ -f "$GRADES" ] || abort C "phase C wrote no $GRADES"
  pg3_trailer_says "$GRADES" complete true \
    || abort C "phase C trailer is not complete:true"
fi

# ── PHASE D — route graded keepers into KPZ1 packs ──────────────────────────

say "── phase D — pack"
maybe_simulate D

PHASE_D=(dart run --enable-asserts tool/pg3_pack.dart
         --grades "$GRADES"
         --out-dir "$PACKS_DIR")
if [ -n "$EMISSION_CAP" ]; then
  PHASE_D=("${PHASE_D[@]}" --emission-cap "$EMISSION_CAP")
fi

show "(cd engine && ${PHASE_D[*]})"
if [ "$DRY_RUN" -eq 0 ]; then
  status=0
  ( cd "$REPO_ROOT/engine" && "${PHASE_D[@]}" ) 2>&1 | tee "$PHASE_D_LOG" || status=$?
  [ "$status" -eq 0 ] || abort D "phase D exited $status"
fi

# ── DONE ────────────────────────────────────────────────────────────────────
#
# ⚠️ WRITTEN ONLY AFTER PHASE D SUCCEEDS, which is what makes resume trivial: a
# completed shard is skipped, and anything else has its seed retired.
#
# ⚠️ AND `DONE` DOES NOT IMPLY A PACK EXISTS. A shard whose keepers all stalled
# writes no pack at all and still exits 0 — pg3_pack.dart prints "no tier
# produced a keeper — no pack written" and returns normally. Nothing downstream
# may infer a pack from a DONE marker.

if [ "$DRY_RUN" -eq 0 ]; then
  # Pack ids come from phase D's OWN stdout — never from a before/after listing
  # of the packs directory, because under --concurrency other shards are
  # writing into it at the same moment and a diff would attribute their packs
  # to this shard.
  #
  # The pattern is verified against the tool, not assumed: pg3_pack.dart prints
  # '[pg3d] ${pack.packId.padRight(24)} ...' and pack_format.dart builds
  # packId as '{size}x{size}-{tier}-s{genSeed}'. No other [pg3d] line can match
  # — in:, out:, emission cap:, skipped and "no tier produced a keeper" all
  # fail the shape, and the surplus line is indented past the prefix.
  PACK_IDS=$(grep -oE '^\[pg3d\] [0-9]x[0-9]-[a-z]+-s[0-9]+' "$PHASE_D_LOG" 2>/dev/null \
             | awk '{print $2}' | tr '\n' ' ' || true)
  {
    printf 'arm            %s\n' "$ARM"
    printf 'runLabel       %s\n' "$RUN_LABEL"
    printf 'genSeed        %s\n' "$GEN_SEED"
    printf 'shardSize      %s\n' "$SHARD_SIZE"
    printf 'packs          %s\n' "${PACK_IDS:-none (no tier produced a keeper)}"
    printf 'finishedAt     %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } > "$SHARD_DIR/DONE"
  say ""
  say "[shard] DONE  packs: ${PACK_IDS:-none (no tier produced a keeper)}"
else
  say ""
  say "[shard] dry run complete — no phase was executed, no marker was written."
fi

say "════════════════════════════════════════════════════════════"
