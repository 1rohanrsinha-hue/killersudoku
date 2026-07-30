# shellcheck shell=bash
# shellcheck disable=SC2034  # constants are consumed by the sourcing scripts
#
# pool/lib.sh — pure helpers for the PG3 offline pool build.
#
# Sourced by run_shard.sh, run_pool.sh and tune_shards.sh. Not executable on
# its own — hence the `shell=bash` directive rather than a shebang, which would
# advertise a file that is never run directly.
#
# The SC2034 suppression is file-scoped on purpose: every constant below is
# defined here precisely SO THAT the sourcing scripts read it, so "appears
# unused" is true of this file and false of the harness. pool/lib_test.sh pins
# the values, which is the check that actually matters.
#
# ⛔ NOTHING HERE HAS A SIDE EFFECT. No function in this file creates, writes
# or deletes a file, and none invokes dart, python or a phase tool. That is
# deliberate rather than tidy: the orchestration AROUND these helpers cannot be
# unit-tested — there is no dart test suite for shell — so everything that CAN
# be tested is pushed down here, where pool/lib_test.sh reaches it. A helper
# that grew a side effect would leave the test asserting something the real run
# no longer does.
#
# ⚠️ TARGETS BASH 3.2 (the macOS system bash), not bash 5. No associative
# arrays, no mapfile, no EPOCHREALTIME, no ${var,,}. Regexes are built into a
# variable and matched unquoted, because bash 3.2 treats a QUOTED fragment
# inside =~ as a literal string rather than as a pattern.
#
# Read alongside docs/PG3_HARNESS.md (§1 the two invariants, §4 the driver) and
# pool/README.md. CLAUDE.md wins on any conflict.

if [ -n "${PG3_LIB_SOURCED:-}" ]; then
  return 0
fi
PG3_LIB_SOURCED=1

# ── constants, each traceable to the source that fixes it ────────────────────

# INVARIANT S. Strictly greater than the maximum gridIndex any single shard can
# consume. The VALUE is tunable (PG3_HARNESS lists it REVISABLE); whether seeds
# are strided is not.
readonly PG3_STRIDE_DEFAULT=10000000

# kDefaultAttemptsPerTarget in BOTH engine/tool/hard_yield_draw.dart and
# engine/tool/givens_sweep_draw.dart. A shard's --max-attempts defaults to
# target * this, and --max-attempts — NOT the target — is what bounds the seed
# interval the shard consumes. Read off the tools, not assumed.
readonly PG3_ATTEMPTS_PER_TARGET=40

# Runaway backstop AND the arm-disjointness bound: an arm may never reach past
# armBase + PG3_MAX_SHARDS_PER_ARM * STRIDE. At 10,000 shards x 5,000
# candidates that is 50,000,000 candidates per arm, ~150x the largest arm the
# pool needs (6x6-all, ~333,000), so it can only be hit by a loop that is
# broken.
readonly PG3_MAX_SHARDS_PER_ARM=10000

# kPerBucketTarget in engine/tool/pg3_manifest.dart. The pool is SIX BUCKETS at
# this number — (gridSize, tier) — never six tiers.
readonly PG3_BUCKET_TARGET_DEFAULT=4000

# The shipped 9x9 Easy given count, MEASURED not picked: 98.6% Easy at ~1.0
# phase-B rows per keeper (spike/results/givens_sweep.md, the N=12 column).
#
# ⛔ 9x9 ONLY. 6x6 Easy ships GIVENS-FREE — measured, and the branch is closed
# by measurement rather than deferred (spike/results/six_by_six_easy.md). And
# ⛔ MEDIUM AND HARD GET NO GIVENS AT EITHER SIZE: they are buildable
# givens-free via the Easy-profile draw. Do not read this number as a
# both-sizes or an all-tiers one.
readonly PG3_EASY_GIVENS=12

# Phase B's per-call wall-clock ceiling, in seconds. 60 is run_hard_yield.py's
# own default and the value every run to date used — the Hard-yield run, the
# givens sweep and the 6x6 confirm — across which cap hits stand at 0 in
# 12,500+ adjudications.
readonly PG3_CPSAT_TIME_LIMIT_DEFAULT=60

# INVARIANT S's distinct armBase per arm. The 9x9 Medium/Hard arm and the 9x9
# Easy arm both draw the Easy profile at 9x9, so a shared base would have the
# dig arm digging the very grids the givens-free arm already shipped.
#
# Spacing is 1e12 against a per-arm reach of 1e11 (10,000 x 1e7), i.e. 10x
# margin on the strict bound — see pg3_assert_arms_disjoint.
#
# ⚠️ 4e12, 5e12 and 6e12 are RESERVED for the first server top-up epoch. A
# top-up takes a fresh base rather than continuing an arm's k, so top-up seeds
# are disjoint from the v1 run's by construction and not merely by bookkeeping.
readonly PG3_ARM_BASE_9X9_MH=1000000000000
readonly PG3_ARM_BASE_9X9_EASY=2000000000000
readonly PG3_ARM_BASE_6X6_ALL=3000000000000
readonly PG3_ARM_BASE_TUNING=9000000000000

# ── diagnostics ─────────────────────────────────────────────────────────────

# Every failure in this file RETURNS non-zero and never exits, so lib_test.sh
# can assert a refusal without the test runner dying with it.
pg3_warn() {
  printf '%s\n' "$*" >&2
}

# ── invariant S — the seed arithmetic ───────────────────────────────────────

# genSeed(k) = armBase + k * STRIDE.
#
# ⚠️ A SHARD DOES NOT CONSUME A SEED. IT CONSUMES AN INTERVAL OF SEEDS. Both
# draw tools seed PER CANDIDATE — Random(genSeed + gridIndex) — and gridIndex
# increments once per solved grid built, INCLUDING grids whose partition the
# partitioner rejects. So this value is an interval ORIGIN, not a run label.
pg3_gen_seed() {
  local base=$1 k=$2 stride=$3
  printf '%s\n' "$(( base + k * stride ))"
}

# The interval a shard of this size can consume, worst case.
pg3_worst_interval() {
  local shard_size=$1
  printf '%s\n' "$(( shard_size * PG3_ATTEMPTS_PER_TARGET ))"
}

# How many times STRIDE exceeds that worst case. Reported in the run plan so
# the headroom is visible rather than trusted.
pg3_stride_headroom() {
  local shard_size=$1 stride=$2 worst
  worst=$(pg3_worst_interval "$shard_size")
  if [ "$worst" -le 0 ]; then
    pg3_warn "pg3_stride_headroom: shard size must be positive, got $shard_size"
    return 1
  fi
  printf '%s\n' "$(( stride / worst ))"
}

# ⛔ THE GUARD ON INVARIANT S. Refuses to launch when a shard could consume an
# interval reaching into its successor's. An operator raising --shard-size past
# stride/40 does not get "a small stride" — they get a pool of duplicates that
# every downstream count reports as healthy.
pg3_assert_stride_safe() {
  local shard_size=$1 stride=$2 worst
  worst=$(pg3_worst_interval "$shard_size")
  if [ "$worst" -ge "$stride" ]; then
    pg3_warn "INVARIANT S VIOLATED: shard size $shard_size x $PG3_ATTEMPTS_PER_TARGET attempts"
    pg3_warn "  = $worst seeds consumed per shard, against a stride of $stride."
    pg3_warn "  Shards would draw overlapping populations. Lower --shard-size"
    pg3_warn "  below $(( stride / PG3_ATTEMPTS_PER_TARGET )), or raise --seed-stride."
    return 1
  fi
  return 0
}

# ⛔ ARM DISJOINTNESS, as an executable check rather than as arithmetic in a
# comment. Bases must be strictly ascending, and each arm's WHOLE REACH —
# base + PG3_MAX_SHARDS_PER_ARM * stride — must fall STRICTLY BELOW the next
# base. Strict, not <=: a reach landing exactly on the next base would put one
# arm's last shard on another arm's first seed.
pg3_assert_arms_disjoint() {
  local stride=$1
  shift
  local prev="" base reach
  for base in "$@"; do
    if [ -n "$prev" ]; then
      if [ "$base" -le "$prev" ]; then
        pg3_warn "arm bases must be strictly ascending: $base follows $prev"
        return 1
      fi
      reach=$(( prev + PG3_MAX_SHARDS_PER_ARM * stride ))
      if [ "$reach" -ge "$base" ]; then
        pg3_warn "ARM OVERLAP: base $prev reaches $reach, which is not strictly"
        pg3_warn "  below the next base $base. Raise the spacing, or lower"
        pg3_warn "  PG3_MAX_SHARDS_PER_ARM ($PG3_MAX_SHARDS_PER_ARM)."
        return 1
      fi
    fi
    prev=$base
  done
  return 0
}

# ── invariant A — seed retirement, read off the directories ─────────────────

# The next shard index for an arm: max(k over every shard directory that has
# EVER existed) + 1, or 0 when none.
#
# ⭐ THE SHARD DIRECTORY'S EXISTENCE IS WHAT RETIRES THE SEED, and it is the
# only durable record of retirement anywhere. Nothing else on disk can serve:
#   - pool/out/packs/ records only SUCCESSFUL seeds, and an aborted shard
#     writes zero packs by construction. The seed that must not be re-issued is
#     exactly the one absent. It also under-records successes — a shard whose
#     keepers all stalled writes no pack and still exits 0.
#   - pool/out/manifest.json is a SELECTION, not an inventory (reserve packs
#     are deliberately unlisted), and does not exist until finalization.
#   - a counter file would be a second source of truth that can drift from the
#     directories, and would be left unwritten by a kill -9 — the same
#     reasoning that declined PG1's provenance sidecar (D4).
#
# ⚠️ THEREFORE: NEVER DELETE A SHARD DIRECTORY. Deleting one lets k REGRESS,
# and the next resume redraws an identical population under a second pack id.
# The DONE / ABORTED marker is for diagnosis and for the launch guard; it is
# NOT what makes retirement durable. An orphan directory with no marker at all
# — a kill -9 mid-run — still retires its seed correctly here.
pg3_next_shard_index() {
  local base=$1 stride=$2 runs_dir=$3 label=$4
  local best=-1 dir name seed delta k
  local digits='^[0-9]+$'

  if [ ! -d "$runs_dir" ]; then
    printf '0\n'
    return 0
  fi

  # No nullglob (bash 3.2 keeps it a global shopt): an unmatched pattern stays
  # literal and fails the -d test below, which is the same outcome.
  for dir in "$runs_dir/$label"-s*; do
    [ -d "$dir" ] || continue
    name=${dir##*/}
    seed=${name#"$label"-s}
    if ! [[ $seed =~ $digits ]]; then
      pg3_warn "unparseable shard directory: $dir"
      return 1
    fi
    delta=$(( seed - base ))
    if [ "$delta" -lt 0 ] || [ $(( delta % stride )) -ne 0 ]; then
      pg3_warn "OFF-GRID shard directory: $dir"
      pg3_warn "  seed $seed is not armBase $base + k x $stride, so its seed"
      pg3_warn "  interval is unaccounted for and k cannot be trusted. Resolve"
      pg3_warn "  by hand — do not delete it, that is the retirement record."
      return 1
    fi
    k=$(( delta / stride ))
    if [ "$k" -gt "$best" ]; then
      best=$k
    fi
  done

  printf '%s\n' "$(( best + 1 ))"
}

# ── the arms ────────────────────────────────────────────────────────────────

pg3_arm_grid_size() {
  case "$1" in
    9x9-mh|9x9-easy) printf '9\n' ;;
    6x6-all)         printf '6\n' ;;
    *) pg3_warn "unknown arm \"$1\""; return 1 ;;
  esac
}

# Matches _bucketLabel's output in pg3_manifest.dart, which is what --tally
# prints and therefore what pg3_filter_tally compares against.
pg3_arm_grid() {
  local size
  size=$(pg3_arm_grid_size "$1") || return 1
  printf '%sx%s\n' "$size" "$size"
}

# The buckets this arm is drawn to fill. Wrong-tier keepers are still packed —
# offline they are INVENTORY, not waste — they simply do not gate the arm's
# wave loop.
pg3_arm_tiers() {
  case "$1" in
    9x9-mh)   printf 'medium hard\n' ;;
    9x9-easy) printf 'easy\n' ;;
    6x6-all)  printf 'easy medium hard\n' ;;
    *) pg3_warn "unknown arm \"$1\""; return 1 ;;
  esac
}

# ⛔ THE ONE RULE: dig iff gridSize == 9 && arm == easy. Everything else draws
# givens-free.
#
# Stated STRUCTURALLY rather than as a list of arm names, so a future 6x6
# easy-only arm cannot inherit the dig by being NAMED "easy" — 6x6 Easy ships
# givens-free, measured (spike/results/six_by_six_easy.md), and the name is not
# what decides.
pg3_arm_is_dig() {
  local size tiers
  size=$(pg3_arm_grid_size "$1") || return 1
  tiers=$(pg3_arm_tiers "$1") || return 1
  [ "$size" = "9" ] && [ "$tiers" = "easy" ]
}

pg3_arm_default_base() {
  case "$1" in
    9x9-mh)   printf '%s\n' "$PG3_ARM_BASE_9X9_MH" ;;
    9x9-easy) printf '%s\n' "$PG3_ARM_BASE_9X9_EASY" ;;
    6x6-all)  printf '%s\n' "$PG3_ARM_BASE_6X6_ALL" ;;
    *) pg3_warn "unknown arm \"$1\""; return 1 ;;
  esac
}

# ── the wave loop's tally arithmetic ────────────────────────────────────────

# Reads "<grid> <tier> <count>" on stdin, echoes "<tier> <count>" for one
# geometry only.
#
# ⚠️ THREE FIELDS, NOT TWO, AND THE FILTER IS WHY. The pool is six buckets, so
# a tier alone does not name one: an orchestrator summing "hard" across both
# geometries would stop the 6x6-all arm on inventory the 9x9-mh arm produced.
# Each arm draws ONE geometry, so filtering by it before comparing to target is
# what makes the loop correct.
pg3_filter_tally() {
  local want_grid=$1
  local want_tiers=" $2 "
  local g t c
  while read -r g t c; do
    [ -n "$g" ] || continue
    [ "$g" = "$want_grid" ] || continue
    case "$want_tiers" in
      *" $t "*) printf '%s %s\n' "$t" "$c" ;;
    esac
  done
}

# Reads "<tier> <count>" on stdin, echoes how many records are still needed
# across the buckets shown.
#
# ⚠️ EMPTY INPUT ECHOES 0, WHICH READS AS "nothing is short". That is why the
# caller asserts the filtered line count against the arm's tier count BEFORE
# calling this — a filter that silently matched nothing would otherwise stop
# the loop with a bucket at zero, which is §5's absent-bucket defect one level
# up.
pg3_tally_shortfall() {
  local target=$1 t c short=0
  while read -r t c; do
    [ -n "$t" ] || continue
    if [ "$c" -lt "$target" ]; then
      short=$(( short + target - c ))
    fi
  done
  printf '%s\n' "$short"
}

# ── numeric and exit-code discipline ────────────────────────────────────────

# Is the whole string a non-negative decimal integer?
#
# ⚠️ THIS EXISTS BECAUSE A NON-INTEGER REACHING `[ -gt ]` IS A DEMONSTRATED
# DEFECT HERE, not a hypothetical. tune_shards.sh once captured a function that
# wrote diagnostics to stdout, so a nine-line string reached a numeric test; the
# test errored, a `|| fallback` manufactured a wall of 1 second, and the report
# row read 8,000 candidates/second at a 125x speedup — for a level in which
# every shard had refused to launch. Validate before comparing, and FAIL rather
# than substitute.
pg3_is_integer() {
  local re='^[0-9]+$'
  [[ ${1:-} =~ $re ]]
}

# What a `run_shard.sh` exit code MEANS.
#
# ⛔ THE DISTINCTION IS LOAD-BEARING AND WAS GOT WRONG ONCE. Exit 2 is
# run_shard.sh's `die` — the no-overwrite guard REFUSING TO LAUNCH, so the shard
# never ran and its seed was spent by an EARLIER run. Exit 1 is `abort` — a shard
# that DID run and failed a phase gate under invariant A, spending its seed here
# and now. Reporting a refusal as an abort claims this run consumed a seed it
# did not, and hides the fact that k failed to advance.
pg3_shard_exit_label() {
  case "${1:-}" in
    0) printf 'ok\n' ;;
    1) printf 'ABORTED (invariant A: the shard RAN and failed a phase gate — zero written, this seed is now spent)\n' ;;
    2) printf 'REFUSED (the no-overwrite guard would not launch into that directory — the seed was spent by an EARLIER run, and k did not advance)\n' ;;
    *) printf 'FAILED (unexpected exit)\n' ;;
  esac
}

# ── phase-output inspection (invariant A's checks) ──────────────────────────

# A finished phase file ends with {"kind":"trailer",...}. A file with no
# trailer is a PARTIAL run — killed, or stopped short.
pg3_is_trailer_line() {
  local file=$1 last
  local re='"kind"[[:space:]]*:[[:space:]]*"trailer"'
  [ -s "$file" ] || return 1
  last=$(tail -n 1 "$file") || return 1
  [[ $last =~ $re ]]
}

# Does the file's trailer carry key: value?
#
# ⚠️ SPACING-TOLERANT ON PURPOSE. Dart's jsonEncode writes "complete":true;
# Python's json.dumps writes "complete": true. Phase A is Dart and phase B is
# Python, so a literal grep for either form silently never matches the other —
# and a check that never matches is a check that never fires.
#
# ⚠️ AND IT CONFIRMS THE LINE IS A TRAILER FIRST. On a truncated file the last
# DATA row could contain the key in its payload and pass, which is the one case
# this guard exists to catch.
pg3_trailer_says() {
  local file=$1 key=$2 value=$3 last re
  pg3_is_trailer_line "$file" || return 1
  last=$(tail -n 1 "$file")
  re="\"$key\"[[:space:]]*:[[:space:]]*$value([,}[:space:]]|\$)"
  [[ $last =~ $re ]]
}

# How many phase-B rows hit the CP-SAT wall-clock cap.
#
# ⛔ THIS IS NOT REDUNDANT WITH PHASE B'S EXIT CODE, AND DELETING IT SILENTLY
# DISABLES INVARIANT A. Paraphrasing run_hard_yield.py's own header: verdict
# counts, timings and cap hits are only OBSERVED AND PRINTED, and its non-zero
# exits are the correctness gate and the start/end probe's verdict check. A cap
# hit is neither of those, so the process returns 0. A shard whose rows hit the
# cap therefore exits clean and writes CpSatAbandoned verdicts, which phase C
# then skips and phase D never sees — leaving a GAP in the index sequence that
# is durable, silent, and diagnosed 300 records away from its cause.
pg3_cap_hit_count() {
  local file=$1 n
  if [ ! -f "$file" ]; then
    printf '0\n'
    return 0
  fi
  n=$(grep -c '"capHit"[[:space:]]*:[[:space:]]*true' "$file" || true)
  printf '%s\n' "${n:-0}"
}
