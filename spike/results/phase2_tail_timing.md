# Phase 2 — tail timing, scored against the pre-registered §7 bars

The CP-SAT spike's measured result, committed so it is re-derivable from the repo
rather than from a session scrollback.

**Run.** `spike/cpsat/run_spike.py tail --runs 5 --engine-timings <captured extractor stdout>`,
against `spike/corpus/characterization_9x9_proxy.json` (43 entries, `engineCommit 64106c3`).
Our side is `engine/tool/extract_spike_corpus.dart` re-run on the same machine in the
same session, which is what README §6 requires before any comparison may be stated.
macOS 26.5.2 arm64, Python 3.13.5, OR-Tools 9.15.6755, single worker, `random_seed 0`.
2026-07-27.

---

## Read this before quoting any number

### DETERMINISTIC — quotable as facts

These do not change from run to run, and were identical across all three runs taken:

- **All 10 censored-tail partitions returned a DECIDED verdict.** Every one. Six
  `MultipleSolutions`, and `char9/B/06` and `char9/B/08` `UniqueSolution` — verdicts our
  engine has never had, because these are exactly the partitions it could not decide.
- **Zero cliff hits.** No entry reached the 60 s failure cliff, at any point.
- **All 43 entries verdict-stable across 5 runs each.** No entry ever returned two
  different verdicts. The instability warning never fired.

### NOISE-BANDED — do NOT quote as constants

Wall clock is not deterministic even though verdicts are. Everything below jitters ~2%
run to run, which is well inside CLAUDE.md's ~15% noise floor:

- **p99 / max ≈ 0.084–0.086 s.** Observed 0.084, 0.086, 0.084 across three runs, always
  on the same entry (`char9/C/06`). Quote the bars as passing **by roughly three orders
  of magnitude**, not as a specific millisecond figure.
- **Decided-set ratio ≈ 110×.** Seen at 111.5× and 113.6×. This is a **median-of-5 CP-SAT
  measurement divided by a single-run engine time** — the two sides are not equally
  sampled, and that asymmetry is stated rather than measured away. At this magnitude it
  cannot flip the direction; it would take a ~100× error in our single measurement.
- **The top-8 slowest table is noise-determined.** Roughly a dozen entries tie in the
  0.029–0.033 s band, so which eight surface depends on jitter — `C/15` and `C/14`
  traded places between runs. **The stable statistic is the median across the 33 decided
  entries.** The top-8 list is illustrative and must not be quoted as "the eight slowest".

### CAVEATS

- **p99 ≡ max at n = 43.** Nearest-rank puts p99 at index `ceil(0.99 × 43) = 43`, which
  is the maximum. §7 asked for both bars; at this sample size they are **one measurement
  reported twice**, so one of the two is not independently informative. Both pass
  regardless, and by a wide margin.
- **Tail engine times are CENSORED FLOORS, never completions.** They render as `>t
  (ABANDONED, true cost GREATER)` because the corpus limitation is explicit: when
  censored, the true cost is greater than the recorded number, never equal to it. Our
  engine did not finish these — that is what censored means.
- **No ratio is computed on the tail, and none can be.** A puzzle our engine never
  decided has no completion time to divide by; dividing a decide-time by an
  abandon-time would manufacture a number describing nothing (§6). The tail gets a
  categorical statement instead.

### SCOPE — what this did and did not measure

This measured **uniqueness-check speed** on partitions our engine had already judged.

It did **NOT** run an end-to-end pool build. **PG0's Hard-rarity finding is untouched by
it:** PG0 measured how rarely a generated partition grades to the requested tier, and
nothing here speaks to generator yield. A fast uniqueness check removes one cost from
the pipeline; it does not by itself establish that a pool can be filled.

### REGISTER

**CP-SAT is a LEAD that this spike VALIDATED. It is not adopted.** Adoption is Amit's
call, alongside the still-open external-sourcing question. Nothing here schedules work,
and PG1–PG4 remain gated on that decision rather than on this result.

**Tier stays ours.** Difficulty is the hardest technique REQUIRED, measured by our rung
ladder on our `CandidateGrid` (CLAUDE.md invariant #3). No external solver can supply it
and this one was never asked to. Any adoption would replace the offline uniqueness
search only, would never ship in the app, and `engine/` stays pure Dart.

**Correctness came first.** Phase 1 established agreement with our engine on all 108
decided entries — including 7 cell-for-cell solution comparisons — before any timing was
taken. Per §7: agreement first, speed second. A solver that resolves the tail fast but
disagrees with us is fast and wrong.

---

## Run output, verbatim

```
PHASE 2 -- timing.  Licensed by Phase 1 passing at 108/108:
agreement on the decided set is what makes a timing claim meaningful.

── populations -- two roles, deliberately distinct ───────────────────────────
  TIMING set         43   all characterization entries -> p99 and max bars
  DECIDED-verdict    10   tail_entries() -> the all-decided bar (§7 wrote 10)
  runs per entry      5   median reported; CLAUDE.md's ~15% noise
                          floor makes a single measurement worthless
  time limit        60.0s per run

── timing -- 43 entries x 5 runs ─────────────────────────────────────────────
  char9/A        MultipleSolutions  median   0.021s  (min  0.021 max  0.037, n=5)
  char9/B/00     UniqueSolution     median   0.038s  (min  0.038 max  0.041, n=5)
  char9/B/01     MultipleSolutions  median   0.014s  (min  0.014 max  0.014, n=5)
  char9/B/02     MultipleSolutions  median   0.011s  (min  0.011 max  0.015, n=5)
  char9/B/03     MultipleSolutions  median   0.037s  (min  0.037 max  0.038, n=5)
  char9/B/04     UniqueSolution     median   0.004s  (min  0.004 max  0.005, n=5)
  char9/B/05     UniqueSolution     median   0.014s  (min  0.014 max  0.015, n=5)
  char9/B/06     UniqueSolution     median   0.034s  (min  0.034 max  0.034, n=5)  TAIL
  char9/B/07     MultipleSolutions  median   0.032s  (min  0.032 max  0.032, n=5)  TAIL
  char9/B/08     UniqueSolution     median   0.033s  (min  0.033 max  0.035, n=5)  TAIL
  char9/B/09     MultipleSolutions  median   0.025s  (min  0.025 max  0.026, n=5)
  char9/B/10     MultipleSolutions  median   0.027s  (min  0.027 max  0.028, n=5)
  char9/B/11     UniqueSolution     median   0.029s  (min  0.028 max  0.029, n=5)
  char9/B/12     MultipleSolutions  median   0.028s  (min  0.028 max  0.028, n=5)  TAIL
  char9/B/13     MultipleSolutions  median   0.014s  (min  0.014 max  0.014, n=5)
  char9/B/14     MultipleSolutions  median   0.069s  (min  0.069 max  0.069, n=5)  TAIL
  char9/B/15     MultipleSolutions  median   0.030s  (min  0.030 max  0.030, n=5)
  char9/B/16     MultipleSolutions  median   0.033s  (min  0.033 max  0.033, n=5)
  char9/B/17     MultipleSolutions  median   0.028s  (min  0.027 max  0.028, n=5)
  char9/B/18     MultipleSolutions  median   0.026s  (min  0.026 max  0.027, n=5)
  char9/B/19     MultipleSolutions  median   0.013s  (min  0.012 max  0.013, n=5)
  char9/C/00     UniqueSolution     median   0.004s  (min  0.003 max  0.004, n=5)
  char9/C/01     MultipleSolutions  median   0.031s  (min  0.031 max  0.032, n=5)
  char9/C/02     MultipleSolutions  median   0.028s  (min  0.028 max  0.029, n=5)
  char9/C/03     MultipleSolutions  median   0.009s  (min  0.009 max  0.009, n=5)
  char9/C/04     MultipleSolutions  median   0.008s  (min  0.008 max  0.008, n=5)
  char9/C/05     MultipleSolutions  median   0.022s  (min  0.022 max  0.023, n=5)
  char9/C/06     MultipleSolutions  median   0.084s  (min  0.084 max  0.085, n=5)  TAIL
  char9/C/07     MultipleSolutions  median   0.027s  (min  0.027 max  0.027, n=5)
  char9/C/08     MultipleSolutions  median   0.025s  (min  0.025 max  0.025, n=5)
  char9/C/09     MultipleSolutions  median   0.016s  (min  0.016 max  0.016, n=5)
  char9/C/10     MultipleSolutions  median   0.005s  (min  0.005 max  0.005, n=5)
  char9/C/11     MultipleSolutions  median   0.032s  (min  0.031 max  0.032, n=5)
  char9/C/12     MultipleSolutions  median   0.025s  (min  0.025 max  0.025, n=5)
  char9/C/13     MultipleSolutions  median   0.029s  (min  0.029 max  0.029, n=5)  TAIL
  char9/C/14     MultipleSolutions  median   0.029s  (min  0.029 max  0.029, n=5)
  char9/C/15     MultipleSolutions  median   0.029s  (min  0.029 max  0.029, n=5)
  char9/C/16     MultipleSolutions  median   0.015s  (min  0.015 max  0.015, n=5)
  char9/C/17     MultipleSolutions  median   0.004s  (min  0.004 max  0.004, n=5)
  char9/C/18     MultipleSolutions  median   0.025s  (min  0.024 max  0.025, n=5)  TAIL
  char9/C/19     UniqueSolution     median   0.031s  (min  0.031 max  0.032, n=5)
  char9/D        MultipleSolutions  median   0.024s  (min  0.024 max  0.024, n=5)  TAIL
  char9/E        MultipleSolutions  median   0.023s  (min  0.023 max  0.024, n=5)  TAIL

── §7 bars -- committed BEFORE any model existed, scored now ─────────────────
  p99 across all 43      0.084s   bar < 5s
  max across all 43      0.084s   bar < 60s   (char9/C/06)
  cliff hits                0   bar 0
  tail entries decided      10 of 10   bar all 10

── our engine vs CP-SAT -- same machine, both re-timed (§6) ──────────────────
  RATIO, on the 33 DECIDED entries only:
    char9/B/00     ours    2.174s   theirs   0.038s       56.7x
    char9/B/03     ours    2.948s   theirs   0.037s       79.2x
    char9/B/16     ours    1.438s   theirs   0.033s       43.9x
    char9/C/11     ours    3.969s   theirs   0.032s      125.9x
    char9/C/01     ours    6.651s   theirs   0.031s      213.3x
    char9/C/19     ours    3.072s   theirs   0.031s       98.9x
    char9/B/15     ours    9.958s   theirs   0.030s      334.8x
    char9/C/14     ours    7.029s   theirs   0.029s      244.8x
    median ratio across the 33 decided entries: 113.6x

  THE TAIL -- 10 entries, and NO RATIO IS DEFINED HERE:
  our engine did not finish these. It spent the time below and
  returned SearchAbandoned, which proves nothing either way.
    char9/B/06     ours   >13.413s (ABANDONED, true cost GREATER)   theirs   0.034s UniqueSolution
    char9/B/07     ours   >19.591s (ABANDONED, true cost GREATER)   theirs   0.032s MultipleSolutions
    char9/B/08     ours   >10.941s (ABANDONED, true cost GREATER)   theirs   0.033s UniqueSolution
    char9/B/12     ours   >12.128s (ABANDONED, true cost GREATER)   theirs   0.028s MultipleSolutions
    char9/B/14     ours   >11.686s (ABANDONED, true cost GREATER)   theirs   0.069s MultipleSolutions
    char9/C/06     ours   >16.650s (ABANDONED, true cost GREATER)   theirs   0.084s MultipleSolutions
    char9/C/13     ours   >13.742s (ABANDONED, true cost GREATER)   theirs   0.029s MultipleSolutions
    char9/C/18     ours   >18.098s (ABANDONED, true cost GREATER)   theirs   0.025s MultipleSolutions
    char9/D        ours   >20.412s (ABANDONED, true cost GREATER)   theirs   0.024s MultipleSolutions
    char9/E        ours   >19.139s (ABANDONED, true cost GREATER)   theirs   0.023s MultipleSolutions

── result ────────────────────────────────────────────────────────────────────
  Every §7 bar passed.
  ⚠️ This is a SPIKE RESULT, not an adoption. CP-SAT remains a LEAD;
  the decision is Amit's, and tier stays ours (invariant #3).
```

---

## Reproducing this

```
cd spike/cpsat
../.venv/bin/python run_spike.py selftest          # Phase 0: parser, 105/0
../.venv/bin/python run_spike.py gate              # Phase 1: 108/108 agreement
cd ../../engine
dart run --enable-asserts tool/extract_spike_corpus.dart 2>&1 | tee /tmp/engine_timings.txt
git status --short spike/corpus/                   # MUST be empty: determinism check
cd ../spike/cpsat
../.venv/bin/python run_spike.py tail --runs 5 --engine-timings /tmp/engine_timings.txt
```

Phase 1 must be green before Phase 2 is meaningful. The extractor is consume-only and
regenerates the corpus byte-identically; if `git status` reports churn after it, that is
a determinism finding and the timing run should not be trusted until it is explained.
