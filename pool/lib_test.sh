#!/usr/bin/env bash
#
# pool/lib_test.sh — assertions over pool/lib.sh.
#
#   bash pool/lib_test.sh
#
# ⚠️ WHAT THIS DOES AND DOES NOT COVER, stated up front so a green run is not
# read as more than it is. It tests the PURE half of the harness: the seed
# arithmetic, the retirement index, the arm rules, the tally filter and the
# trailer inspection. It does NOT test the orchestration around them — waves,
# concurrency, resume, the real phase tools — because that half cannot be
# unit-tested from shell. Use `--dry-run` (and `--simulate-fail`) for those.
#
# Invokes no dart, no python, no phase tool, and touches nothing under
# pool/out/. Fabricated directories live under mktemp and are removed.
#
# ⚠️ TARGETS BASH 3.2 (the macOS system bash), like lib.sh itself.

# Deliberately NOT `set -e`: a failing assertion must be recorded and the run
# must continue, so one break does not hide the other twenty.
set -uo pipefail

SELF_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=pool/lib.sh
. "$SELF_DIR/lib.sh"

PASS=0
FAIL=0

section() {
  printf '\n── %s\n' "$1"
}

expect_eq() {
  local label=$1 want=$2 got=$3
  if [ "$want" = "$got" ]; then
    PASS=$(( PASS + 1 ))
    printf '  ok    %s\n' "$label"
  else
    FAIL=$(( FAIL + 1 ))
    printf '  FAIL  %s\n' "$label"
    printf '          expected: %s\n' "$want"
    printf '          actual:   %s\n' "$got"
  fi
}

expect_ok() {
  local label=$1
  local status=0
  shift
  "$@" >/dev/null 2>&1 || status=$?
  if [ "$status" -eq 0 ]; then
    PASS=$(( PASS + 1 ))
    printf '  ok    %s\n' "$label"
  else
    FAIL=$(( FAIL + 1 ))
    printf '  FAIL  %s (expected success, got exit %s)\n' "$label" "$status"
  fi
}

expect_fail() {
  local label=$1
  shift
  if "$@" >/dev/null 2>&1; then
    FAIL=$(( FAIL + 1 ))
    printf '  FAIL  %s (expected a refusal, got success)\n' "$label"
  else
    PASS=$(( PASS + 1 ))
    printf '  ok    %s\n' "$label"
  fi
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/pg3_lib_test.XXXXXX") || exit 1
# shellcheck disable=SC2329  # invoked by the EXIT trap below, not by name
cleanup() { rm -rf "$TMP"; }
trap cleanup EXIT

printf '══ pool/lib_test.sh ════════════════════════════════════════\n'

# ── 1. gen_seed, hand-computed ──────────────────────────────────────────────
#
# genSeed(k) = armBase + k * STRIDE, STRIDE = 10,000,000. Every expected value
# below is written out by hand rather than recomputed by the same expression
# under test — a test that recomputes its subject asserts nothing.
section "1. pg3_gen_seed — hand-computed at k = 0, 1, 31"

S=$PG3_STRIDE_DEFAULT
expect_eq "9x9-mh   k=0"  "1000000000000" "$(pg3_gen_seed "$PG3_ARM_BASE_9X9_MH" 0 "$S")"
expect_eq "9x9-mh   k=1"  "1000010000000" "$(pg3_gen_seed "$PG3_ARM_BASE_9X9_MH" 1 "$S")"
expect_eq "9x9-mh   k=31" "1000310000000" "$(pg3_gen_seed "$PG3_ARM_BASE_9X9_MH" 31 "$S")"
expect_eq "9x9-easy k=0"  "2000000000000" "$(pg3_gen_seed "$PG3_ARM_BASE_9X9_EASY" 0 "$S")"
expect_eq "9x9-easy k=31" "2000310000000" "$(pg3_gen_seed "$PG3_ARM_BASE_9X9_EASY" 31 "$S")"
expect_eq "6x6-all  k=1"  "3000010000000" "$(pg3_gen_seed "$PG3_ARM_BASE_6X6_ALL" 1 "$S")"
expect_eq "6x6-all  k=31" "3000310000000" "$(pg3_gen_seed "$PG3_ARM_BASE_6X6_ALL" 31 "$S")"
expect_eq "tuning   k=23" "9000230000000" "$(pg3_gen_seed "$PG3_ARM_BASE_TUNING" 23 "$S")"

# Adjacent shards are STRIDE apart, and the gap dwarfs the interval a shard of
# the production size can consume. This is invariant S in one assertion.
expect_eq "worst interval at shard size 5,000" "200000" "$(pg3_worst_interval 5000)"
expect_eq "stride headroom at shard size 5,000" "50" "$(pg3_stride_headroom 5000 "$S")"

# ── 1b. the config constants ────────────────────────────────────────────────
#
# Presence pins, not arithmetic: these two are CONFIG, and the scripts read
# them under `set -u`, so an undefined one would exit before arg parsing rather
# than fail visibly. Pinning the values also makes a silent edit fail here
# rather than in a multi-hour unattended run.
section "1b. config constants are DEFINED and hold their measured values"

expect_eq "PG3_EASY_GIVENS (9x9 Easy, measured N=12)" \
  "12" "${PG3_EASY_GIVENS:-UNDEFINED}"
expect_eq "PG3_CPSAT_TIME_LIMIT_DEFAULT (seconds)" \
  "60" "${PG3_CPSAT_TIME_LIMIT_DEFAULT:-UNDEFINED}"
expect_eq "PG3_BUCKET_TARGET_DEFAULT (six buckets, not six tiers)" \
  "4000" "${PG3_BUCKET_TARGET_DEFAULT:-UNDEFINED}"
expect_eq "PG3_ATTEMPTS_PER_TARGET (kDefaultAttemptsPerTarget)" \
  "40" "${PG3_ATTEMPTS_PER_TARGET:-UNDEFINED}"

# ── 2. next_shard_index — the retirement assertion ──────────────────────────
section "2. pg3_next_shard_index — a retired seed is NEVER re-issued"

RUNS="$TMP/runs"
mkdir -p "$RUNS"

expect_eq "empty runs dir  -> k = 0" "0" \
  "$(pg3_next_shard_index "$PG3_ARM_BASE_9X9_MH" "$S" "$RUNS" 9x9-mh)"
expect_eq "missing runs dir -> k = 0" "0" \
  "$(pg3_next_shard_index "$PG3_ARM_BASE_9X9_MH" "$S" "$TMP/nope" 9x9-mh)"

# k = 0 succeeded, k = 1 ABORTED, k = 2 is an orphan (killed mid-run: no
# terminal marker at all).
mkdir -p "$RUNS/9x9-mh-s1000000000000"; : > "$RUNS/9x9-mh-s1000000000000/DONE"
mkdir -p "$RUNS/9x9-mh-s1000010000000"; : > "$RUNS/9x9-mh-s1000010000000/ABORTED"
mkdir -p "$RUNS/9x9-mh-s1000020000000"

# ⭐ THE SINGLE MOST IMPORTANT ASSERTION IN THIS FILE. k must be 3, not 1 and
# not 2. The ABORTED shard's seed is SPENT — re-issuing it would redraw an
# identical population under a second pack id, which is duplicate content that
# every downstream count reports as healthy and which LRS, keying on the id,
# structurally cannot detect. The orphan retires its seed too, on the
# directory's existence alone.
expect_eq "DONE + ABORTED + orphan -> k = 3" "3" \
  "$(pg3_next_shard_index "$PG3_ARM_BASE_9X9_MH" "$S" "$RUNS" 9x9-mh)"

# A different arm's directories are not this arm's business, and the tuning
# label falls outside the production glob (9x9-mh-s* does not match
# 9x9-mh-tune-s*) — which is the whole reason --run-label exists.
mkdir -p "$RUNS/6x6-all-s3000000000000"; : > "$RUNS/6x6-all-s3000000000000/DONE"
mkdir -p "$RUNS/9x9-mh-tune-s9000000000000"; : > "$RUNS/9x9-mh-tune-s9000000000000/DONE"
expect_eq "other arms do not move 9x9-mh's k" "3" \
  "$(pg3_next_shard_index "$PG3_ARM_BASE_9X9_MH" "$S" "$RUNS" 9x9-mh)"
expect_eq "6x6-all counts its own only" "1" \
  "$(pg3_next_shard_index "$PG3_ARM_BASE_6X6_ALL" "$S" "$RUNS" 6x6-all)"
expect_eq "tuning label counts its own only" "1" \
  "$(pg3_next_shard_index "$PG3_ARM_BASE_TUNING" "$S" "$RUNS" 9x9-mh-tune)"

# An off-grid directory means an interval is unaccounted for, so k cannot be
# trusted and the helper must refuse rather than skip it.
mkdir -p "$RUNS/9x9-mh-s1000000000001"
expect_fail "off-grid seed directory is REFUSED" \
  pg3_next_shard_index "$PG3_ARM_BASE_9X9_MH" "$S" "$RUNS" 9x9-mh
rm -rf "$RUNS/9x9-mh-s1000000000001"

# ── 3. assert_stride_safe ───────────────────────────────────────────────────
#
# A guard that never rejects is not a guard, so the rejecting case is asserted
# alongside the passing one.
section "3. pg3_assert_stride_safe — passes small, FAILS large"

expect_ok   "shard size 1,000 clears"    pg3_assert_stride_safe 1000 "$S"
expect_ok   "shard size 5,000 clears"    pg3_assert_stride_safe 5000 "$S"
expect_ok   "shard size 249,999 clears"  pg3_assert_stride_safe 249999 "$S"
expect_fail "shard size 250,000 REFUSED" pg3_assert_stride_safe 250000 "$S"
expect_fail "shard size 500,000 REFUSED" pg3_assert_stride_safe 500000 "$S"

# ── 4. arm rules ────────────────────────────────────────────────────────────
section "4. the arms — dig iff gridSize == 9 && arm == easy"

expect_eq "9x9-mh   grid"   "9x9" "$(pg3_arm_grid 9x9-mh)"
expect_eq "9x9-easy grid"   "9x9" "$(pg3_arm_grid 9x9-easy)"
expect_eq "6x6-all  grid"   "6x6" "$(pg3_arm_grid 6x6-all)"
expect_eq "9x9-mh   tiers"  "medium hard"      "$(pg3_arm_tiers 9x9-mh)"
expect_eq "9x9-easy tiers"  "easy"             "$(pg3_arm_tiers 9x9-easy)"
expect_eq "6x6-all  tiers"  "easy medium hard" "$(pg3_arm_tiers 6x6-all)"

expect_ok   "9x9-easy DIGS"           pg3_arm_is_dig 9x9-easy
expect_fail "9x9-mh does NOT dig"     pg3_arm_is_dig 9x9-mh
expect_fail "6x6-all does NOT dig"    pg3_arm_is_dig 6x6-all
expect_fail "unknown arm is REFUSED"  pg3_arm_is_dig 9x9-expert

# ── 5. filter_tally — geometry isolation ────────────────────────────────────
#
# The tally prints all six scope buckets, zeros included. An arm must see ONLY
# its own geometry: summing "hard" across both would stop the 6x6-all arm on
# inventory the 9x9-mh arm produced.
section "5. pg3_filter_tally — six buckets, one geometry"

TALLY='6x6 easy 10
6x6 medium 20
6x6 hard 30
9x9 easy 40
9x9 medium 50
9x9 hard 60'

expect_eq "9x9-mh sees medium+hard at 9x9 only" \
  "medium 50
hard 60" \
  "$(printf '%s\n' "$TALLY" | pg3_filter_tally 9x9 "medium hard")"

expect_eq "6x6-all sees all three at 6x6 only" \
  "easy 10
medium 20
hard 30" \
  "$(printf '%s\n' "$TALLY" | pg3_filter_tally 6x6 "easy medium hard")"

expect_eq "9x9-easy sees one bucket" \
  "easy 40" \
  "$(printf '%s\n' "$TALLY" | pg3_filter_tally 9x9 "easy")"

expect_eq "an out-of-scope bucket is ignored, never a failure" \
  "easy 40" \
  "$(printf '%s\n9x9 expert 7\n' "$TALLY" | pg3_filter_tally 9x9 "easy")"

# ── 6. arm disjointness ─────────────────────────────────────────────────────
#
# The bound is STRICT: an arm's whole reach must fall strictly BELOW the next
# base, because a reach landing exactly on it would put one arm's last shard on
# another arm's first seed.
section "6. pg3_assert_arms_disjoint — strict bound"

expect_ok "the three production bases are disjoint" \
  pg3_assert_arms_disjoint "$S" \
  "$PG3_ARM_BASE_9X9_MH" "$PG3_ARM_BASE_9X9_EASY" "$PG3_ARM_BASE_6X6_ALL"

expect_ok "production bases plus the tuning base are disjoint" \
  pg3_assert_arms_disjoint "$S" \
  "$PG3_ARM_BASE_9X9_MH" "$PG3_ARM_BASE_9X9_EASY" "$PG3_ARM_BASE_6X6_ALL" \
  "$PG3_ARM_BASE_TUNING"

# reach = 0 + 10,000 x 10,000,000 = 100,000,000,000, exactly the next base.
expect_fail "a pair spaced EXACTLY the reach is REFUSED (strict, not <=)" \
  pg3_assert_arms_disjoint "$S" 0 100000000000

expect_ok "one seed further apart clears" \
  pg3_assert_arms_disjoint "$S" 0 100000000001

expect_fail "non-ascending bases are REFUSED" \
  pg3_assert_arms_disjoint "$S" "$PG3_ARM_BASE_6X6_ALL" "$PG3_ARM_BASE_9X9_MH"

expect_fail "equal bases are REFUSED" \
  pg3_assert_arms_disjoint "$S" "$PG3_ARM_BASE_9X9_MH" "$PG3_ARM_BASE_9X9_MH"

# ── 7. trailer inspection ───────────────────────────────────────────────────
#
# Dart's jsonEncode and Python's json.dumps disagree about the space after the
# colon, and phases A and B are written in different languages. A check that
# matches only one form is a check that never fires on the other phase.
section "7. pg3_trailer_says — both spacings, and the trailer must be LAST"

DART_OK="$TMP/dart_ok.jsonl"
printf '%s\n' \
  '{"kind":"envelope","run":"x"}' \
  '{"kind":"candidate","id":"a"}' \
  '{"kind":"trailer","complete":true,"label":"x"}' > "$DART_OK"

PY_OK="$TMP/py_ok.jsonl"
printf '%s\n' \
  '{"kind": "envelope", "run": "x"}' \
  '{"kind": "verdict", "id": "a", "capHit": false}' \
  '{"kind": "trailer", "complete": true, "gatePassed": true}' > "$PY_OK"

DART_SHORT="$TMP/dart_short.jsonl"
printf '%s\n' \
  '{"kind":"envelope","run":"x"}' \
  '{"kind":"trailer","complete":false,"attemptCapTripped":true}' > "$DART_SHORT"

TRUNCATED="$TMP/truncated.jsonl"
printf '%s\n' \
  '{"kind":"envelope","run":"x"}' \
  '{"kind":"grade","id":"a","payload":{"complete": true}}' > "$TRUNCATED"

expect_ok   "dart spacing   complete:true"    pg3_trailer_says "$DART_OK" complete true
expect_ok   "python spacing complete: true"   pg3_trailer_says "$PY_OK" complete true
expect_ok   "python spacing gatePassed: true" pg3_trailer_says "$PY_OK" gatePassed true
expect_fail "complete:false is NOT true"      pg3_trailer_says "$DART_SHORT" complete true
expect_ok   "complete:false reads as false"   pg3_trailer_says "$DART_SHORT" complete false
expect_ok   "is_trailer_line on a finished file"  pg3_is_trailer_line "$DART_OK"

# ⚠️ THE CASE THE trailer-first CHECK EXISTS FOR: a truncated file whose last
# DATA row carries the key in its payload. Without the kind check it would pass
# and a partial run would be treated as complete.
expect_fail "truncated file: last line is DATA, not a trailer" \
  pg3_is_trailer_line "$TRUNCATED"
expect_fail "truncated file does NOT satisfy complete:true" \
  pg3_trailer_says "$TRUNCATED" complete true
expect_fail "a missing file has no trailer" \
  pg3_trailer_says "$TMP/absent.jsonl" complete true

# ── 8. cap-hit counting ─────────────────────────────────────────────────────
#
# Phase B EXITS 0 on a cap hit. This count is the only thing standing between a
# CpSatAbandoned row and a durable gap in the index sequence.
section "8. pg3_cap_hit_count — phase B's exit code does not carry this"

CLEAN="$TMP/verdicts_clean.jsonl"
printf '%s\n' \
  '{"kind": "verdict", "id": "a", "verdict": "UniqueSolution", "capHit": false}' \
  '{"kind": "verdict", "id": "b", "verdict": "MultipleSolutions", "capHit": false}' \
  '{"kind": "trailer", "complete": true, "gatePassed": true}' > "$CLEAN"

DIRTY="$TMP/verdicts_dirty.jsonl"
printf '%s\n' \
  '{"kind": "verdict", "id": "a", "verdict": "UniqueSolution", "capHit": false}' \
  '{"kind": "verdict", "id": "b", "verdict": "CpSatAbandoned", "capHit": true}' \
  '{"kind": "trailer", "complete": true, "gatePassed": true}' > "$DIRTY"

expect_eq "a clean run reports 0 cap hits" "0" "$(pg3_cap_hit_count "$CLEAN")"
expect_eq "one CpSatAbandoned row is seen"  "1" "$(pg3_cap_hit_count "$DIRTY")"
expect_eq "a missing file reports 0"        "0" "$(pg3_cap_hit_count "$TMP/absent.jsonl")"

# ── 9. shortfall arithmetic ─────────────────────────────────────────────────
section "9. pg3_tally_shortfall"

expect_eq "two short buckets sum" "7890" \
  "$(printf 'medium 50\nhard 60\n' | pg3_tally_shortfall 4000)"
expect_eq "a satisfied bucket contributes nothing" "3950" \
  "$(printf 'medium 50\nhard 4000\n' | pg3_tally_shortfall 4000)"
expect_eq "an over-target bucket does not go negative" "0" \
  "$(printf 'medium 9000\nhard 4000\n' | pg3_tally_shortfall 4000)"

# ⚠️ EMPTY INPUT READS AS "nothing is short" — which is exactly why the caller
# asserts the filtered LINE COUNT before trusting this number. Pinned here so
# the behaviour is known rather than discovered.
expect_eq "empty input reads as satisfied (caller must line-count)" "0" \
  "$(printf '' | pg3_tally_shortfall 4000)"

# ── 10. the tune_shards regression helpers ──────────────────────────────────
#
# ⚠️ WHAT THESE DO AND DO NOT GUARD, stated honestly rather than implied.
#
# They cover the two defects whose LOGIC is expressible as a pure function: a
# non-integer reaching a numeric test, and the exit-2-is-a-refusal-not-an-abort
# distinction.
#
# ⛔ THEY DO NOT GUARD THE SUBSHELL DEFECT ITSELF. Whether `k` advances across
# levels is a property of how run_level is CALLED — a plain command versus
# `$( )` — and testing it needs either the real launcher or a restructuring of
# tune_shards.sh into sourceable pieces. A mock that re-implements the level
# loop would assert the mock, not the script. The real guard against that
# recurrence is STRUCTURAL: run_level now writes nothing to stdout, so there is
# no capture to be tempted by and nothing for a capture to corrupt.
section "10. tune_shards regression helpers (see the caveat in this file)"

expect_ok   "pg3_is_integer accepts 0"          pg3_is_integer 0
expect_ok   "pg3_is_integer accepts 125"        pg3_is_integer 125
expect_fail "pg3_is_integer rejects empty"      pg3_is_integer ""
expect_fail "pg3_is_integer rejects a word"     pg3_is_integer abc
expect_fail "pg3_is_integer rejects -1"         pg3_is_integer -- -1
expect_fail "pg3_is_integer rejects '1 2'"      pg3_is_integer "1 2"

# ⭐ THE EXACT SHAPE THAT BROKE IT: run_level's diagnostics were captured along
# with its result, so a numeric test received a multi-line string whose last
# line was the real number. It must be rejected, not parsed.
expect_fail "pg3_is_integer rejects captured-diagnostics-plus-number" \
  pg3_is_integer "[tune]   ⛔ genSeed 9000000000000 — exit 2
0"

expect_eq "exit 0 is ok" "ok" "$(pg3_shard_exit_label 0)"

# ⛔ Exit 1 and exit 2 must never be reported as the same thing.
case "$(pg3_shard_exit_label 1)" in
  ABORTED*) expect_eq "exit 1 reads ABORTED (invariant A)" "yes" "yes" ;;
  *)        expect_eq "exit 1 reads ABORTED (invariant A)" "yes" "no"  ;;
esac
case "$(pg3_shard_exit_label 2)" in
  REFUSED*) expect_eq "exit 2 reads REFUSED (the guard, not an abort)" "yes" "yes" ;;
  *)        expect_eq "exit 2 reads REFUSED (the guard, not an abort)" "yes" "no"  ;;
esac
case "$(pg3_shard_exit_label 2)" in
  *"spent by an EARLIER run"*) expect_eq "exit 2 says the seed was spent EARLIER" "yes" "yes" ;;
  *)                           expect_eq "exit 2 says the seed was spent EARLIER" "yes" "no"  ;;
esac
expect_eq "an unexpected code is not silently ok" "FAILED (unexpected exit)" \
  "$(pg3_shard_exit_label 137)"

# ── result ──────────────────────────────────────────────────────────────────
printf '\n════════════════════════════════════════════════════════════\n'
printf '  %s passed, %s failed\n' "$PASS" "$FAIL"
if [ "$FAIL" -ne 0 ]; then
  printf '  RED\n'
  exit 1
fi
printf '  GREEN\n'
exit 0
