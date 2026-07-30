#!/usr/bin/env bash
#
# pool/run_pool.sh — one ARM of the PG3 pool build: waves of run_shard.sh,
# a tally between waves, and phase E once at the end.
#
#   bash pool/run_pool.sh --arm 9x9-mh --shard-size 5000 --concurrency 4 \
#        --out-root pool/out
#
# ⭐ THE ARM'S SHARD COUNT IS NOT FIXED IN ADVANCE. After each wave the loop
# asks the pool what it actually holds and launches another wave only while a
# wanted BUCKET is short, so a mis-sized projection costs one extra wave rather
# than a re-run. That is why the 6x6 Hard rate resting on n = 6 is survivable.
#
# ⛔ INVARIANT S — every shard's genSeed is armBase + k * STRIDE, computed HERE
# and nowhere else. ⛔ INVARIANT A — k advances AT LAUNCH, so an aborted
# shard's seed is spent and the next wave takes the next k. Together: every
# shard in the pool's history occupies a disjoint seed interval, used exactly
# once.
#
# ⚠️ TARGETS BASH 3.2 (the macOS system bash).
#
# Read alongside docs/PG3_HARNESS.md (§1, §4, §5) and pool/README.md.
# CLAUDE.md wins on any conflict.

set -Eeuo pipefail

REPO_ROOT=$(cd -- "$(dirname -- "$0")/.." && pwd)
# shellcheck source=pool/lib.sh
. "$REPO_ROOT/pool/lib.sh"

ARM=""
ARM_BASE=""
STRIDE=$PG3_STRIDE_DEFAULT
SHARD_SIZE=""
CONCURRENCY=""
BUCKET_TARGET=$PG3_BUCKET_TARGET_DEFAULT
MAX_WAVES=0
OUT_ROOT=""
RUN_LABEL=""
DIG_NODE_BUDGET=""
EMISSION_CAP=""
CPSAT_TIME_LIMIT=$PG3_CPSAT_TIME_LIMIT_DEFAULT
FINALIZE=0
MANIFEST_REVISION=1
FORCE=0
DRY_RUN=0
SIMULATE_FAIL=""

usage() {
  cat <<'EOF'
usage: bash pool/run_pool.sh --arm <9x9-mh|9x9-easy|6x6-all>
         --shard-size <int> --concurrency <int> --out-root <path>

required:
  --arm                which arm to build
  --shard-size         candidates per shard. Bounded by phase B's PEAK MEMORY
                       times --concurrency, NOT by cores — a different bound
                       from --concurrency, and conflating them is how a run
                       that sizes fine on paper thrashes.
  --concurrency        shards running at once. Bounded by cores; CP-SAT is
                       single-threaded, so this is the ONLY parallelism.
                       Tuned by pool/tune_shards.sh; recorded in
                       pool/README.md, never baked in.
  --out-root           shards in <root>/runs/, packs in <root>/packs/,
                       logs in <root>/logs/, manifest at <root>/manifest.json

optional:
  --arm-base-seed      default: the arm's reserved base
  --seed-stride        default 10000000 (invariant S; the VALUE is tunable)
  --bucket-target      per-BUCKET target, default 4000. SIX buckets
                       (gridSize, tier), never six tiers.
  --max-waves          0 = unbounded (the other three stop conditions apply)
  --run-label          shard directory prefix, default = --arm
  --dig-node-budget    REQUIRED for 9x9-easy, no default (PG2)
  --emission-cap       forwarded to phase D
  --cpsat-time-limit   forwarded to phase B, default 60
  --finalize           run phase E once after the loop converges
  --manifest-revision  phase E manifestRevision, default 1
  --force              forwarded to each shard's no-overwrite guard
  --dry-run            print the preflight and the wave-1 plan, execute nothing
  --simulate-fail      A|B|C|D, forwarded. Requires --dry-run.
EOF
}

die() {
  printf '\n  REFUSED: %s\n\n' "$*" >&2
  exit 2
}

while [ $# -gt 0 ]; do
  case "$1" in
    --arm)               ARM=${2:-}; shift 2 ;;
    --arm-base-seed)     ARM_BASE=${2:-}; shift 2 ;;
    --seed-stride)       STRIDE=${2:-}; shift 2 ;;
    --shard-size)        SHARD_SIZE=${2:-}; shift 2 ;;
    --concurrency)       CONCURRENCY=${2:-}; shift 2 ;;
    --bucket-target)     BUCKET_TARGET=${2:-}; shift 2 ;;
    --max-waves)         MAX_WAVES=${2:-}; shift 2 ;;
    --out-root)          OUT_ROOT=${2:-}; shift 2 ;;
    --run-label)         RUN_LABEL=${2:-}; shift 2 ;;
    --dig-node-budget)   DIG_NODE_BUDGET=${2:-}; shift 2 ;;
    --emission-cap)      EMISSION_CAP=${2:-}; shift 2 ;;
    --cpsat-time-limit)  CPSAT_TIME_LIMIT=${2:-}; shift 2 ;;
    --finalize)          FINALIZE=1; shift ;;
    --manifest-revision) MANIFEST_REVISION=${2:-}; shift 2 ;;
    --force)             FORCE=1; shift ;;
    --dry-run)           DRY_RUN=1; shift ;;
    --simulate-fail)     SIMULATE_FAIL=${2:-}; shift 2 ;;
    -h|--help)           usage; exit 0 ;;
    *)                   usage >&2; die "unknown option \"$1\"" ;;
  esac
done

[ -n "$ARM" ]         || { usage >&2; die "--arm is required"; }
[ -n "$SHARD_SIZE" ]  || { usage >&2; die "--shard-size is required"; }
[ -n "$CONCURRENCY" ] || { usage >&2; die "--concurrency is required"; }
[ -n "$OUT_ROOT" ]    || { usage >&2; die "--out-root is required"; }

pg3_arm_grid_size "$ARM" >/dev/null || die "unknown arm \"$ARM\""
[ -n "$RUN_LABEL" ] || RUN_LABEL=$ARM
[ -n "$ARM_BASE" ]  || ARM_BASE=$(pg3_arm_default_base "$ARM")

[ "$CONCURRENCY" -ge 1 ] || die "--concurrency must be at least 1"

if [ -n "$SIMULATE_FAIL" ] && [ "$DRY_RUN" -eq 0 ]; then
  die "--simulate-fail requires --dry-run"
fi

# Same reason as run_shard.sh: the phases run in three different working
# directories, so a relative root would scatter the pool across them.
case "$OUT_ROOT" in
  /*) ;;
  *)  OUT_ROOT="$PWD/$OUT_ROOT" ;;
esac

RUNS_DIR="$OUT_ROOT/runs"
LOGS_DIR="$OUT_ROOT/logs"

ARM_GRID=$(pg3_arm_grid "$ARM")
ARM_TIERS=$(pg3_arm_tiers "$ARM")
# shellcheck disable=SC2206  # word splitting is the point: tiers is a list
ARM_TIER_ARRAY=($ARM_TIERS)
ARM_TIER_COUNT=${#ARM_TIER_ARRAY[@]}

say() { printf '%s\n' "$*"; }

# ── PREFLIGHT — both invariant-S guards, BEFORE anything launches ───────────
#
# Checked here rather than trusted, because both failures are silent: an
# oversized shard overlaps its successor's interval, and an arm reaching past
# its neighbour's base collides with a different arm entirely. Neither throws;
# both produce duplicate content that every downstream count reports healthy.

say "══ PG3 POOL — ARM $ARM ════════════════════════════════════"
say "[pool] preflight"

pg3_assert_stride_safe "$SHARD_SIZE" "$STRIDE" \
  || die "invariant S: --shard-size $SHARD_SIZE is too large for stride $STRIDE"

pg3_assert_arms_disjoint "$STRIDE" \
  "$PG3_ARM_BASE_9X9_MH" "$PG3_ARM_BASE_9X9_EASY" "$PG3_ARM_BASE_6X6_ALL" \
  "$PG3_ARM_BASE_TUNING" \
  || die "invariant S: the arm bases are not disjoint at stride $STRIDE"

HEADROOM=$(pg3_stride_headroom "$SHARD_SIZE" "$STRIDE")
WORST=$(pg3_worst_interval "$SHARD_SIZE")

say "[pool]   stride            $STRIDE"
say "[pool]   worst interval    $WORST seeds per shard ($SHARD_SIZE x $PG3_ATTEMPTS_PER_TARGET attempts)"
say "[pool]   headroom          ${HEADROOM}x  ✓"
say "[pool]   arm bases         disjoint at up to $PG3_MAX_SHARDS_PER_ARM shards each  ✓"
say "[pool]   armBase           $ARM_BASE"
say "[pool]   buckets wanted    $ARM_GRID { $ARM_TIERS } at $BUCKET_TARGET each"
say "[pool]   concurrency       $CONCURRENCY   (CP-SAT is single-threaded; this is the only parallelism)"
say "[pool]   out root          $OUT_ROOT"
if [ "$DRY_RUN" -eq 1 ]; then
  say "[pool]   ⚠️ DRY RUN — nothing is executed and nothing is written."
fi
say ""

if pg3_arm_is_dig "$ARM"; then
  [ -n "$DIG_NODE_BUDGET" ] \
    || die "--dig-node-budget is REQUIRED for the $ARM arm and has no default (PG2)"
fi

if [ "$DRY_RUN" -eq 0 ]; then
  mkdir -p "$RUNS_DIR" "$LOGS_DIR" "$OUT_ROOT/packs"
fi

# ── ORPHAN SWEEP ───────────────────────────────────────────────────────────
#
# A directory with neither marker is a shard that was killed or crashed. ⭐ ITS
# SEED IS ALREADY RETIRED — pg3_next_shard_index counts the DIRECTORY, not the
# marker — so this stamp changes nothing about correctness. It exists so the
# directory is diagnosable, and so an operator does not read a markerless
# directory as work still in flight.
sweep_orphans() {
  local dir found=0
  for dir in "$RUNS_DIR/$RUN_LABEL"-s*; do
    [ -d "$dir" ] || continue
    [ -e "$dir/DONE" ] && continue
    [ -e "$dir/ABORTED" ] && continue
    found=$(( found + 1 ))
    say "[pool] orphan: ${dir##*/} — no terminal marker; stamping ABORTED"
    if [ "$DRY_RUN" -eq 0 ]; then
      {
        printf 'failedPhase    unknown\n'
        printf 'reason         no terminal marker — killed or crashed\n'
        printf 'sweptAt        %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
        printf 'note           the seed was ALREADY retired by this directory existing\n'
      } > "$dir/ABORTED"
    fi
  done
  if [ "$found" -gt 0 ]; then
    say "[pool] $found orphan(s) swept. Their seeds stay spent; k does not regress."
    say ""
  fi
}

sweep_orphans

# ── THE TALLY ──────────────────────────────────────────────────────────────
#
# ⛔ RUN ONLY BETWEEN WAVES, AFTER `wait` HAS REAPED EVERY SHARD. THIS IS A
# CORRECTNESS REQUIREMENT, NOT SCHEDULING TASTE. pg3_manifest's loadPacks
# parses every file in packs/, and phase D writes a pack with a single
# writeAsStringSync — so a tally overlapping a running shard can read a
# half-written pack, fail to parse it, and exit 1 in the middle of an otherwise
# healthy multi-hour run.
#
# ⛔ AND IT ASSERTS THE FILTERED LINE COUNT BEFORE THE CALLER TRUSTS THE
# SHORTFALL. pg3_tally_shortfall reads EMPTY INPUT AS "nothing is short", so a
# filter that silently matched nothing would stop the loop with a bucket at
# zero — §5's absent-bucket defect, one level up: nothing throws, every count
# printed agrees, and the arm ships empty.
tally_filtered() {
  local raw filtered count
  raw=$( cd "$REPO_ROOT/engine" \
         && dart run --enable-asserts tool/pg3_manifest.dart --root "$OUT_ROOT" --tally ) \
    || { pg3_warn "phase E --tally failed"; return 1; }

  filtered=$(printf '%s\n' "$raw" | pg3_filter_tally "$ARM_GRID" "$ARM_TIERS")

  if [ -z "$filtered" ]; then
    count=0
  else
    count=$(printf '%s\n' "$filtered" | wc -l | tr -d ' ')
  fi

  if [ "$count" -ne "$ARM_TIER_COUNT" ]; then
    pg3_warn "TALLY FILTER MISMATCH: expected $ARM_TIER_COUNT bucket line(s) for"
    pg3_warn "  $ARM_GRID { $ARM_TIERS }, got $count. Refusing to read a shortfall"
    pg3_warn "  from a filter that did not match — an empty filter reads as"
    pg3_warn "  \"nothing is short\" and would stop the loop with a bucket at zero."
    pg3_warn "  Raw tally was:"
    printf '%s\n' "$raw" | sed 's/^/    /' >&2
    return 1
  fi

  printf '%s\n' "$filtered"
}

report_buckets() {
  local t c mark
  while read -r t c; do
    [ -n "$t" ] || continue
    if [ "$c" -ge "$BUCKET_TARGET" ]; then mark="✓"; else mark="short"; fi
    printf '[pool]   %-8s %8s / %-8s %s\n' "$t" "$c" "$BUCKET_TARGET" "$mark"
  done
}

# ── shard arguments shared by every launch ─────────────────────────────────

SHARD_ARGS=(--arm "$ARM"
            --shard-size "$SHARD_SIZE"
            --out-root "$OUT_ROOT"
            --run-label "$RUN_LABEL"
            --cpsat-time-limit "$CPSAT_TIME_LIMIT")
if [ -n "$DIG_NODE_BUDGET" ]; then
  SHARD_ARGS=("${SHARD_ARGS[@]}" --dig-node-budget "$DIG_NODE_BUDGET")
fi
if [ -n "$EMISSION_CAP" ]; then
  SHARD_ARGS=("${SHARD_ARGS[@]}" --emission-cap "$EMISSION_CAP")
fi
if [ "$FORCE" -eq 1 ]; then
  SHARD_ARGS=("${SHARD_ARGS[@]}" --force)
fi
if [ "$DRY_RUN" -eq 1 ]; then
  SHARD_ARGS=("${SHARD_ARGS[@]}" --dry-run)
fi
if [ -n "$SIMULATE_FAIL" ]; then
  SHARD_ARGS=("${SHARD_ARGS[@]}" --simulate-fail "$SIMULATE_FAIL")
fi

# ⭐ k IS READ OFF THE DIRECTORIES, NOT FROM A COUNTER FILE. Every shard that
# has ever existed — DONE, ABORTED or orphan — moves it forward, which is what
# makes retirement survive a kill, a reboot and a resume days later.
K=$(pg3_next_shard_index "$ARM_BASE" "$STRIDE" "$RUNS_DIR" "$RUN_LABEL") \
  || die "could not determine the next shard index"
say "[pool] resuming at k = $K"
say ""

# ── DRY RUN — the wave-1 plan, then stop ───────────────────────────────────
#
# The loop past wave 1 cannot be simulated: its control flow is driven by the
# tally, which needs the real tools and a real pool. Said plainly rather than
# faked.
if [ "$DRY_RUN" -eq 1 ]; then
  say "── wave 1 plan (k advances AT LAUNCH, before any shard runs)"
  i=0
  while [ "$i" -lt "$CONCURRENCY" ]; do
    seed=$(pg3_gen_seed "$ARM_BASE" "$(( K + i ))" "$STRIDE")
    say "[pool]   k=$(( K + i ))  genSeed=$seed  ->  runs/${RUN_LABEL}-s${seed}"
    i=$(( i + 1 ))
  done
  say ""
  say "[pool]   $(pg3_gen_seed "$ARM_BASE" "$K" "$STRIDE") .. $(pg3_gen_seed "$ARM_BASE" "$(( K + CONCURRENCY - 1 ))" "$STRIDE")"
  say "[pool]   consecutive origins are $STRIDE apart; a shard consumes at most $WORST."
  say ""
  say "── one shard's command line"
  say "    \$ bash pool/run_shard.sh ${SHARD_ARGS[*]} --gen-seed $(pg3_gen_seed "$ARM_BASE" "$K" "$STRIDE")"
  say ""
  say "[pool] DRY RUN STOPS HERE. Waves past the first are driven by the tally,"
  say "[pool] which needs the real tools and a real pool — it is not simulated."
  say "════════════════════════════════════════════════════════════"
  exit 0
fi

# ── THE WAVE LOOP ──────────────────────────────────────────────────────────
#
# FOUR NAMED STOP CONDITIONS, each reported by name so an unattended run's tail
# says why it ended rather than merely that it did.

WAVE=0
STOP_REASON=""

while :; do
  BEFORE=$(tally_filtered) || die "tally failed; refusing to launch a wave blind"
  BEFORE_SHORT=$(printf '%s\n' "$BEFORE" | pg3_tally_shortfall "$BUCKET_TARGET")

  if [ "$BEFORE_SHORT" -eq 0 ]; then
    STOP_REASON="STOP 1 — every wanted bucket has reached target"
    break
  fi

  if [ "$MAX_WAVES" -gt 0 ] && [ "$WAVE" -ge "$MAX_WAVES" ]; then
    STOP_REASON="STOP 2 — --max-waves $MAX_WAVES reached with $BEFORE_SHORT record(s) still wanted"
    break
  fi

  WAVE=$(( WAVE + 1 ))
  say "── wave $WAVE   ($BEFORE_SHORT record(s) still wanted)"
  printf '%s\n' "$BEFORE" | report_buckets

  # ── launch ───────────────────────────────────────────────────────────────
  #
  # ⭐ k ADVANCES AT LAUNCH, NOT ON SUCCESS. That single placement IS seed
  # retirement: a shard that aborts has already consumed its k, so the next
  # wave takes the next one and no interval is ever drawn from twice. Moving
  # this increment into the success path would re-issue a spent seed and
  # redraw an identical population under a second pack id.
  PIDS=()
  SEEDS=()
  N=0
  while [ "$N" -lt "$CONCURRENCY" ]; do
    if [ "$K" -ge "$PG3_MAX_SHARDS_PER_ARM" ]; then
      say "[pool] ⛔ shard cap $PG3_MAX_SHARDS_PER_ARM reached for this arm — launching no more."
      break
    fi
    SEED=$(pg3_gen_seed "$ARM_BASE" "$K" "$STRIDE")
    K=$(( K + 1 ))

    LOG="$LOGS_DIR/wave${WAVE}-s${SEED}.log"
    bash "$REPO_ROOT/pool/run_shard.sh" "${SHARD_ARGS[@]}" --gen-seed "$SEED" \
      > "$LOG" 2>&1 &
    PIDS[N]=$!
    SEEDS[N]=$SEED
    say "[pool]   launched genSeed $SEED  (pid ${PIDS[$N]})"
    N=$(( N + 1 ))
  done

  if [ "$N" -eq 0 ]; then
    STOP_REASON="STOP — no shard could be launched (arm shard cap reached)"
    break
  fi

  # ── reap the WHOLE wave before touching the tally ────────────────────────
  #
  # A shard that aborts does NOT kill its siblings: its seed is spent, k has
  # already moved past it, and the rest of the wave is perfectly good work.
  OK=0
  ABORTED=0
  J=0
  while [ "$J" -lt "$N" ]; do
    ST=0
    wait "${PIDS[$J]}" || ST=$?
    if [ "$ST" -eq 0 ]; then
      OK=$(( OK + 1 ))
    else
      ABORTED=$(( ABORTED + 1 ))
      say "[pool]   ⛔ genSeed ${SEEDS[$J]} ABORTED (exit $ST) — seed spent, see"
      say "[pool]      $LOGS_DIR/wave${WAVE}-s${SEEDS[$J]}.log"
    fi
    J=$(( J + 1 ))
  done
  say "[pool] wave $WAVE reaped: $OK ok, $ABORTED aborted"

  if [ "$ABORTED" -eq "$N" ]; then
    STOP_REASON="STOP 4 — every shard in wave $WAVE aborted; something is wrong beyond one bad seed"
    break
  fi

  AFTER=$(tally_filtered) || die "tally failed after wave $WAVE"
  AFTER_SHORT=$(printf '%s\n' "$AFTER" | pg3_tally_shortfall "$BUCKET_TARGET")
  printf '%s\n' "$AFTER" | report_buckets
  say ""

  if [ "$AFTER_SHORT" -eq 0 ]; then
    STOP_REASON="STOP 1 — every wanted bucket has reached target"
    break
  fi

  # ⚠️ ZERO PROGRESS IS A STOP, NOT A REASON TO KEEP GOING. A wave that adds
  # nothing to a still-short bucket will keep adding nothing, and an unattended
  # loop would burn a night proving it.
  if [ "$AFTER_SHORT" -ge "$BEFORE_SHORT" ]; then
    STOP_REASON="STOP 3 — wave $WAVE added nothing to a short bucket (shortfall $BEFORE_SHORT -> $AFTER_SHORT)"
    break
  fi
done

say "════════════════════════════════════════════════════════════"
say "[pool] $STOP_REASON"
say "[pool] waves run: $WAVE   next k: $K"
say ""

# ── PHASE E — once, at pool level ──────────────────────────────────────────
#
# ⛔ NO ESCAPE FLAG IS EVER PASSED TO ITS SHORT-BUCKET ABORT. A manifest
# listing a three-quarters-full bucket ships, and every count it prints agrees
# — the partial-pack failure one level up. If a bucket is short, the answer is
# more waves, not a softer bar. (--force exists only for the EXISTING-MANIFEST
# guard and is deliberately not wired to this call.)
if [ "$FINALIZE" -eq 1 ]; then
  say "── phase E — manifest (pool level, once)"
  say "    \$ (cd engine && dart run --enable-asserts tool/pg3_manifest.dart \\"
  say "         --root $OUT_ROOT --target $BUCKET_TARGET --revision $MANIFEST_REVISION)"
  ( cd "$REPO_ROOT/engine" \
    && dart run --enable-asserts tool/pg3_manifest.dart \
         --root "$OUT_ROOT" \
         --target "$BUCKET_TARGET" \
         --revision "$MANIFEST_REVISION" )
else
  say "[pool] --finalize not passed: no manifest was written."
  say "[pool] Run every arm first — phase E decides the WHOLE pool and aborts"
  say "[pool] while any in-scope bucket is short, including the arms not built yet."
fi

say "════════════════════════════════════════════════════════════"
