# Validation Checklist

## Minimum Validation

For any refactor, propose or run:

- build check
- small trace-driven benchmark if available
- compare before/after simulator completion
- compare kernel count
- compare total simulated instructions
- compare total cycles
- compare total IPC
- compare selected important stats
- confirm no new warnings/errors

## Scope-Wide Workflow Validation

For full workflow rounds that refactor many Accel-Sim-related files:

- require a successful build after each round before simulation validation;
- run the same benchmark set as the baseline into the round-specific output directory;
- compare every expected output file against baseline for key stats;
- compare warnings/errors/assertions against baseline;
- summarize exact text diffs separately from key-stat diffs;
- include source audit manifest comparison when the round touches ignored or untracked source files;
- stop if a changed file was not listed in the round plan or source inventory.

Scope-wide coverage increases blast radius, so the validation report must include per-module or per-file changed-file summaries, not only a single high-level patch description.

## Shader.cc Focused Aggressive Validation

For focused `shader.cc` refactoring, validation must scale with the batch:

- before editing, record the planned single-file scope and a checksum/status for `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`;
- after each executable batch, confirm no file other than `shader.cc` changed unless the user explicitly expanded scope;
- run `git diff --check`;
- run a build after each executable batch;
- run at least one small trace-driven simulation after batches touching `shader_core_ctx::cycle`, fetch, issue, execute, scheduler, operand collector, `ldst_unit`, scoreboard-adjacent logic, or stats-adjacent code;
- run the project validation wrapper after meaningful multi-function batches and at the final batch;
- compare key stats against baseline: completion, kernel count, total simulated instructions, total cycles, total IPC, `gpu_tot_sim_cycle`, `gpu_tot_issued_cta`, and important L1/L2/DRAM stats where present.

For aggressive mode, do not defer all simulation validation to the end. Validate after risky clusters so a bad refactor can be localized.

The final report must include:

- number of opportunities inventoried;
- number refactored, deferred, and skipped as high-risk;
- functions touched;
- validation commands and pass/fail result;
- explicit statement that scheduler behavior, pipeline stage order, warp/SIMT semantics, stats output, config interface, and initialization/order contracts were preserved.

Project-local baseline clues:

- baseline runner: `AI-assissted-refactor-workflow/baseline/run_baseline.sh`
- baseline outputs: `AI-assissted-refactor-workflow/baseline/results/*.txt`
- key stats mentioned in workflow notes: `gpu_sim_cycle`, `gpu_sim_insn`, `gpu_ipc`, `gpu_tot_sim_cycle`, `gpu_tot_issued_cta`, L1/L2 cache stats, DRAM stats

## Trace-Driven Decoder Changes

Compare representative traces when available:

- memory
- atomic
- barrier
- tensor/specialized unit
- FP16
- normal ALU

Verify preserved fields:

- `op`
- `sp_op`
- `memory_op`
- `cache_op`
- `space`
- latency
- initiation interval
- active mask
- special flags

## Ownership/Lifetime Changes

Recommend ASan/LSan or Valgrind when available. Check:

- leaks
- use-after-free
- double free
- scheduler stalls
- dual-issue/decode scenarios if relevant
- repeated construction/destruction if simulator object ownership changes

## Config Parsing Changes

Test:

- valid config strings
- defaults
- public option names
- printed config output
- bool flags with and without explicit values
- duplicate option names if registration order is touched
- malformed strings only if behavior intentionally changes

Preserve compatibility unless the user explicitly approves a behavior change.

## Stats/Reporting Changes

Compare:

- output labels
- output order
- output values
- sampling timing
- reset timing
- visualizer/power/stat side effects
- compatibility with existing scripts

## Failure Signs

Treat these as likely behavior changes:

- different kernel count
- different total simulated instructions
- different total cycles or IPC
- changed stat labels/order
- changed config printout
- changed warning/error text in compatibility paths
- new simulator warnings, asserts, aborts, or deadlocks
- changed trace parser stream position or cleanup behavior
- sanitizer findings in touched ownership paths
