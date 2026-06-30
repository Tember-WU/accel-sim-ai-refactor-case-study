# Brooks Review Report: gpgpu-sim shader core

## 1. Scope

Inspected files:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.h`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`

These files define and implement the shader core timing model: warp state, shader core pipeline stages, scheduler policies, operand collector/register file logic, shader stats, memory fetch interfaces, SIMT core clusters, and parts of load/store and function-unit execution.

No `.brooks-lint.yaml` config was found at the project root. This is a read-only Brooks review; no source files were modified.

## 2. Responsibility Summary

This module appears to own the central SIMT shader execution loop. It coordinates per-cycle stage ordering (`writeback`, `execute`, `read_operands`, `issue`, `decode`, `fetch`), allocates and wires shader-core subcomponents, performs scheduler arbitration, tracks warp lifetime and barriers, records many power/performance stats, and bridges shader cores to instruction cache, load/store, interconnect, and cluster-level CTA issue.

The practical boundary is much broader than "shader core": the pair also contains scheduler implementations, memory-interface adapters, stats formatting, operand collector internals, barrier management, and cluster orchestration. That breadth makes it a high-change-propagation file.

## 3. Main Findings

### Finding 1: Monolithic shader module owns too many reasons to change

- Issue name: Shader core as subsystem bundle
- Category: Mixed responsibilities / change propagation / cognitive overload
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `shader.h` declares `scheduler_unit` and concrete schedulers near lines 377-638, `shader_core_ctx` at lines 2060-2580, `simt_core_cluster` later in the same header, and memory-interface classes near the end. `shader.cc` implements core pipeline construction, scheduling, stats printing, load/store unit methods, barrier set methods, cluster methods, and memory-interface behavior in one translation unit.
- Symptom: One source/header pair contains several architectural roles that change for different reasons: pipeline layout, scheduler policy, instruction issue, cache/interconnect behavior, stats/visualizer output, barrier semantics, and cluster CTA dispatch.
- Consequence: Changes such as adding a new execution unit, adding a stat, changing scheduler policy, or touching interconnect behavior all require understanding and recompiling the same large module. This increases review burden and makes accidental timing-model regressions more likely.
- Suggested remedy: In a future refactor, extract behavior along existing conceptual boundaries rather than inventing new abstractions: scheduler policy/factory, shader pipeline construction, shader stats reporting, memory interfaces, and cluster orchestration. Keep `shader_core_ctx` as the orchestrator until characterization tests exist.
- Validation if refactored later: Run representative execution-driven and trace-driven workloads and compare per-kernel instruction counts, warp issue distributions, cache stats, barrier behavior, and cycle counts before/after.
- Skill rule to extract: When one Accel-Sim file owns pipeline control, config parsing, stats formatting, and interconnect behavior, flag it as high change-propagation risk and recommend boundary extraction only behind characterization tests.

### Finding 2: Scheduler construction duplicates unit wiring knowledge

- Issue name: Repeated scheduler constructor dependency list
- Category: Duplicated knowledge / dependency disorder
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `scheduler_unit` has a long constructor parameter list in `shader.h` lines 380-386 and stores direct pointers/references to scoreboard, SIMT stacks, warp vector, and every dispatch register at lines 472-486. `shader_core_ctx::create_schedulers()` repeats the same dependency bundle for every scheduler case in `shader.cc` lines 207-255.
- Symptom: Every concrete scheduler creation repeats the same large set of dependencies, with only scheduler type and optional config string differing.
- Consequence: Adding a new scheduler dependency or execution pipeline register creates shotgun-surgery risk across every switch case and every concrete scheduler constructor. It also makes the scheduler interface shallow: callers must know too much about shader internals.
- Suggested remedy: Introduce a small scheduler construction context or factory owned by `shader_core_ctx` that packages the stable dependency set. Convert concrete scheduler constructors one at a time to accept that context.
- Validation if refactored later: Compare scheduler selection for `lrr`, `gto`, `rrr`, `old`, `two_level_active`, and `warp_limiting`; verify supervised warp distribution and issue counts remain identical.
- Skill rule to extract: Flag repeated constructor argument bundles across scheduler variants as duplicated wiring knowledge; prefer a context object only when it reduces repeated dependency lists without changing scheduler semantics.

### Finding 3: Issue arbitration mixes policy, hazards, execution-unit mapping, CDP delay, and stats

- Issue name: Scheduler cycle does five jobs
- Category: Long function / cognitive overload / mixed responsibilities
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `scheduler_unit::cycle()` spans `shader.cc` lines 1260-1567. It orders warps, handles control hazards, checks scoreboard state, maps opcodes to MEM/SP/INT/DP/SFU/TENSOR/SPECIALIZED units, enforces dual-issue constraints, handles CDP latency state, updates issue stats, and updates round-robin state.
- Symptom: A single scheduling routine contains deeply nested timing-model rules and architecture-specific dispatch decisions. The in-code comment at line 1361 explicitly says "This code need to be refactored."
- Consequence: Adding a new opcode class or execution unit risks changing issue eligibility, dual-issue behavior, CDP timing, and stats in one edit. Reviewers must mentally simulate several independent policies at once.
- Suggested remedy: Extract read-only decision helpers first, such as `can_issue_to_mem`, `select_alu_pipe`, and `record_issue_result`, while preserving the exact issue order and side effects. Avoid moving state mutation until tests lock down cycle-level behavior.
- Validation if refactored later: Use trace comparisons for single-issue and dual-issue configs, SP/INT split configs, DP-on-SFU fallback, tensor core, specialized units, and CDP latency cases.
- Skill rule to extract: Treat long scheduler loops that combine hazard checks, execution-unit selection, and stats updates as high-risk refactor targets; extract pure decision helpers before moving stateful issue behavior.

### Finding 4: Fragile DEPBAR/LDGSTS state is spread across warp fields and issue/writeback paths

- Issue name: Barrier bookkeeping by public warp fields
- Category: Unclear ownership/lifetime / hidden ordering dependency / fragile trace handling
- Risk level: high
- Refactor suitability: avoid initially
- Evidence with file/function/class names: `shd_warp_t` exposes LDGDEPBAR fields publicly in `shader.h` lines 323-333. `reset()` and `init()` duplicate initialization in lines 125-141 and 157-173. `shader_core_ctx::issue_warp()` mutates the buffer and waiting state in `shader.cc` lines 1055-1121. `shader_core_ctx::unset_depbar()` scans and marks completion in lines 1866-1907.
- Symptom: The same conceptual state machine is manipulated directly from multiple places using raw vector indices, `pc == -1` as a completion sentinel, `goto` exits, and comments referencing trace-driven setup.
- Consequence: A small change to issue timing, writeback timing, active masks, or trace parsing can leave a warp stuck waiting or released too early. The ownership boundary for "which LDGSTS group is complete" is not explicit.
- Suggested remedy: Do not start with broad cleanup. First isolate the current LDGDEPBAR/DEPBAR state transitions behind a tiny `shd_warp_t` method set or helper with identical storage and sentinels; only then consider replacing sentinel-based state with an explicit status value.
- Validation if refactored later: Run trace-driven tests that include LDGSTS, LDGDEPBAR, DEPBAR groups, zero active masks, repeated PC/address cases, and writeback completion ordering.
- Skill rule to extract: When trace-dependent synchronization uses public mutable fields plus sentinel values across issue and writeback, classify as fragile ordering dependency and mark broad refactor as avoid until characterized.

### Finding 5: Stats and power accounting duplicate formulas across many inline methods

- Issue name: Repeated active-lane accounting
- Category: Duplicated logic / fragile stat handling
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `shader_core_ctx` defines many inline `inc*stat` methods in `shader.h` lines 2147-2388. Most repeat the same branch on `m_config->gpgpu_clock_gated_lanes`, add active-lane or inactive-lane adjusted latency to one stat array, then update `m_active_exu_threads` and `m_active_exu_warps`.
- Symptom: The same power/stat formula is copied for ALU, IMUL, FP, DP, SFU-like, tensor, texture, and memory categories with small differences in target counter and inactive-lane helper.
- Consequence: Future stat additions or clock-gating changes can drift silently. One category can use the wrong inactive-lane helper or forget common active-execution updates, producing inconsistent power-model inputs.
- Suggested remedy: Extract a narrow helper that accepts the target counter and inactive-lane policy, then migrate one stat family at a time. Keep public method names stable for existing callers.
- Validation if refactored later: Compare all `m_num_*_acesses`, `m_active_exu_threads`, and `m_active_exu_warps` counters on workloads covering SP, INT, FP, DP, SFU, tensor, texture, and memory instructions with clock gating both enabled and disabled.
- Skill rule to extract: Flag repeated stat-counter formulas with config branches as duplicated knowledge; recommend helper extraction only with before/after counter comparisons.

### Finding 6: Pipeline/component creation has hidden ordering requirements

- Issue name: Constructor choreography across create methods
- Category: Hidden ordering dependencies / unclear lifetime
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `exec_shader_core_ctx` calls `create_front_pipeline()`, `create_shd_warp()`, `create_schedulers()`, and `create_exec_pipeline()` in `shader.h` lines 2588-2593. `create_schedulers()` comments that it must occur after all inputs have been initialized in `shader.cc` lines 188-193. `create_front_pipeline()` creates `m_icnt`, `m_mem_fetch_allocator`, and `m_L1I` in lines 165-185; `create_exec_pipeline()` later constructs `m_ldst_unit` using those members around lines 452-453.
- Symptom: Correct initialization depends on a specific sequence spread between a derived-class constructor and several protected methods. The dependency is documented as a comment rather than enforced by type or ownership structure.
- Consequence: Reordering or splitting initialization during future refactors can create partially initialized schedulers, invalid register-set pointers, or load/store units bound to missing memory interfaces.
- Suggested remedy: Preserve the current order initially. Later, replace the sequence with an explicit construction phase object or smaller private methods whose names encode dependencies, such as `create_pipeline_registers_before_schedulers` and `create_memory_interfaces_before_ldst`.
- Validation if refactored later: Add assertions or construction tests that schedulers have supervised warps, all pipeline register pointers are valid, and `m_ldst_unit`, `m_L1I`, `m_icnt`, and `m_mem_fetch_allocator` are initialized before the first `cycle()`.
- Skill rule to extract: If constructors rely on comments saying one creation step must follow another, flag hidden ordering dependency and preserve sequence during any extraction.

### Finding 7: Fetch path combines warp reclamation, instruction-cache access, and memory-fetch allocation

- Issue name: Fetch does lifecycle cleanup and cache request construction
- Category: Mixed responsibilities / long function / change propagation
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `shader_core_ctx::fetch()` in `shader.cc` lines 925-1027 handles L1I fill responses, warp completion/reclamation, CTA thread exit registration, instruction fetch sizing, direct `mem_fetch` construction, cache access, miss/pending state, and fetch-buffer updates.
- Symptom: Fetching the next instruction also owns warp exit side effects and bypasses `m_mem_fetch_allocator` with a TODO at lines 989-990.
- Consequence: Changes to instruction-cache packet creation, warp exit semantics, or fetch scheduling can interact unexpectedly. The duplicated/bypassed allocation path can drift from other shader memory-fetch construction.
- Suggested remedy: Extract the warp-reclamation block and instruction-fetch request construction into private helpers without changing call order. Evaluate replacing direct `new mem_fetch` with the existing allocator only after validating packet fields exactly.
- Validation if refactored later: Compare instruction cache access counts, `imiss_pending` transitions, `m_last_warp_fetched`, CTA completion, and generated `mem_fetch` fields for hit, miss, reservation-fail, and perfect-inst-cache paths.
- Skill rule to extract: Flag methods that mix lifecycle cleanup with cache request construction; split by side-effect domain before changing allocation mechanisms.

## 4. Cross-File Dependencies

- `shader.cc` includes execution, CUDA-sim, memory, interconnect, visualizer, and trace headers: `cuda-sim.h`, `ptx_sim.h`, `gpu-sim.h`, `dram.h`, `icnt_wrapper.h`, `mem_fetch.h`, `mem_latency_stat.h`, `shader_trace.h`, `stat-tool.h`, `traffic_breakdown.h`, and `visualizer.h`.
- `shader_core_ctx` depends on `core_t`, `kernel_info_t`, `ptx_thread_info`, `gpgpu_sim`, `memory_config`, `shader_core_config`, `Scoreboard`, `simt_stack`, `register_set`, `barrier_set_t`, `ldst_unit`, `simd_function_unit`, `read_only_cache`, and `mem_fetch_interface`.
- Scheduler classes depend intimately on `shader_core_ctx` internals through friendship and direct member access, especially `m_config`, pipeline register sets, `m_scoreboard`, `m_warp`, and stats.
- `simt_core_cluster` owns arrays of shader cores and calls `cycle()`, `issue_block2core()`, cache flush/invalidate, and interconnect injection paths.
- Trace-sensitive DEPBAR/LDGSTS behavior depends on instruction fields populated outside this file, with comments indicating `m_depbar_group_no` is set in `trace_driven.cc`.
- Power/stat consumers include `power_stat_t` via friendship in `shader_core_stats`; visualizer output reads shader stats directly.

## 5. Recommended Future Refactor Actions

1. Add characterization coverage or golden-output comparisons around shader cycle counts, issue distributions, cache stats, barrier behavior, and power counters before changing this module.
2. Extract a scheduler construction context to remove duplicated constructor wiring in `create_schedulers()`.
3. Split pure execution-unit selection decisions out of `scheduler_unit::cycle()` while preserving the loop and mutation order.
4. Encapsulate LDGDEPBAR/DEPBAR state behind `shd_warp_t` methods before replacing sentinels or changing data structures.
5. Extract stat increment helpers for repeated clock-gating and inactive-lane formulas.
6. Split `fetch()` into warp reclamation and instruction-fetch request helpers; defer allocator unification until `mem_fetch` fields are compared exactly.
7. Document or enforce the construction order among front pipeline, warps, schedulers, and exec pipeline before moving code into separate files.

## 6. Do-Not-Touch Notes

- Do not casually change `shader_core_ctx::cycle()` stage order: `writeback`, `execute`, `read_operands`, `issue`, then repeated `decode`/`fetch`.
- Do not change scheduler ordering, dual-issue constraints, or `m_last_supervised_issued` behavior without golden comparisons.
- Do not replace DEPBAR/LDGSTS `pc == -1` sentinel behavior without trace-driven validation.
- Do not alter `m_active_warps`, `m_not_completed`, CTA thread exit, or `done_exit` transitions without checking CTA completion semantics.
- Do not change stat counter names, visualizer output strings, or power-model counters casually; downstream scripts and McPAT/power paths may depend on exact fields.
- Do not reorder pipeline-register creation or scheduler creation without checking pointer stability and sub-core-model assertions.
- Do not change direct `mem_fetch` packet sizes, stream IDs, timestamps, or access types in fetch/memory paths without packet-level comparison.
