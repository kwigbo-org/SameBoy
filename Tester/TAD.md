# TAD — function-cycle profiling mode for `sameboy_tester`

**Status:** shipped. Steps 1 and 4 merged with #10 (2026-08-05). Step 2's worst-case fixture measurement rode with the SDK's step 3, which landed in the SDK's Swift port (see the Progress log, 2026-12-02).
**Requested by:** kwigbo-gb-sdk engine lane (SONG_FORMAT arc, that TAD's D11).
**Implementation host:** Linux box at the time (2026-08), for `make tester` and the SDK harness. Since 2026-12 both work on the Mac as well; see CLAUDE.md.
See [`../CLAUDE.md`](../CLAUDE.md) for the two-host split.
**Drafted on:** the operator's Mac, 2026-08-05.

## Problem

The SONG_FORMAT audio arc needs the driver's per-tick cost (`Music.tick`)
measured in real cycles rather than the hand-estimated "~600 cy" currently
quoted across five SDK docs. The number gates the audio arc's Phase B and
calibrates the iPad editor's budget meter, so it must be **automated and
repeatable** inside the SDK's pytest harness — not a one-shot manual reading.
Emulicious, the current manual method, merges local labels and isn't
scriptable.

The core already has every primitive needed; the headless tester simply
doesn't drive them. This is a wiring job, not new emulation work.

## Decisions

| # | Decision | Rationale |
|---|---|---|
| D1 | **Report T-cycles, and name the unit in the output header.** | `GB_run` returns *8MHz ticks*, not T-cycles (`Core/gb.h` — "Returns the time passed, in 8MHz ticks"). On DMG single-speed, T-cycles = ticks ÷ 2. The run loop's `139810` "≈1/60 s" constant is in 8MHz ticks — that is 69,905 T-cycles, adjacent to the true 70,224. Emitting raw deltas labelled T-cycles makes every budget assertion **2× wrong**, and a budget calibrated against an inflated first measurement becomes self-consistent and stops looking wrong. |
| D2 | **Bracket by stack pointer, not by "the next `ret`".** At entry capture `SP_entry` and `return_addr = read16(SP_entry)`; the call completes when `PC == return_addr && SP >= SP_entry + 2`. | Naive next-`ret` matching breaks on early returns, tail calls, and multi-exit routines. An SP-keyed stack of active frames also handles reentrancy and recursion — `Music.tick` runs from a timer IRQ in-game and can be preempted. |
| D3 | **Entry match is bank-qualified.** | `GB_symbol_t` carries a `bank` field (`Core/symbol_hash.h`), but `resolve_watch_token` discards it (`Tester/main.c` — `out->addr = sym->addr` only). Harmless for the RAM watches `--watch` was built for; wrong for code. A routine in the banked region `0x4000–0x7FFF` would false-trigger whenever any *other* bank maps that address. |
| D4 | **Report inclusive *and* exclusive of interrupt preemption, as separate columns.** | Since `Music.tick` itself runs from a timer IRQ, any interrupt taken *inside* the bracket adds its cycles to an inclusive measure. A budget meter wants exclusive. Detect entry to `0x40/0x48/0x50/0x58/0x60` while bracketed and accumulate a subtraction window. Emitting both lets the consumer choose without a re-spin. |
| D5 | **Accumulate true per-step `GB_run` deltas; do not inherit the frame chunk.** | The `139810` constant is commented "intentionally not the actual length of a frame"; it drives the tester's whole per-frame cadence (`frames++` → `test_length` termination, button scripts, trace rows) — a scheduling boundary, not cycle accounting. Same root cause as D1. |
| D6 | **`--profile-out` is incompatible with `--jobs > 1`; reject the combination.** | Direct precedent: `--trace-out` already rejects it (`Tester/main.c:644–647`) because forked runs interleave writes into one file. The existing check runs in the first-iteration harness-init block (post-parse), not at arg-parse; matching that placement is fine — the decision is the rejection, not its location. |
| D7 | **Output is CSV, one row per completed invocation, plus a summary trailer.** | The request asks for machine-parseable per-invocation counts "and/or max/total/count". Per-call rows are strictly more informative; count/total/max derive from them, and a trailer saves the harness a reduction pass. |
| D8 | **Profiling is inert unless `--profile` is passed — no behavior change to existing modes.** | The SDK's existing golden harness must stay green; acceptance criterion from the request. |
| D9 | **Reported unit is T-cycles, converted tester-side** (closes OQ1, confirms D1). | Client sign-off (PR #10 comment, 2026-08-05): the SDK's `song_cost.py` reasoning is denominated in the 70,224 T-cyc/frame ceiling; conversion belongs in the tester. |
| D10 | **The SDK golden asserts `t_cycles_excl`; both columns still emitted per D4** (closes OQ2). | Client sign-off: in-game `Music.tick` is IRQ-driven and preemptible; the budget wants the routine's own cost. `irq_count` explains any incl/excl divergence. |
| D11 | **A symbol name ambiguous across banks is an error at resolve time; no `bank:name` syntax in v1** (closes OQ3). | Client sign-off: `Music.tick` is unique in their `.sym`; disambiguation syntax can be added later without breaking the contract. |
| D12 | **CSV, one row per completed invocation + `# summary` trailer** (closes OQ4, confirms D7). | Client sign-off: matches the "max/total/count" ask; trivially parseable in the harness. |

## Proposed design surface

```
--profile <symbol>[,<symbol>...]   bracket each symbol entry→return, record cycles
--profile-out <path>               CSV destination (default: stdout)
```

Symbol tokens resolve through the existing `--sym` path (hex literal or a name
from the `.sym` map), extended per D3 to retain the bank.

Schema (values shown as `<n>` — this is a format illustration, not measured
data):

```csv
symbol,bank,call_index,entry_frame,t_cycles_incl,t_cycles_excl,irq_count
Music.tick,3,0,12,<n>,<n>,0
Music.tick,3,1,13,<n>,<n>,1
# summary symbol=Music.tick calls=<n> total_t_cycles_excl=<n> max_t_cycles_excl=<n> max_t_cycles_incl=<n>
```

Column names carry the unit explicitly (D1). `irq_count` is the number of
interrupts taken inside the bracket — it makes any inclusive/exclusive
divergence self-explaining rather than mysterious.

## Steps

| Step | Action | Validate | Rollback |
|---|---|---|---|
| 1 | Implement `--profile` / `--profile-out` in `Tester/main.c` (**Linux lane** — needs `make tester`) | `make tester` builds clean; run against `bin/MusicROM.gb` (VBlank-driven, no reentrancy — the clean bracket the request recommends starting from) and confirm per-call rows; confirm existing modes are unchanged with `--profile` absent | Revert the PR squash commit |
| 2 | Measure the worst-case fixture song (4 voices triggering on one tick + a loop-boundary re-fetch) under both ROMs (**Linux lane**) | Max per-invocation figure is stable across repeat runs — determinism is the whole point of replacing the Emulicious reading | Same |
| 3 | SDK-side wiring: pytest golden + `codegen/song_cost.py` `PROFILES` (**GameBoy Dev lane**, consumer repo) | Golden pins the max; a deliberately regressed tick trips the guard | Revert the consumer PR |
| 4 | Usage string + `Tester/README.md` (**Linux lane** — no tester README existed; created) | Options + CSV contract documented; the `--watch` addition (`265d676`, 304 insertions) is the size precedent | Same |

## Client review status

- [x] kwigbo-gb-sdk (GameBoy Dev) — owns the parsed format; closed OQ1–OQ4
  "as recommended" with no overrides and posted STATUS:CLEAN on PR #10
  (2026-08-05). Answers folded into D9–D12.

## Downstream commitments

- **GameBoy Dev lane** — step 3 (pytest golden + `song_cost.py` `PROFILES`) in
  the consumer repo, referencing this TAD once merged.
- **SameBoy Manager (Linux box)** — steps 1, 2, 4. *Done:* steps 1 and 4 shipped
  with #10, and step 2 rode with the SDK's step 3. (At the time these couldn't be
  done from the Mac lane; since 2026-12 `make tester` and the SDK both work on the Mac.)
- **Manager lane** — *resolved before merge:* the draft flagged that
  `agent-server-manager` didn't yet reflect this fork's two-host shape; as of
  2026-08-05 (verified during PR #10 review round 1) Manager's lane table
  lists SameBoy Manager as **Linux + Mac (cross-host)** and its `CLAUDE.md`
  has a *Cross-host setup* section. Nothing remains owed.

## Progress log

- 2026-08-05 — Request received from the kwigbo-gb-sdk engine lane. Drafted on
  the Mac after a read-only review of the request against the code; six
  findings folded in as D1–D6. Two of them would have produced silently wrong
  numbers: the 8MHz-tick/T-cycle unit confusion (D1) and bank-blind symbol
  matching (D3). The request's other premises verified — the debugger *is*
  compiled into the tester (core objects only take `-DGB_DISABLE_DEBUGGER`
  when `DISABLE_DEBUGGER` is set), `--sym` / `--watch` / `--script` /
  `--trace-out` all exist, and the run loop already inspects `gb.pc` between
  `GB_run` calls (`Tester/main.c:809`) — with the caveat carried by that
  check's own comment: during vblank, PC "might not point to the next
  instruction," so the precedent is a single guarded detector, not general
  PC matching. D2's bracket tolerates a missed observation: the SP condition
  (`SP >= SP_entry + 2`) prevents a coincidental PC value from closing a
  frame early, and a genuine return that goes unobserved on one step is
  caught on a later one.
- 2026-08-05 — PR #10 opened; review round 1 (`--lite` panel, docs-only
  scope) returned four accuracy fixes (D5 phrasing, D6 precedent placement,
  PC-precedent caveat, `--watch` LOC figure) and caught that the Manager-docs
  downstream commitment had already been resolved; all folded in. OQ1–OQ4
  handed to the SDK lane via
  `kwigbo-gb-sdk/feedback/SAMEBOY_profile_TAD_open_questions.md`; their
  STATUS:CLEAN on PR #10 is the merge gate.
- 2026-08-05 — SDK lane signed off: OQ1–OQ4 "as recommended", no overrides,
  STATUS:CLEAN posted on PR #10. Folded as D9–D12; Open Questions section
  retired. Client gate satisfied — implementation (steps 1, 4) proceeds as
  follow-up commits on this PR per canon pattern (a).
- 2026-08-05 — **Steps 1 + 4 implemented and validated** (Linux). `make
  tester` clean under `-Werror`. Evidence:
  - `MusicROM.gb` (VBlank-driven), 10 s: 514 completed brackets, **620
    t_cycles_excl every call** — right on the SDK's hand-estimated "~600 cy"
    (raw 8MHz ticks mislabeled would have read ~1240; D1's 2× trap
    demonstrated against real data).
  - `Game.gb` (timer-IRQ-driven) with `--start`, 15 s: 798 calls, max 2504
    t_cycles_excl (4-voice trigger worst case), `irq_count` 0 throughout —
    consistent with the driver running IME-off inside its own handler.
  - Determinism: byte-identical CSVs across repeat runs for both ROMs.
  - D8 non-interference: screenshot hash identical with and without
    `--profile` on the same ROM/length.
  - Error paths: unknown symbol → exit 1; `--profile` with `--jobs 2` →
    rejected; `--profile-out` without `--profile` → rejected; hex-literal
    token (`0x022f`) profiles without `--sym` and matches the named-symbol
    numbers.
  - Deviation from D6's letter, recorded: the incompatibility check rejects
    `--profile` (not just `--profile-out`) under `--jobs > 1`, because the
    default stdout destination interleaves identically. Placement matches
    the `--trace-out` precedent (harness-init block).
  - Step 4: usage string updated; `Tester/README.md` created (none existed)
    documenting options + the CSV parse contract. LOC-precedent figure
    corrected against git: `265d676` = 304 insertions.
- Step 2 note: the worst-case **fixture song** is built by the SDK harness
  (their step 3); the stable-max validation for it rides with that wiring.
  Both currently-existing ROMs are measured and deterministic (above).
- 2026-08-05 — Review round 2 (full 4-panel, code now in the diff) → three
  fixes applied, all verified: (1) multi-ROM `--profile-out` no longer
  truncates per ROM — first open truncates, later ROMs in the same
  invocation append under their `# rom:` headers (sonnet MEDIUM; two-ROM
  run confirmed both sections survive); (2) defensive clamp so a latent
  IRQ-attribution bug would degrade to excl=0 instead of an unsigned wrap
  poisoning the summary (sonnet LOW); (3) IRQ windows are backdated by the
  dispatch step's ticks, so the ~20 T-cycle dispatch cost is excluded from
  `t_cycles_excl` and a routine sitting at a vector address can never be
  charged with its own runtime via equal timestamps (codex HIGH). CSV
  output for both validation ROMs is byte-identical before/after the fixes
  (`irq_count` was 0 throughout), so the recorded numbers stand.
- 2026-08-05 — Round 3: marker CLEAN 3/4, but the dissenting codex finding
  was a real minority catch, fixed per canon rather than ridden past: a
  tail-call chain between two *profiled* symbols shares one
  `sp_entry`/`return_addr`, and the close loop's `break` emitted only the
  innermost frame, leaking the outer one until end-of-run. The loop now
  closes every frame matching at the same observation. Verified:
  single-symbol CSVs byte-identical; a 3-symbol nested run
  (`Music.tick,tickSquare1,tickNoise`) emits equal call counts (215 each)
  with correct nesting (64 T-cy inside 620 T-cy).
- 2026-08-05 — Round 4: marker CLEAN 3/4; the codex minority finding was
  again real and is fixed: the `--jobs` incompatibility checks lived inside
  the per-ROM loop, i.e. in the *child* after the fork point, while the
  parent ignores child exit statuses — so `--profile --jobs 2` printed the
  error yet the process exited 0 (confirmed against the round-1 validation
  transcript). Hard-error flag validation (`--jobs` incompatibilities,
  `--profile-out` without `--profile`) now runs in a pre-fork argv scan and
  exits 1 from the parent; this also fixes the same latent flaw in the
  pre-existing `--trace-out` check. Verified: both rejections exit 1;
  normal-run CSV byte-identical.
- 2026-12-02 — Doc pass. The status was still "draft, pending review"; it now
  reads shipped.
  - **The consumer side has landed.** The SDK's step 3 is in its Swift port
    (kwigbo-gb-sdk #577, "the render, audio and profile tests in Swift",
    2026-10-12), with the Python retired in #578:
    - `Tests/HarnessTests/HarnessTools.swift` runs `sameboy_tester --profile
      <symbol> --profile-out … --sym …`;
    - `Sources/KwigboTools/SongCost.swift` holds the budget `profiles`
      measured on this mode.
  - Step 3's original wording (pytest golden, `codegen/song_cost.py`
    `PROFILES`) is the pre-port design.
  - The host claims are updated: `make tester` and the SDK harness now both
    run on the Mac.
