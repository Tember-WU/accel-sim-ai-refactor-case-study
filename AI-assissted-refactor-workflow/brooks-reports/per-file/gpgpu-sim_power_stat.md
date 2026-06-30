# Brooks Review Report: gpgpu-sim power_stat

## 1. Scope

Inspected files:

- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/power_stat.h`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/power_stat.cc`

Briefly followed important call sites in:

- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/power_interface.cc`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.h`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`

`power_stat` stores and exposes AccelWattch/GPUWattch power-model activity counters. It bridges live shader/memory statistics into current/previous snapshots, computes sample deltas or aggregate totals, and provides these values to the power interface and simulator cycle code.

## 2. Responsibility Summary

This module appears to own the power-model view of simulator activity. `power_core_stat_t` aliases live per-shader counters from `shader_core_stats` and allocates previous-sample copies. `power_mem_stat_t` tracks shared memory, cache, DRAM, and interconnect counters. `power_stat_t` acts as the facade used by `power_interface.cc`, but it also exposes its internal `pwr_core_stat`, `pwr_mem_stat`, sampling accumulators, and kernel aggregate counters directly to other modules.

The module currently mixes several responsibilities: counter storage, live-stat aliasing, previous/current snapshot management, delta math, aggregate math, text printing, power-interface API surface, and partial reset behavior.

## 3. Main Findings

### Finding 1: Parallel Counter Lists Must Change In Lockstep

- Issue name: Parallel counter inventory duplicated across declaration, binding, allocation, reset, save, print, and query code
- Category: Knowledge duplication / change propagation
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `shader_core_power_stats_pod` declares many counter arrays in `power_stat.h:46`; `power_core_stat_t::init` binds current counters and allocates previous counters in `power_stat.cc:277`; `power_core_stat_t::save_stats` copies them in `power_stat.cc:400`; `power_stat_t::clear` resets a similar list in `power_stat.cc:60`; `power_core_stat_t::print` formats another similar list in `power_stat.cc:204`; public getters repeat per-counter summing logic across `power_stat.h:206-1174`.
- Symptom: Adding or removing one power counter requires remembering every parallel list and every operation that should include it.
- Consequence: A future counter can be declared and bound but not saved, reset, printed, or surfaced to the power model. That creates silent power-stat drift because current and previous samples no longer represent the same counter set.
- Suggested remedy: Introduce a small internal counter descriptor table or typed helper for core counters that centralizes the counter pointer, value type, name, and operations such as bind-current, allocate-previous, save, clear, and sum-delta. Keep the first refactor mechanical and private to `power_stat` before changing public behavior.
- Validation if refactored later: Run representative AccelWattch/GPUWattch traces before and after refactor and compare power trace outputs, sampled deltas, aggregate totals, and printed stats byte-for-byte or within existing floating-point tolerance.
- Skill rule to extract: When a stat module has the same counter inventory repeated in three or more lifecycle operations, flag it as duplicated knowledge and recommend a descriptor-driven inventory before feature work adds more counters.

### Finding 2: Header Contains a Large Inline Query API With Repeated Delta Semantics

- Issue name: Wide inline facade hides repeated sample/aggregate decision logic
- Category: Cognitive overload / duplicated logic
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `power_stat_t` defines dozens of inline getters in `power_stat.h:206-1174`; many accept `bool aggregate_stat` and duplicate the same `CURRENT_STAT_IDX` versus `PREV_STAT_IDX` branching pattern, for example `get_total_inst`, `get_total_int_inst`, `get_regfile_reads`, cache getters, DRAM getters, and interconnect getters.
- Symptom: The public class body is over 1,000 lines, with many small functions that differ only by the selected counter or cache access/status arrays.
- Consequence: Callers and maintainers must inspect implementation details to know whether a getter returns a sample delta, aggregate total, derived hit/miss value, or always-delta value. Inconsistent interpretation of `aggregate_stat` can easily propagate into power calculations.
- Suggested remedy: Move implementation details out of the header and consolidate repeated delta/aggregate summing into named helpers such as `sum_shader_counter`, `sum_memory_counter`, and `cache_stat_delta`. Replace boolean-heavy call sites with named methods or an enum such as `sample_scope::delta` / `sample_scope::aggregate`.
- Validation if refactored later: Compile all power-enabled configurations and compare every value passed from `power_interface.cc` to `gpgpu_sim_wrapper` at a fixed sampling frequency.
- Skill rule to extract: When a header facade exposes many inline methods with the same boolean mode flag, flag cognitive overload and recommend named sampling semantics plus shared helper functions.

### Finding 3: Public Mutable Internals Create Hidden Ownership And Ordering Coupling

- Issue name: `power_stat_t` exposes mutable subobjects and external accumulator pointers
- Category: Dependency disorder / unclear ownership-lifetime
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `power_stat_t` exposes `pwr_core_stat`, `pwr_mem_stat`, `m_average_pipeline_duty_cycle`, and `m_active_sms` publicly in `power_stat.h:1176-1179`; `gpu-sim.cc` writes directly into `pwr_mem_stat` internals during cycle execution around `gpu-sim.cc:2017-2077`; `power_interface.cc` reads and resets `m_active_sms` / `m_average_pipeline_duty_cycle` through `save_stats` and direct pointer reads around `power_interface.cc:70-177`; `power_stat_t::save_stats` resets the external pointers in `power_stat.h:155-160`.
- Symptom: `power_stat_t` is not just a facade; it is also a shared mutable data structure whose internal layout is part of the simulator contract.
- Consequence: Reordering sampling, clearing, cache accumulation, or `save_stats` can change power results even if the public method signatures stay unchanged. The public subobject layout is effectively a de facto API under Hyrum's Law.
- Suggested remedy: Do not make a broad encapsulation change casually. First add narrow methods for the external writes already performed by `gpu-sim.cc` and reads performed by `power_interface.cc`, then migrate callers one cluster of counters at a time while preserving current ordering.
- Validation if refactored later: Add trace-level characterization around a sample boundary: cycle stats are accumulated, power interface reads deltas, `save_stats` snapshots previous values, and average-duty/active-SM accumulators reset exactly once.
- Skill rule to extract: Flag public mutable stat subobjects when external modules write through them during simulator cycles; treat them as hidden ordering dependencies, not simple visibility issues.

### Finding 4: Manual Allocation Without Visible Destruction Or Ownership Policy

- Issue name: Mixed aliasing and allocation make lifetime rules implicit
- Category: Unclear ownership/lifetime
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `power_core_stat_t::init` aliases current counters from `shader_core_stats` in `power_stat.cc:277-319` but allocates previous counters with `calloc` in `power_stat.cc:321-397`; `power_mem_stat_t::init` aliases `shmem_access[CURRENT_STAT_IDX]` but allocates previous and memory/interconnect arrays in `power_stat.cc:112-137`; `power_stat_t` allocates `pwr_core_stat` and `pwr_mem_stat` with `new` in `power_stat.cc:484-486`; no destructor for these classes was visible in the inspected files.
- Symptom: Some arrays are borrowed from `shader_core_stats`, while others are owned by `power_stat`, but the ownership distinction is encoded only by convention.
- Consequence: Future cleanup, reset, or ownership refactors can double-free borrowed arrays, leak owned arrays, or snapshot from freed `shader_core_stats` memory during shutdown/reconfiguration paths.
- Suggested remedy: Document ownership first, then introduce RAII containers only for owned previous-sample arrays. Avoid wrapping borrowed current arrays until the producer/consumer lifetime contract is explicitly stated.
- Validation if refactored later: Run power-enabled startup/shutdown under ASan or Valgrind, and include at least one simulation path that constructs and destroys `gpgpu_sim` with power modeling enabled.
- Skill rule to extract: When `CURRENT` pointers are borrowed and `PREV` pointers are allocated in the same array field, require an ownership note before any memory-management refactor.

### Finding 5: Reset Semantics Are Partial And Easy To Misapply

- Issue name: `clear`, `save_stats`, and per-cycle cache clears reset different subsets
- Category: Fragile stat handling / hidden ordering dependency
- Risk level: medium
- Refactor suitability: avoid until characterized
- Evidence with file/function/class names: `power_stat_t::clear` resets many core counters and only `n_rd`, `n_wr`, and `n_pre` DRAM counters in `power_stat.cc:60-110`; `power_mem_stat_t::save_stats` snapshots all DRAM/interconnect counters in `power_stat.cc:140-167`; `gpu-sim.cc` clears current L2/core cache stats each relevant clock domain around `gpu-sim.cc:2033` and `gpu-sim.cc:2065`; `power_stat_t::save_stats` also resets average pipeline duty and active SM accumulators in `power_stat.h:155-160`.
- Symptom: Different reset operations encode different assumptions about sampling windows, kernel windows, and clock-domain accumulation.
- Consequence: A future maintainer may call `clear` expecting a full reset and leave counters such as `n_cmd`, `n_activity`, `n_nop`, `n_act`, `n_wr_WB`, `n_req`, or interconnect arrays stale. Conversely, broadening `clear` without understanding sample boundaries may erase values still needed by the power interface.
- Suggested remedy: Treat reset behavior as simulator semantics. Before changing it, name the reset scopes explicitly, such as sample snapshot, per-cycle cache accumulation, kernel aggregate reset, and full initialization reset.
- Validation if refactored later: Characterize counter values across a kernel boundary and a power sample boundary, including DRAM command counters, cache stats, active SMs, and pipeline duty cycle.
- Skill rule to extract: Flag stat modules where multiple reset functions clear overlapping but non-identical counter sets; require scope names and characterization before consolidation.

### Finding 6: Power Interface Depends On Raw Cache Status Knowledge

- Issue name: Cache access/status classification is duplicated in many getters
- Category: Duplicated knowledge / change propagation risk
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `get_l1d_read_accesses`, `get_l1d_read_hits`, `get_l1d_write_accesses`, `get_l1d_write_hits`, `get_l2_read_accesses`, and `get_l2_write_accesses` each construct local `mem_access_type` and `cache_request_status` arrays in `power_stat.h:862-1066`.
- Symptom: The definition of what counts as a read/write access, hit, miss, sector miss, MSHR hit, or reserved hit is scattered across small getter implementations.
- Consequence: If cache status semantics change, the power model can become inconsistent with cache accounting unless each local array is updated correctly.
- Suggested remedy: Extract named cache-stat query definitions local to `power_stat`, for example `l1d_read_access_query`, `l1d_read_hit_query`, and `l2_write_access_query`, then have getters call a shared `cache_delta` helper.
- Validation if refactored later: Compare L1/L2 read/write hit/miss values reported to `power_interface.cc` for kernels with global, local, constant, texture, instruction, and writeback traffic.
- Skill rule to extract: When a stat facade builds repeated local enum arrays to define metric meaning, flag duplicated domain knowledge and recommend named query definitions.

## 4. Cross-File Dependencies

- `gpu-sim.cc` constructs `power_stat_t` after creating `shader_core_stats` and `memory_stats_t` around `gpu-sim.cc:993-996`.
- `gpu-sim.cc` writes DRAM power counters through `m_power_stats->pwr_mem_stat->n_*[CURRENT_STAT_IDX]` and passes them by reference into memory partition/DRAM code around `gpu-sim.cc:2017-2025`.
- `gpu-sim.cc` clears and accumulates L2/core cache stats through exposed `pwr_mem_stat` fields around `gpu-sim.cc:2033-2077`; the SST path does similar direct writes around `gpu-sim.cc:2320-2331`.
- `power_interface.cc` is the main consumer of `power_stat_t` getters and sampling semantics. It calls delta-mode getters for periodic samples, aggregate-mode getters for AccelWattch modes, updates kernel baselines, and calls `power_stats->save_stats()`.
- `shader_core_stats` in `shader.h` owns many live current arrays that `power_core_stat_t` aliases; its destructor frees the original shader counters.
- `shader.cc` updates shared-memory access counters that `power_mem_stat_t` aliases through `m_core_stats->gpgpu_n_shmem_bank_access`.
- `l2cache.cc` / `dram.cc` receive references to DRAM power counters via `set_dram_power_stats`, making `power_stat` storage layout part of the runtime update path.
- `visualizer.cc` calls `m_power_stats->visualizer_print`, but the inspected power-stat visualizer methods are currently empty.

## 5. Recommended Future Refactor Actions

1. Add a short ownership comment or internal design note distinguishing borrowed `CURRENT_STAT_IDX` arrays from owned `PREV_STAT_IDX` arrays.
2. Extract private helper functions for repeated shader-counter sum and memory-counter sum patterns without changing public getter names.
3. Extract named cache-stat query definitions for L1/L2 metrics, then route existing getters through them.
4. Introduce narrow writer methods for DRAM, cache, and interconnect updates currently performed through `pwr_mem_stat` public fields.
5. Rename or split `clear` only after characterizing which counters are meant to reset at initialization, sample boundary, per-cycle accumulation, and kernel boundary.
6. Move large inline getter bodies from `power_stat.h` into `power_stat.cc` after helper extraction to shrink compile-time coupling and reduce header cognitive load.
7. Add characterization tests or trace comparison scripts before deeper ownership or encapsulation changes.

## 6. Do-Not-Touch Notes

- Do not change the meaning of `CURRENT_STAT_IDX` and `PREV_STAT_IDX`; power sampling depends on exact current-minus-previous behavior.
- Do not casually reorder `power_interface.cc` reads and `power_stats->save_stats()`; `save_stats` snapshots previous counters and resets active-SM/pipeline-duty accumulators.
- Do not broaden `power_stat_t::clear` without first proving which counters are intentionally omitted.
- Do not replace borrowed current pointers with owned storage unless shader stats update paths are migrated at the same time.
- Do not alter cache hit/miss/access status groupings without comparing power outputs for cache-sensitive workloads.
- Do not change `n_wr + n_wr_WB` write accounting in DRAM write getters and memory printing without validating AccelWattch expectations.
- Preserve existing misspellings in public method/field names such as `accessess`, `acesses`, and `commited` until callers are migrated deliberately.
