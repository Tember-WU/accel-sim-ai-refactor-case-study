# Shader.cc Focused Refactor Mode

Use this reference when the user asks to refactor only:

```text
gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc
```

This mode exists for profiling-guided, broad refactoring of the shader pipeline hot path. It is intentionally more thorough than the normal small-patch workflow, but it remains behavior-preserving.

## Scope Boundary

Edit only `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`.

Allowed:

- Read `shader.h`, `gpu-sim.cc`, `gpu-cache.cc`, `scoreboard.cc`, trace-driven files, Brooks reports, and validation scripts to understand contracts.
- Add file-local helpers, local constants, or anonymous-namespace utilities inside `shader.cc` when they do not require header/API changes.
- Move repeated local code inside `shader.cc` into helpers if call order, side effects, assertions, stats, logging, and return values remain identical.
- Rename local variables when scope is tight and meaning becomes clearer.
- Add comments for non-obvious existing contracts around pipeline order, scheduler assumptions, ownership, and stats timing.

Not allowed without explicit user approval:

- Editing headers or other `.cc` files.
- Changing public class layout, method signatures, virtual dispatch, friend access, or external APIs.
- Moving code out of `shader.cc` into new files.
- Changing config options, stat names, stat order, stat timing, warning/error text, or output format.
- Changing scheduler policy, issue order, dual-issue conditions, scoreboard behavior, SIMT stack behavior, active masks, warp execution semantics, memory/cache behavior, latency, initiation interval, or pipeline stage order.

## Aggressive Means Thorough, Not Semantic

When the user asks for an aggressive shader.cc refactor:

- Read the entire file, not only the first obvious hotspot.
- Create an opportunity inventory covering the whole file before editing.
- Continue through many safe opportunities across multiple batches.
- Prefer completing all low-risk opportunities and selected mechanically provable medium-risk opportunities.
- Skip or document opportunities whose safety depends on unproven simulator semantics.

Aggressive does not mean:

- Optimizing host runtime.
- Changing simulated IPC/cycles.
- Rewriting scheduler or pipeline logic to look cleaner.
- Broad formatting or clang-formatting the whole legacy file.
- Collapsing many unrelated semantic areas into one hard-to-review patch.

## Pre-Edit Workflow

1. Run `git status --short`.
2. Confirm `shader.cc` tracking/ignore status.
3. Create a pre-edit checksum for `shader.cc` and store or report it.
4. Read Brooks index and the shader per-file report if present:
   - `AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md`
   - `AI-assissted-refactor-workflow/brooks-reports/per-file/gpgpu-sim_shader.md`
5. Read all of `shader.cc` in ordered chunks.
6. Build a file map by class/function/responsibility.
7. Build an opportunity inventory with these fields:
   - location/function
   - issue type
   - proposed refactor
   - risk: low, medium, high
   - validation needed
   - action: refactor now, defer, skip-high-risk, needs user approval
8. Produce a batch plan before editing.

## Opportunity Types To Look For

Low-risk candidates:

- repeated local predicates or guard conditions;
- duplicated formatting of identical debug/stat messages when output remains byte-identical;
- repeated mechanical loops whose body order and side effects are unchanged;
- local helper extraction from long functions with no control-flow changes;
- narrowing variable scope;
- replacing unclear local variable names with domain names already used nearby;
- comments documenting existing stage-order, ownership, or scheduling assumptions.

Controlled medium-risk candidates:

- extracting helper functions from `shader_core_ctx::cycle`, `fetch`, `issue`, `execute`, or operand collector logic while preserving exact statement order;
- splitting large scheduling or pipeline blocks into file-local helpers where all state mutation remains in the same order;
- consolidating repeated scoreboard/operand collector checks when equivalence is mechanically obvious;
- separating stats/log formatting from computation when output is identical.

High-risk candidates to skip unless the user explicitly approves a separate plan:

- reordering fetch/decode/issue/execute/writeback operations;
- changing scheduler selection or dual-issue behavior;
- changing scoreboard hazard checks;
- changing SIMT stack, active mask, reconvergence, or warp state transitions;
- changing memory issue, `ldst_unit`, L1 latency queue, cache request timing, or response handling;
- changing specialized unit, tensor core, barrier, atomic, LDGSTS, LDGDEPBAR, or DEPBAR handling;
- changing CTA issue, warp initialization, kernel launch, or completion behavior;
- changing stats collection timing, reset timing, or labels.

## Batch Strategy

Use several batches instead of one giant patch.

Recommended order:

1. File-map and comments-only/supporting documentation for hidden contracts.
2. Low-risk local helper extraction in non-scheduler utility sections.
3. Low-risk cleanup in operand collector/support classes.
4. Carefully bounded helper extraction in `shader_core_ctx` stage functions.
5. Carefully bounded helper extraction around scheduler/pipeline code only when equivalence is obvious.
6. Final consistency pass for names, comments, and duplicated local mechanics.

After each batch:

- summarize the exact functions touched;
- state what behavior was intentionally preserved;
- run at least build validation for executable changes;
- run simulation validation before continuing after touching `cycle`, scheduler, issue, execute, operand collector, `ldst_unit`, or stats timing-adjacent code.

## Required Validation

Minimum for any executable shader.cc batch:

- build succeeds;
- `git diff --check` is clean;
- no source file other than `shader.cc` changed;
- at least one small trace-driven benchmark completes;
- key simulator stats match baseline: kernel count, total simulated instructions, total cycles, total IPC, `gpu_tot_sim_cycle`, and important cache/DRAM stats where present.

For aggressive multi-batch shader.cc refactoring:

- Run the project validation wrapper after meaningful batches and at the final batch.
- Prefer the existing baseline comparison set: `nn`, `bfs65536`, `hotspot1024`, `backprop`, and `pathfinder` where available.
- Treat any changed key stat, new warning, new assert, timeout, or deadlock as a stop condition.

Do not claim equivalence if only a build was run.

## Stop Conditions

Stop and report instead of continuing when:

- a patch needs edits outside `shader.cc`;
- a refactor changes statement order in scheduler or pipeline code without a proof of equivalence;
- validation differs from baseline in key stats;
- new warnings/errors/assertions appear;
- the opportunity inventory is exhausted or remaining candidates are high-risk semantic changes;
- the patch has become too large to review coherently.

## Reporting

The final report for focused mode must include:

- confirmation that only `shader.cc` was edited;
- number of opportunities found, refactored, deferred, and skipped;
- function-level list of changes;
- Brooks findings addressed, if any;
- newly discovered local issues, if any;
- validation commands and results;
- unchanged behavior: stage order, scheduler behavior, warp/SIMT semantics, stats output, config interface, initialization/order contracts.
