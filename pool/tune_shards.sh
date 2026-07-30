#!/usr/bin/env bash
#
# pool/tune_shards.sh — the SHARD-COUNT run: measure THROUGHPUT against
# --concurrency on fixed total work.
#
#   bash pool/tune_shards.sh --out-root pool/out
#
# ⚠️ THIS IS NOT THE CALIBRATION RUN, AND THE TWO ARE NEVER COLLAPSED. The
# calibration run measures per-keeper YIELD (how many candidates per keeper, so
# wave 1 and the ETA can be sized). This measures THROUGHPUT (how much wall
# clock a given --concurrency buys). Different quantities, reported separately.
#
# ⭐ WALL CLOCK IS max(shard), NOT total/N. This machine has 4 performance and 6
# efficiency cores, so shards landing on efficiency cores run materially slower
# and a wave finishes when its SLOWEST shard does. Per-shard walls are reported
# individually so that skew is visible rather than averaged away — averaging is
# exactly what would hide the thing being measured.
#
# ⛔ 24 DISTINCT SHARDS, NOT 8 REPLAYED THREE TIMES. Each concurrency level
# draws its own strided seeds from PG3_ARM_BASE_TUNING, k advancing across all
# three levels. Replaying the same 8 seeds at 2, 4 and 8 would put the IDENTICAL
# 8 populations into the pool three times — triplicate content that every
# downstream count reports as healthy, which is the invariant-S failure arriving
# through the tuning harness instead of through the launcher.
#
# ⛔ THE TUNED VALUE IS RECORDED, NEVER BAKED IN. --concurrency stays a
# parameter of run_pool.sh; what this run produces is a number for
# pool/README.md, not a constant for lib.sh.
#
# Total work per level is identical (--shards x --shard-size), so the levels are
# comparable even though the populations differ.
#
# ⚠️ TARGETS BASH 3.2 (the macOS system bash).

set -Eeuo pipefail

REPO_ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=pool/lib.sh
. "$REPO_ROOT/pool/lib.sh"

# The 9x9-mh arm, per PG3_HARNESS §8: the arm whose per-candidate cost dominates
# the pool build, so it is the one worth tuning against.
readonly TUNE_ARM=9x9-mh

# Outside the production glob: 9x9-mh-s* does not match 9x9-mh-tune-s*, so a
# tuning seed can never be handed to pg3_next_shard_index against the
# PRODUCTION base, where it would be off-grid and refused.
readonly TUNE_LABEL=9x9-mh-tune

SHARDS=8
SHARD_SIZE=1000
LEVELS="2 4 8"
OUT_ROOT=""
STRIDE=$PG3_STRIDE_DEFAULT
DRY_RUN=0

usage() {
  cat <<'EOF'
usage: bash pool/tune_shards.sh --out-root <path>

optional:
  --shards       shards per level, default 8
  --shard-size   candidates per shard, default 1000
  --levels       concurrency levels, default "2 4 8"
  --seed-stride  default 10000000
  --dry-run      print the plan and the seed assignment, execute nothing

Packs land in <out-root>/packs/ alongside production inventory: these keepers
are real puzzles and nothing graded is ever discarded. Only the SEEDS are
separated, via PG3_ARM_BASE_TUNING.
EOF
}

die() {
  printf '\n  REFUSED: %s\n\n' "$*" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --shards)      SHARDS=${2:-}; shift 2 ;;
    --shard-size)  SHARD_SIZE=${2:-}; shift 2 ;;
    --levels)      LEVELS=${2:-}; shift 2 ;;
    --seed-stride) STRIDE=${2:-}; shift 2 ;;
    --out-root)    OUT_ROOT=${2:-}; shift 2 ;;
    --dry-run)     DRY_RUN=1; shift ;;
    -h|--help)     usage; exit 0 ;;
    *)             usage >&2; die "unknown option \"$1\"" ;;
  esac
done

[ -n "$OUT_ROOT" ] || { usage >&2; die "--out-root is required"; }

case "$OUT_ROOT" in
  /*) ;;
  *)  OUT_ROOT="$PWD/$OUT_ROOT" ;;
esac

RUNS_DIR="$OUT_ROOT/runs"
TUNE_DIR="$OUT_ROOT/tune"
REPORT="$TUNE_DIR/report.txt"

say() { printf '%s\n' "$*"; }

# The same preflight the production run gets. A tuning run that violated
# invariant S would poison the pool exactly as a production one would.
pg3_assert_stride_safe "$SHARD_SIZE" "$STRIDE" \
  || die "invariant S: --shard-size $SHARD_SIZE is too large for stride $STRIDE"
pg3_assert_arms_disjoint "$STRIDE" \
  "$PG3_ARM_BASE_9X9_MH" "$PG3_ARM_BASE_9X9_EASY" "$PG3_ARM_BASE_6X6_ALL" \
  "$PG3_ARM_BASE_TUNING" \
  || die "invariant S: the arm bases are not disjoint at stride $STRIDE"

# shellcheck disable=SC2206  # word splitting is the point: levels is a list
LEVEL_ARRAY=($LEVELS)

say "══ PG3 SHARD-COUNT RUN — throughput vs --concurrency ══════"
say "[tune] arm          $TUNE_ARM   (label $TUNE_LABEL)"
say "[tune] fixed work   $SHARDS shards x $SHARD_SIZE candidates = $(( SHARDS * SHARD_SIZE )) per level"
say "[tune] levels       $LEVELS"
say "[tune] armBase      $PG3_ARM_BASE_TUNING  (tuning epoch; production arms untouched)"
say "[tune] out root     $OUT_ROOT"
if [ "$DRY_RUN" -eq 1 ]; then
  say "[tune] ⚠️ DRY RUN — nothing is executed and nothing is written."
fi
say ""

if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p "$RUNS_DIR" "$TUNE_DIR" "$OUT_ROOT/packs"
fi

K=$(pg3_next_shard_index "$PG3_ARM_BASE_TUNING" "$STRIDE" "$RUNS_DIR" "$TUNE_LABEL") \
  || die "could not determine the next tuning shard index"
say "[tune] resuming at k = $K"
say ""

# ── the seed plan, printed BEFORE anything runs ────────────────────────────
#
# Printed so the "24 distinct shards" claim is inspectable rather than trusted:
# every seed below is different, and the levels do not share one.
say "── seed plan (k advances ACROSS levels — no level replays another's seeds)"
PLAN_K=$K
for LEVEL in "${LEVEL_ARRAY[@]}"; do
  FIRST=$(pg3_gen_seed "$PG3_ARM_BASE_TUNING" "$PLAN_K" "$STRIDE")
  LAST=$(pg3_gen_seed "$PG3_ARM_BASE_TUNING" "$(( PLAN_K + SHARDS - 1 ))" "$STRIDE")
  say "[tune]   concurrency $LEVEL:  k=$PLAN_K..$(( PLAN_K + SHARDS - 1 ))   seeds $FIRST .. $LAST"
  PLAN_K=$(( PLAN_K + SHARDS ))
done
say "[tune]   $(( ${#LEVEL_ARRAY[@]} * SHARDS )) distinct shards in total."
say ""

if [ "$DRY_RUN" -eq 1 ]; then
  say "── one shard's command line"
  say "    \$ bash pool/run_shard.sh --arm $TUNE_ARM --run-label $TUNE_LABEL \\"
  say "        --shard-size $SHARD_SIZE --out-root $OUT_ROOT \\"
  say "        --gen-seed $(pg3_gen_seed "$PG3_ARM_BASE_TUNING" "$K" "$STRIDE")"
  say ""
  say "[tune] DRY RUN STOPS HERE — timing needs the real tools."
  say "════════════════════════════════════════════════════════════"
  exit 0
fi

# ── one level ──────────────────────────────────────────────────────────────
#
# Launches SHARDS shards in batches of LEVEL, times the WHOLE level, and
# records each shard's own wall so the P/E skew survives into the report.
#
# ⛔ RETURNS ITS RESULTS IN GLOBALS, AND IS CALLED AS A PLAIN COMMAND — NEVER IN
# `$( )`. That is the fix for the defect this function shipped with. It was
# called as `LEVEL_WALL=$(run_level "$LEVEL")`, which runs the body in a
# SUBSHELL, so every `K=$(( K + 1 ))` was discarded on return and each level
# re-drew the PREVIOUS level's seeds. The seed plan printed k=0..7 / 8..15 /
# 16..23 from a separate main-shell variable and was right; execution replayed
# k=0..7 three times. Levels 4 and 8 then hit the no-overwrite guard on all
# eight shards — which is the guard doing its job, and the only reason no
# duplicate content reached packs/.
#
# Two consequences, both deliberate:
#   - K advances in the MAIN shell, so execution matches the printed plan.
#   - the function writes NOTHING to stdout. Every diagnostic goes to stderr via
#     pg3_warn, matching run_pool.sh's tally_filtered, which had this right. If
#     a future edit wraps this call in `$( )` again, there is no stdout to
#     capture and therefore nothing to corrupt.
#
# Sets: LEVEL_WALL, LEVEL_WALL_LIST, LEVEL_FAILED, LEVEL_FAILED_DETAIL
run_level() {
  local level=$1
  local launched=0 t_level_start t_level_end
  local batch pids seeds n j st seed log t0 t1 w

  LEVEL_WALL=0
  LEVEL_WALL_LIST=""
  LEVEL_FAILED=0
  LEVEL_FAILED_DETAIL=""

  t_level_start=$(date +%s)

  while [ "$launched" -lt "$SHARDS" ]; do
    pids=()
    seeds=()
    n=0
    batch=$level
    if [ $(( SHARDS - launched )) -lt "$batch" ]; then
      batch=$(( SHARDS - launched ))
    fi

    while [ "$n" -lt "$batch" ]; do
      seed=$(pg3_gen_seed "$PG3_ARM_BASE_TUNING" "$K" "$STRIDE")
      K=$(( K + 1 ))   # advances AT LAUNCH, exactly as the production loop does
      log="$TUNE_DIR/c${level}-s${seed}.log"
      (
        t0=$(date +%s)
        st=0
        bash "$REPO_ROOT/pool/run_shard.sh" \
          --arm "$TUNE_ARM" \
          --run-label "$TUNE_LABEL" \
          --shard-size "$SHARD_SIZE" \
          --out-root "$OUT_ROOT" \
          --gen-seed "$seed" > "$log" 2>&1 || st=$?
        t1=$(date +%s)
        printf '%s\n' "$(( t1 - t0 ))" > "$log.wall"
        exit "$st"
      ) &
      pids[n]=$!
      seeds[n]=$seed
      n=$(( n + 1 ))
    done

    j=0
    while [ "$j" -lt "$n" ]; do
      st=0
      wait "${pids[$j]}" || st=$?
      log="$TUNE_DIR/c${level}-s${seeds[$j]}.log"

      if [ "$st" -ne 0 ]; then
        LEVEL_FAILED=$(( LEVEL_FAILED + 1 ))
        # ⚠️ Reported for WHAT IT IS. This line used to read "aborted (exit $st)
        # — seed spent, k moved on", and all three clauses were false for the
        # exit-2 case that actually fired.
        pg3_warn "[tune]   ⛔ genSeed ${seeds[$j]} — exit $st: $(pg3_shard_exit_label "$st")"
        pg3_warn "[tune]      log: $log"
        LEVEL_FAILED_DETAIL="${LEVEL_FAILED_DETAIL}    genSeed ${seeds[$j]}  exit $st  $(pg3_shard_exit_label "$st")
"
      fi

      # ⚠️ COLLECTED FROM THE SEEDS THIS LEVEL ACTUALLY LAUNCHED, never from a
      # `c<level>-s*.log.wall` glob. A glob also matches sidecars left by an
      # EARLIER run of the same level at different seeds — and since a failed
      # run is followed by a re-run at fresh k, that is the common case, not an
      # edge one. It would silently mix a dead run's zeros into this run's skew
      # statistics.
      if [ -f "$log.wall" ]; then
        w=$(cat "$log.wall")
        if pg3_is_integer "$w"; then
          LEVEL_WALL_LIST="${LEVEL_WALL_LIST}${w}
"
        fi
      fi

      j=$(( j + 1 ))
    done

    launched=$(( launched + batch ))
  done

  t_level_end=$(date +%s)
  LEVEL_WALL=$(( t_level_end - t_level_start ))
}

# ── run every level, then report ───────────────────────────────────────────

{
  printf 'PG3 shard-count run — throughput vs --concurrency\n'
  printf 'arm %s, %s shards x %s candidates per level, stride %s\n' \
    "$TUNE_ARM" "$SHARDS" "$SHARD_SIZE" "$STRIDE"
  printf 'measured %s\n\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
} > "$REPORT"

BASE_WALL=""
for LEVEL in "${LEVEL_ARRAY[@]}"; do
  say "── concurrency $LEVEL"

  # ⛔ CALLED AS A PLAIN COMMAND, NOT IN `$( )` — see run_level's header. This
  # single character of punctuation is the difference between k advancing and
  # every level replaying the first level's seeds.
  run_level "$LEVEL"

  # ⛔ ANY NON-ZERO SHARD IS A HARD FAILURE OF THE WHOLE TUNING RUN.
  #
  # This replaces a `|| LEVEL_WALL=1` fallback that fabricated a wall of one
  # second and then emitted a report row from it. The discipline is invariant
  # A's, one level up: a level in which a shard did not complete has NO valid
  # max(shard), so there is no number to report — and manufacturing one is
  # exactly what let a level of eight refusals print 8,000 candidates/second at
  # a 125x speedup. **Do not manufacture a value when the real one is
  # undefined.**
  #
  # It also stops this script masking a REAL future failure: an invariant-A
  # abort (exit 1) under concurrency — a genuine CP-SAT cap hit, say — would
  # otherwise be smoothed into a plausible-looking report row.
  if [ "$LEVEL_FAILED" -ne 0 ]; then
    {
      printf 'RUN ABORTED at concurrency %s — %s of %s shards did not complete.\n' \
        "$LEVEL" "$LEVEL_FAILED" "$SHARDS"
      printf '%s' "$LEVEL_FAILED_DETAIL"
      printf 'No throughput row is written for this level: with a shard missing\n'
      printf 'there is no valid max(shard), and a fabricated one is worse than none.\n\n'
    } >> "$REPORT"
    say ""
    say "$LEVEL_FAILED_DETAIL"
    die "concurrency $LEVEL: $LEVEL_FAILED of $SHARDS shards did not complete. No throughput number exists for this level, so none is reported. Partial report at $REPORT"
  fi

  # Defensive: the wall must be a real integer before it is compared or divided.
  pg3_is_integer "$LEVEL_WALL" \
    || die "concurrency $LEVEL: run_level produced a non-integer wall (\"$LEVEL_WALL\"). Refusing to compute a throughput from it."

  # A level too fast for a whole-second clock has no measurable throughput
  # either. Reported as unmeasurable rather than divided by a floor.
  if [ "$LEVEL_WALL" -le 0 ]; then
    die "concurrency $LEVEL completed in under one second, which the whole-second clock cannot measure. Raise --shard-size or --shards and re-run."
  fi

  # Per-shard walls for THIS level, sorted, so min / median / max show the skew.
  WALLS=$(printf '%s' "$LEVEL_WALL_LIST" | sort -n)
  WCOUNT=$(printf '%s\n' "$WALLS" | grep -c '^[0-9]' || true)
  if [ "$WCOUNT" -gt 0 ]; then
    WMIN=$(printf '%s\n' "$WALLS" | head -1)
    WMAX=$(printf '%s\n' "$WALLS" | tail -1)
    WMED=$(printf '%s\n' "$WALLS" | sed -n "$(( (WCOUNT + 1) / 2 ))p")
  else
    WMIN="?"; WMAX="?"; WMED="?"
  fi

  THROUGHPUT=$(( SHARDS * SHARD_SIZE / LEVEL_WALL ))
  if [ -z "$BASE_WALL" ]; then
    BASE_WALL=$LEVEL_WALL
    SPEEDUP="1.00 (baseline)"
  else
    SPEEDUP=$(awk -v a="$BASE_WALL" -v b="$LEVEL_WALL" 'BEGIN { printf "%.2f", a / b }')
  fi

  {
    printf 'concurrency %s\n' "$LEVEL"
    printf '  total wall        %s s\n' "$LEVEL_WALL"
    printf '  candidates/second %s\n' "$THROUGHPUT"
    printf '  speedup vs c=%s    %s\n' "${LEVEL_ARRAY[0]}" "$SPEEDUP"
    printf '  per-shard wall    min %s s / median %s s / max %s s   (n = %s)\n' \
      "$WMIN" "$WMED" "$WMAX" "$WCOUNT"
    printf '  ⚠️ a wave finishes when its SLOWEST shard does: max, not total/N.\n'
    printf '\n'
  } >> "$REPORT"

  say "[tune]   wall ${LEVEL_WALL}s   ${THROUGHPUT} cand/s   speedup ${SPEEDUP}"
  say "[tune]   per-shard wall: min ${WMIN}s / median ${WMED}s / max ${WMAX}s (n=${WCOUNT})"
  say ""
done

{
  printf 'CAVEATS\n'
  printf '  - Wall clock is measured in WHOLE SECONDS (bash 3.2 has no\n'
  printf '    sub-second clock), so a level lasting ~30 s carries ~3%%\n'
  printf '    granularity. Read a difference below that as noise.\n'
  printf '  - Each level drew DIFFERENT seeds, so the populations differ. Total\n'
  printf '    WORK is identical by construction (shards x shard-size), which is\n'
  printf '    what makes the levels comparable.\n'
  printf '  - The median of an even count is the lower-middle value.\n'
  printf '  - ⛔ The tuned --concurrency is RECORDED IN pool/README.md, never\n'
  printf '    baked into a script.\n'
} >> "$REPORT"

say "── report"
cat "$REPORT"
say "[tune] written to $REPORT"
say "[tune] ⛔ Transcribe the chosen --concurrency into pool/README.md by hand."
say "════════════════════════════════════════════════════════════"
