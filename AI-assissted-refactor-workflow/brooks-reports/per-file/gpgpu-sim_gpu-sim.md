# Brooks Review Report: gpgpu-sim gpu-sim

## 1. Scope

Inspected files:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.h`: declares `gpgpu_sim_config`, `gpgpu_sim`, `exec_gpgpu_sim`, and `sst_gpgpu_sim`; exposes simulator lifecycle, kernel scheduling, stats, cache-mode changes, clock-domain state, memory/interconnect pointers, public counters, and SST integration hooks.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc`: implements simulator option registration, kernel launch/selection/completion, simulator construction/init, normal and SST cycle loops, active-state checks, stats printing, cache configuration changes, memory-copy fast paths, and debugging/visualizer integration.

Brief call-site inspection:

- `gpu-simulator/gpgpu-sim/src/stream_manager.cc`: queries `get_running_kernels`, calls `stop_all_running_kernels`, drains finished kernels, and prints per-stream stats.
- `gpu-simulator/gpgpu-sim/src/cuda-sim/cuda-sim.cc`: reaches through `gpgpu_ctx->the_gpgpusim->g_the_gpu->getShaderCoreConfig()` for functional simulation and checkpoint-related limits.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/visualizer.cc`: implements `gpgpu_sim::visualizer_printstat`, consuming simulator config, memory partitions, shader stats, memory stats, power stats, and global cycle counters.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/l2cache.cc`, `shader.cc`, and interconnect wrapper APIs are important indirect collaborators because `gpu-sim.cc` drives their cycle, stats, flush, and status transitions.

## 2. Responsibility Summary

`gpu-sim` appears to own the top-level timing simulator orchestration. It wires together shader clusters, memory partitions, interconnect, runtime configuration, kernel residency, clock-domain advancement, per-cycle simulation phases, global counters, output statistics, visualizer/power integration, and SST-specific execution.

The module is therefore both a composition root and a hot-path scheduler. That makes it a high-risk refactor target: many local details are observable as timing, statistics, trace text, deadlock detection, power-model input, or stream/kernel lifecycle behavior. The safest future work is to separate named phases and ownership boundaries without changing phase order or printed/statistical compatibility.

## 3. Main Findings

### Finding 1: Top-level simulator class has too many reasons to change

- Issue name: `gpgpu_sim` is a god object for orchestration, stats, memory, kernels, clocks, and debug output
- Category: mixed responsibilities / cognitive overload / change propagation
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpgpu_sim` in `gpu-sim.h` lines 576-809 exposes kernel lifecycle, cycle control, stats printing, memory and shader configuration accessors, visualizer/debug helpers, cache config mutation, public counters, checkpoint/functional-sim flags, and raw simulator component pointers. `gpgpu_sim::gpgpu_sim` in `gpu-sim.cc` lines 974-1056 allocates stats, memory partitions, interconnect, power state, kernel slots, and multiple global counters.
- Symptom: The same class is responsible for owning simulator components, coordinating per-cycle hardware phases, managing kernel residency, formatting user-visible reports, handling debug/visualizer behavior, and exposing internal configuration to functional simulation.
- Consequence: A future change to stats, kernel scheduling, SST integration, cache preferences, or memory topology can require edits in this one class and can accidentally affect unrelated simulator behavior. The wide public surface also makes it hard to know which fields are stable contracts versus internal implementation.
- Suggested remedy: Later, split by responsibility in very small steps: first document and group lifecycle/kernel/stats/cycle/config responsibilities, then extract private helpers for existing phases before extracting new classes. Avoid broad class decomposition until characterization exists for cycle order and printed stats.
- Validation if refactored later: Golden-compare kernel launch/completion order, cycle counts, active-state behavior, printed stats, visualizer output, power-model inputs, and stream-manager completion behavior across normal and SST modes.
- Skill rule to extract: Treat simulator root objects as compatibility surfaces; refactor by naming existing phases and preserving observable output before moving ownership into new modules.

### Finding 2: `gpgpu_sim::cycle` is a long, order-sensitive hardware pipeline

- Issue name: Normal cycle loop mixes clock scheduling, hardware movement, stats, cache flushing, liveness, power, and runtime launches
- Category: cognitive overload / long function / hidden ordering dependencies / fragile stat handling
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpgpu_sim::cycle` in `gpu-sim.cc` lines 1973-2215 calls `next_clock_domain`, cluster ICNT cycles, memory-to-interconnect return routing, DRAM cycles, L2 admission and cache cycles, interconnect transfer, shader core cycles, occupancy sampling, AccelWattch/McPAT hooks, CTA issue, kernel launch latency decrement, L1/L2 flush logic, liveness reporting, visualizer/stats sampling, deadlock detection, snapshots, spill logs, and device-runtime kernel launches.
- Symptom: A maintainer must preserve many phase relationships in one routine: when cycle counters increment, when memory requests enter/leave interconnect, when stats are sampled, when blocks are issued, and when device-side kernels launch.
- Consequence: Moving a line for readability can change simulator semantics even if compilation succeeds. For example, changing the order of `icnt_transfer`, `cache_cycle`, `core_cycle`, `issue_block2core`, or stats sampling can alter stalls, request timestamps, occupancy, deadlock detection, and output metrics.
- Suggested remedy: Later, extract private phase helpers that map exactly to the existing ordering: clock-domain selection, shader ICNT receive, memory response injection, DRAM advance, L2/subpartition advance, ICNT transfer, shader core advance, power/stat sampling, cache flush checks, and runtime hooks. Keep the first pass side-effect-preserving.
- Validation if refactored later: Compare per-cycle traces where available, final stats, `mem_fetch` status timestamps, interconnect packet counts, CTA issue counts, cache flush behavior, and device-runtime launch order before/after.
- Skill rule to extract: In top-level simulator cycle loops, phase order is behavior; helper extraction is safe only when each helper preserves the old side effects and call position exactly.

### Finding 3: Normal and SST modes duplicate similar lifecycle and stats logic with semantic drift

- Issue name: SST specialization copies active/cycle/reporting behavior instead of sharing a narrow mode policy
- Category: duplicated logic / duplicated knowledge / change propagation
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpgpu_sim::active` lines 1145-1166 and `sst_gpgpu_sim::active` lines 1170-1187 duplicate max-cycle, max-insn, max-CTA, max-completed-CTA, and deadlock checks, then diverge on memory/interconnect activity. `gpgpu_sim::cycle` lines 1973-2215 and `sst_gpgpu_sim::SST_cycle` lines 2314-2407 both advance shader cores, update power/cache stats, increment `gpu_sim_cycle`, run visualizer/runtime stats, detect deadlock, snapshot, spill logs, and launch device kernels, with different thresholds and missing or changed details.
- Symptom: The SST path is a copied variant of the normal path with several intentional differences mixed together with accidental duplication. The shared concepts are not named as shared phases.
- Consequence: Fixes to liveness reporting, deadlock thresholds, runtime stat handling, power hooks, device-kernel launch ordering, or occupancy accounting can land in one mode and not the other. Conversely, a cleanup may accidentally erase an SST-specific semantic difference.
- Suggested remedy: Later, extract shared checks and shared stat/runtime hooks behind helpers that both modes call, while leaving memory-system-specific phases separate. Before changing code, document which differences are intentional: SST external memory ownership, no interconnect/memory busy check in `active`, and SST reply-buffer behavior.
- Validation if refactored later: Run equivalent normal and SST-mode characterization where possible; compare max-limit stopping behavior, deadlock behavior, stats sample cadence, visualizer calls, device-runtime launches, and cluster-cycle counts.
- Skill rule to extract: When a simulator mode forks a cycle loop, first classify each difference as intentional mode policy or accidental duplication before sharing code.

### Finding 4: Configuration registration and initialization encode cross-subsystem knowledge in one place

- Issue name: `gpgpu_sim_config` registers simulator, functional, device-runtime, trace, visualizer, power, shader, and memory options together
- Category: fragile config/stat/trace handling / dependency disorder / mixed responsibilities
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpgpu_sim_config::reg_options` in `gpu-sim.cc` lines 670-778 calls `gpgpu_functional_sim_config`, shader config, memory config, power config, then registers timing limits, runtime stats, liveness, compute capability, cache flush, deadlock, PTX functional-sim flags, clock domains, control-flow logs, visualizer, device limits, trace globals, stats options, and device-runtime CDP/latency settings. `gpgpu_sim_config::init` in `gpu-sim.h` lines 418-445 parses runtime stats, initializes shader/memory/power/trace, clock domains, and manufactures a visualizer filename.
- Symptom: A single config object knows about many subsystems and mutates global/static trace and PTX state as part of initialization. Several options are raw `char *` strings parsed later with `sscanf` and no local validation path.
- Consequence: Adding or changing one option can have surprising effects across functional simulation, traces, visualizer output, device runtime, power simulation, and timing limits. Invalid or malformed config strings can propagate silently into frequencies, runtime-stat flags, or output names.
- Suggested remedy: Later, split option registration into named private sections or subsystem-owned registration methods while preserving option names/defaults exactly. Add validation wrappers for parsed strings only after golden config tests exist.
- Validation if refactored later: Compare parsed config values, default option output, trace enablement, visualizer filename behavior, clock-domain frequencies/periods, runtime-stat sampling, and existing config-file compatibility.
- Skill rule to extract: Simulator option names and defaults are public API; refactor config registration by ownership sections first, and treat string parsing/output names as compatibility behavior.

### Finding 5: Raw ownership and lifetime are unclear for major simulator components

- Issue name: `gpgpu_sim` allocates core simulator objects manually without a visible destructor contract
- Category: unclear ownership/lifetime / dependency disorder
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `gpgpu_sim::gpgpu_sim` lines 974-1056 allocates `shader_core_stats`, `memory_stats_t`, `average_pipeline_duty_cycle`, `active_sms`, `power_stat_t`, `memory_partition_unit` arrays, `memory_sub_partition` arrays, and interconnect state. `exec_gpgpu_sim::createSIMTCluster` lines 956-963 and `sst_gpgpu_sim::createSIMTCluster` lines 965-972 allocate cluster arrays and cluster objects. Local search found no `~gpgpu_sim`, `~exec_gpgpu_sim`, or `~sst_gpgpu_sim` cleanup in the inspected files.
- Symptom: Ownership is implicit in raw pointers and constructor sequencing. Some collaborators are only allocated in non-SST mode, while later methods such as stats printing and visualizer code can assume memory partitions exist unless mode-specific guards are respected.
- Consequence: Repeated construction/destruction, embedded use, tests, or future mode refactors risk leaks, stale pointers, or mode-specific null dereferences. Maintainers also lack a clear map of which object owns clusters, partitions, stats, power wrappers, and interconnect lifetime.
- Suggested remedy: Later, add an ownership map before changing code. A safe first code refactor would add explicit cleanup or RAII containers for arrays and stats objects in small, mode-aware steps, preserving construction order and conditional SST behavior.
- Validation if refactored later: Run repeated simulator create/destroy tests under ASAN/Valgrind if available; compare normal and SST initialization, visualizer/stat printing, and interconnect setup/teardown behavior.
- Skill rule to extract: Before replacing raw simulator pointers, document ownership and mode-specific allocation conditions; cleanup changes must be validated in every simulator construction mode.

### Finding 6: Statistics and text output are interleaved with simulation state

- Issue name: `gpu_print_stat` is a large report generator that reaches through many subsystems
- Category: fragile stat/trace handling / cognitive overload / duplicated knowledge
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpgpu_sim::gpu_print_stat` in `gpu-sim.cc` lines 1449-1643 prints kernel info, cycle/instruction counters, IPC, occupancy, device runtime limits, congestion counters, partition parallelism, L2 bandwidth, elapsed-time rate, shader cache stats, scheduler stats, shader stats, power stats, memory latency stats, memory partition stats, L2 stats, control-flow logs, PTX instruction classification, interconnect packet counts, and time vectors, then clears executed-kernel info.
- Symptom: Reporting code computes metrics, pulls data from many objects, controls power-model reset/print behavior, conditionally spills logs, and mutates simulator state (`clear_executed_kernel_info`) as part of printing.
- Consequence: A change intended only to format output can alter power-stat reset timing, kernel-info lifetime, visualizer/log behavior, or downstream scripts that parse exact field names. Duplicated formulas such as total cycle/instruction and partition-utilization denominators also create drift risk.
- Suggested remedy: Later, introduce a stats snapshot boundary in stages: first group existing print sections into private helpers without changing text, then snapshot stable metric values before formatting. Preserve exact field names and ordering until consumers are identified.
- Validation if refactored later: Golden-compare stdout stats, AccelWattch outputs, L2/cache breakdowns, PTX classification output, visualizer logs, time-vector output, and post-print executed-kernel vectors.
- Skill rule to extract: In simulator reports, printing is behavior; preserve field names, order, reset timing, and side effects when extracting stats helpers.

### Finding 7: Kernel lifecycle state is spread across several structures and implicit ordering assumptions

- Issue name: Kernel residency, timing, stream completion, and executed-kernel reporting are managed by loosely coupled containers
- Category: hidden ordering dependencies / change propagation / unclear ownership
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `launch` lines 796-835 inserts `gpu_kernel_time` entries and fills the first empty `m_running_kernels` slot. `select_kernel` lines 879-914 rotates `m_last_issued_kernel`, assigns `start_cycle`, and records executed kernel names/uids. `set_kernel_done` lines 927-943 updates `last_uid`, `last_streamID`, `gpu_kernel_time`, `m_finished_kernel`, `kernel->end_cycle`, and clears the running slot. `finished_kernel` lines 917-925 pops only UIDs while using `last_streamID` as side-band state. `stream_manager::stop_all_running_kernels` reads a copy from `get_running_kernels`, calls `stop_all_running_kernels`, drains completions, and then prints stats per stream.
- Symptom: One kernel completion is represented in multiple places: pointer slots, finished UID queue, side-band last stream/UID fields, per-stream timing maps, kernel object fields, and executed-kernel vectors for reporting.
- Consequence: Changing launch/completion order or container semantics can break stream-manager cleanup, per-stream stats attribution, or kernel timing output without an obvious compile-time signal. Copy-returning `get_running_kernels` also hides whether callers are observing a snapshot or live scheduler state.
- Suggested remedy: Later, create a small internal kernel lifecycle helper or at least private methods for "record launch", "record first issue", and "record completion" that update all related structures together. Preserve the current UID/stream side-band behavior until stream-manager contracts are mapped.
- Validation if refactored later: Test multiple concurrent kernels, repeated stream IDs, stop-all behavior, CDP/device kernels, per-stream stat printing, `gpu_kernel_time` start/end cycles, and executed-kernel report clearing.
- Skill rule to extract: When lifecycle state is mirrored across containers, centralize updates before changing data structures; validate both scheduler behavior and reporting side effects.

### Finding 8: Cache reconfiguration mutates shared config and live cluster state

- Issue name: Kernel-specific cache preference changes reinitialize L1D config and invalidate caches from the GPU root
- Category: hidden ordering dependencies / fragile config handling / dependency disorder
- Risk level: medium
- Refactor suitability: avoid
- Evidence with file/function/class names: `set_cache_config`, `get_cache_config`, `has_special_cache_config`, and `change_cache_config` in `gpu-sim.cc` lines 1354-1434 store per-kernel `FuncCache` choices, compare against `m_shader_config->m_L1D_config.get_cache_status`, invalidate all cluster caches on changes, re-run `m_L1D_config.init` with alternate config strings, and mutate `gpgpu_shmem_size`.
- Symptom: The GPU-level kernel scheduler directly changes shader cache configuration and shared-memory sizing between kernels, with cache invalidation as an embedded side effect.
- Consequence: Refactoring this as a simple config lookup would miss that it changes live hardware state. Reordering it relative to kernel issue/completion can change cache contents, shared-memory availability, and stats.
- Suggested remedy: Avoid broad refactors initially. Later, document the cache-mode transition contract and extract only a narrow helper for "apply cache preference and invalidate if changed" while keeping mutation timing unchanged.
- Validation if refactored later: Compare runs using `FuncCachePreferNone`, `FuncCachePreferL1`, and `FuncCachePreferShared`; verify cache invalidation messages, L1D config strings, shared-memory sizes, kernel occupancy, and cache stats.
- Skill rule to extract: Treat runtime config mutation as simulator state transition, not metadata; preserve when invalidation and resource-size changes occur.

### Finding 9: Public counters and friend access make stats/state ownership hard to enforce

- Issue name: Many simulator counters are public mutable fields rather than owned behind methods
- Category: dependency disorder / duplicated knowledge / change propagation
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpu-sim.h` lines 744-778 exposes `gpu_sim_insn`, `gpu_tot_sim_insn`, occupancy, `gpu_kernel_time`, aggregate cache stats, congestion counters, partition parallelism counters, and reply/request counters publicly. `gpgpu_sim_config` grants `friend class gpgpu_sim` and `friend class sst_gpgpu_sim` at line 522, allowing direct access to private config internals. `visualizer.cc` and other simulator components consume these counters as observable state.
- Symptom: Internal counters double as cross-module API. There is no clear boundary between "owned by the GPU cycle loop", "updated by shader/memory components", and "read for reporting".
- Consequence: Encapsulation changes can cause broad compile failures or subtle behavior changes if external modules were depending on direct mutation or exact timing of counter updates. Adding new stats may repeat existing totals/current-window patterns inconsistently.
- Suggested remedy: Later, search every public counter use and classify each field as externally mutated, externally read, or only locally used. Encapsulate one field group at a time behind accessors or stat-recording methods after golden output exists.
- Validation if refactored later: Full simulator compile plus stat golden comparisons; specifically verify current-window versus total counters and power/visualizer consumers.
- Skill rule to extract: Public simulator counters are de facto API; encapsulate them only after call-site classification and stats-output characterization.

### Finding 10: Error handling and debug exits are embedded in operational paths

- Issue name: `abort`, `assert`, `exit`, `raise`, and inline diagnostics are mixed into lifecycle and cycle logic
- Category: cognitive overload / hidden ordering dependencies / fragile trace handling
- Risk level: low
- Refactor suitability: maybe
- Evidence with file/function/class names: `launch` lines 813-825 prints CTA-size diagnostics and calls `abort`; `deadlock_check` lines 1279-1323 prints multi-subsystem state and aborts; `cycle` line 2094 raises `SIGTRAP` for single-step debug; `visualizer_printstat` in `visualizer.cc` exits on failed `gzopen`; `SST_gpgpusim_numcores_equal_check` lines 2302-2312 asserts with a diagnostic string.
- Symptom: Fatal behavior, debug breakpoints, and user-facing diagnostics are scattered through simulator operations rather than isolated behind a failure/reporting policy.
- Consequence: Refactors that move or wrap these paths can change diagnostics, debugger behavior, or termination timing. Tests and scripts may also implicitly depend on these exact failure modes.
- Suggested remedy: Later, catalog fatal paths and debug hooks before introducing any shared error helper. Preserve message text and termination type unless the refactor explicitly updates compatibility expectations.
- Validation if refactored later: Exercise CTA too-large launch, deadlock detection, visualizer-open failure, SST core-count mismatch, and `g_single_step`; compare messages and termination behavior.
- Skill rule to extract: Fatal simulator diagnostics are compatibility behavior; centralize only after preserving message text, signal/abort/exit type, and trigger timing.

## 4. Cross-File Dependencies

- `stream_manager.cc` owns stream-level kernel cleanup and depends on `gpgpu_sim::get_running_kernels`, `stop_all_running_kernels`, `finished_kernel`, `set_kernel_done`, and `print_stats` semantics.
- `cuda-sim.cc` functional simulation depends on `gpgpu_sim::getShaderCoreConfig` and global access through `gpgpu_ctx->the_gpgpusim->g_the_gpu` for warp size, shader resources, checkpoint options, and functional kernel execution.
- `shader.cc` and shader cluster classes are driven by `m_cluster[i]->icnt_cycle`, `core_cycle`, `issue_block2core`, `cache_invalidate`, cache-stat collection, occupancy collection, and pipeline debug output.
- `l2cache.cc` and memory partition/subpartition classes are driven by `simple_dram_model_cycle`, `dram_cycle`, `top/pop/push`, `cache_cycle`, `flushL2`, memory stats, visualizer printing, and memory-copy fast paths.
- `icnt_wrapper` APIs (`icnt_create`, `icnt_init`, `icnt_pop`, `icnt_push`, `icnt_transfer`, `icnt_busy`, `icnt_display_stats`) are called directly from the GPU root and depend on shader/memory topology from config.
- `visualizer.cc` implements a `gpgpu_sim` method and reads simulator config, counters, memory partitions, shader stats, memory stats, and power stats.
- AccelWattch/McPAT hooks (`init_mcpat`, `mcpat_cycle`, `calculate_hw_mcpat`, `mcpat_reset_perf_count`) are called from init, cycle, and stats paths with simulator counters and config.
- `Trace` globals are configured in `gpgpu_sim_config::reg_options` and initialized in `gpgpu_sim_config::init`; shader/L2 trace macros depend on those static settings.
- `device_runtime` CDP state is configured through `gpgpu_sim_config::reg_options` and invoked each cycle through `launch_one_device_kernel`.
- `gpu-cache` configuration is mutated by `change_cache_config`, coupling kernel cache preferences to shader L1D config and shared-memory sizing.

## 5. Recommended Future Refactor Actions

1. Add characterization runs for normal and SST modes before touching `cycle`, `active`, stats printing, or kernel lifecycle code.
2. Split `gpgpu_sim::cycle` into private phase helpers that preserve exact phase order and side effects.
3. Extract shared max-limit/deadlock checks from `gpgpu_sim::active` and `sst_gpgpu_sim::active`, leaving memory/interconnect activity policy mode-specific.
4. Document intentional differences between normal `cycle` and `SST_cycle`, then share only the identical liveness/stat/runtime hooks.
5. Group `gpgpu_sim_config::reg_options` into subsystem-labeled private registration helpers without changing option names, defaults, or targets.
6. Create an ownership map for clusters, memory partitions, subpartitions, stats, power wrappers, interconnect, and raw arrays before introducing destructors or RAII.
7. Extract `gpu_print_stat` sections into output-preserving helpers, then introduce a stats snapshot only after stdout/visualizer/power golden output exists.
8. Centralize kernel lifecycle updates into private methods for launch, first issue, completion, and report clearing.
9. Treat cache preference changes as explicit state transitions; document invalidation and shared-memory-size mutation timing before refactoring.
10. Classify public counters by external read/write usage before encapsulating any field group.

## 6. Do-Not-Touch Notes

- Do not reorder phases inside `gpgpu_sim::cycle` or `sst_gpgpu_sim::SST_cycle` casually; request timestamps, stats, stalls, and deadlock detection depend on ordering.
- Do not change when `gpu_sim_cycle` increments relative to core/memory/interconnect work without full timing validation.
- Do not alter `mem_fetch::set_return_timestamp`, `set_status`, interconnect push/pop order, or subpartition push/cache-cycle order as a readability cleanup.
- Do not change printed stat field names, ordering, or reset timing in `gpu_print_stat` unless downstream parser compatibility is checked.
- Do not treat visualizer, trace, power, and liveness output as nonfunctional; Accel-Sim workflows may compare those outputs.
- Do not merge normal and SST cycle loops until each behavioral difference is documented and covered by characterization.
- Do not change runtime cache preference application timing or remove cache invalidation on cache-mode change without cache/stat validation.
- Do not encapsulate public counters in one sweep; many are likely de facto APIs for shader, memory, visualizer, power, and stream-manager code.
- Do not add destructor/RAII cleanup without preserving SST versus non-SST allocation conditions and interconnect lifetime assumptions.
- Do not replace `abort`, `assert`, `exit`, or debug traps with a generic error path unless tests/scripts can tolerate changed termination behavior.
