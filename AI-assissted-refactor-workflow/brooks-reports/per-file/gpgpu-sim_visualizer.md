# Brooks Review Report: gpgpu-sim/visualizer

## 1. Scope

Inspected files:
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/visualizer.h`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/visualizer.cc`

Briefly followed call sites and related contracts in:
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.h`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_fetch.h`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_fetch.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_fetch_status.tup`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/l2cache.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/stat-tool.h`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/stat-tool.cc`

`visualizer` owns compressed visualizer trace emission for periodic simulator stats and a memory-request latency distribution tracker keyed by `mem_fetch` UID/status slots.

## 2. Responsibility Summary

`visualizer.cc` appears to be a legacy integration module rather than a single cohesive abstraction. One part implements `gpgpu_sim::visualizer_printstat()`, which opens the gzipped visualizer log and asks many simulator subsystems to append their current visualizer sections. Another part defines a private `my_time_vector` class plus C-style global wrapper functions declared in `visualizer.h` for tracking load/store request status timestamps and printing interval latency distributions.

The module therefore owns trace file lifecycle, trace section ordering, compression settings, memory-latency aggregation, and a public C-style API used by lower-level simulator code. Its behavior is tightly coupled to simulator config, stat-tool global loggers, memory fetch type/status enums, and downstream visualizer parsers that likely depend on exact labels and ordering.

## 3. Main Findings

### Finding 1: One module mixes trace orchestration with memory-latency state tracking

- Issue name: Visualizer file sink and memory-request model share one compilation unit
- Category: mixed responsibilities / dependency disorder / cognitive overload
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `visualizer.cc` defines `gpgpu_sim::visualizer_printstat()`, private class `my_time_vector`, global `g_my_time_vector`, and wrapper APIs `time_vector_create`, `time_vector_update`, `check_time_vector_update`; the same file includes `gpu-sim.h`, `l2cache.h`, `mem_latency_stat.h`, `power_stat.h`, `shader.h`, `gpu-cache.h`, `stat-tool.h`, `mem_fetch.h`, and zlib.
- Symptom: The file is both a gzipped report coordinator for many simulator subsystems and a memory-fetch latency accumulator with its own maps, status-slot interpretation, and stdout/FILE/gzip output methods.
- Consequence: A future change to trace file handling, compression, visualizer section ordering, memory status enum handling, or latency aggregation all lands in the same module. That increases review scope and makes accidental recompilation/coupling likely because callers that only need `time_vector_update` inherit zlib and broad simulator dependencies through `visualizer.h`/`visualizer.cc`.
- Suggested remedy: In a later refactor, split behind compatibility wrappers: keep `visualizer.h` stable initially, but move the latency tracker into a small `memory_latency_visualizer` unit and keep `gpgpu_sim::visualizer_printstat()` focused on trace-file orchestration.
- Validation if refactored later: Build all current includers, run a visualizer-enabled smoke simulation, decompress the log, and compare section labels/order plus `LDmemlatdist`/`STmemlatdist` values before and after.
- Skill rule to extract: Flag files that both orchestrate a trace sink and implement unrelated domain-specific aggregation state.

### Finding 2: Global lifetime and ordering assumptions are implicit

- Issue name: Process-global visualizer state has no explicit owner
- Category: unclear ownership/lifetime / hidden ordering dependencies
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `visualizer.cc` global `my_time_vector* g_my_time_vector`; `time_vector_create` allocates with `new` and has no matching destroy/reset; `time_vector_print`, `time_vector_print_interval2gzfile`, `time_vector_update`, and `check_time_vector_update` dereference it unconditionally; `gpgpu_sim::visualizer_printstat()` uses static `visualizer_first_printstat`; `gpu-sim.cc` calls `time_vector_create(NUM_MEM_REQ_STAT)` during performance model initialization and calls `visualizer_printstat()` from periodic/final stat paths.
- Symptom: The correct lifecycle is encoded as call order: initialize the simulator, call `time_vector_create`, then visualizer/time-vector functions are safe. The first write/append decision for the visualizer file is also process-global through a function-local static, not owned by a simulator instance or run context.
- Consequence: Multi-run, reinitialization, multi-GPU, or test harness scenarios can leak state, append when truncation was expected, or dereference a null/stale latency tracker. This is a Hyrum's Law risk because external behavior such as "first print truncates, later prints append" is observable but not represented in an explicit object contract.
- Suggested remedy: Introduce an explicit `visualizer_state` owned by `gpgpu_sim` or `gpgpu_sim_config` lifecycle, containing the latency tracker and first-print flag. Preserve the C-style global functions as thin adapters until call sites can be migrated safely.
- Validation if refactored later: Characterize two consecutive simulator initializations in one process, visualizer disabled/enabled runs, final stat printing, and repeated `time_vector_create` calls. Confirm log truncation/append behavior and no changes to emitted visualizer labels.
- Skill rule to extract: Flag process-global pointers and first-run statics in simulator/reporting modules when initialization order is required but not enforced by types.

### Finding 3: Load/store latency logic is duplicated in parallel branches

- Issue name: `my_time_vector` maintains two near-identical implementations for LD and ST
- Category: duplicated logic / duplicated knowledge / change propagation
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `my_time_vector::update_ld` vs `update_st`; `check_ld_update` vs `check_st_update`; `calculate_ld_dist` vs `calculate_st_dist`; `print_all_ld` vs `print_all_st`; `print_dist`, `print_to_file`, and `print_to_gzfile` repeat LD/ST emission loops and labels.
- Symptom: The class stores separate maps, vector sizes, interval distributions, overall distributions, and counts for load and store requests. Most operations are structurally the same, with only target storage and output labels differing.
- Consequence: Any bug fix to request completion detection, interval averaging, bounds handling, or output formatting must be applied twice. The existing `update_ld` has a `slot < NUM_MEM_REQ_STAT` guard for new UIDs while `update_st` does not, which may be intentional for merged MSHR handling but is difficult to distinguish from drift.
- Suggested remedy: Extract a small per-kind tracker object or helper methods parameterized by a load/store state bundle and label. Preserve the asymmetric merged-MSHR behavior explicitly with a named policy before removing duplication.
- Validation if refactored later: Compare `LDmemlatdist` and `STmemlatdist` output for read, write, merged-MSHR, incomplete-request, and completed-request cases. Include a characterization check for the current load-only `slot < NUM_MEM_REQ_STAT` guard.
- Skill rule to extract: Flag paired load/store methods that duplicate map/vector/stat logic while hiding one or two asymmetric branches.

### Finding 4: Memory status and type knowledge leaks through raw integers

- Issue name: Time-vector API depends on enum ordinals and status chronology
- Category: fragile stat/trace handling / duplicated knowledge / hidden ordering dependencies
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `visualizer.h` declares `time_vector_update(unsigned int uid, int slot, long int cycle, int type)` and `check_time_vector_update(..., int type)` using raw `int` parameters; `visualizer.cc` compares `type` with `READ_REQUEST`, `READ_REPLY`, `WRITE_REQUEST`, `WRITE_ACK`; `my_time_vector` indexes vectors with slots such as `IN_ICNT_TO_MEM` and `IN_SHADER_FETCHED`; `gpu-sim.cc` initializes with `NUM_MEM_REQ_STAT`; `mem_fetch_status.tup` defines the status ordering.
- Symptom: The latency tracker assumes request type values classify load vs store and assumes particular `mem_fetch_status` slots are present and ordered. The public API does not expose those assumptions through types; callers can pass any integer slot/type.
- Consequence: Adding, reordering, or splitting `mem_fetch_status` values can silently change vector layout and output columns. Adding a new `mf_type` requires visualizer edits or it aborts. Because `LDmemlatdist`/`STmemlatdist` are trace output, a layout shift can break downstream visualizer parsing even if the simulator still builds.
- Suggested remedy: First wrap the raw API internally with typed helpers such as `is_load_mf_type`, `is_store_mf_type`, and named status-slot accessors. Later, change the public API to accept `enum mem_fetch_status` and `enum mf_type` if call-site blast radius is acceptable.
- Validation if refactored later: Compile with all `mem_fetch_status.tup` users, compare output column count to `NUM_MEM_REQ_STAT`, and run characterization cases for read request/reply, write request/ack, invalid type, and status slots before/after `IN_ICNT_TO_MEM`.
- Skill rule to extract: Flag public stat APIs that accept raw integer enum values and then index trace vectors by enum ordinal.

### Finding 5: Visualizer output order and counter-reset side effects are a hidden protocol

- Issue name: `visualizer_printstat()` is both writer and sequencing contract
- Category: hidden ordering dependencies / fragile trace handling / change propagation
- Risk level: medium
- Refactor suitability: avoid for behavior changes, good for documentation/guardrails
- Evidence with file/function/class names: `gpgpu_sim::visualizer_printstat()` calls `cflog_visualizer_gzprint`, `shader_CTA_count_visualizer_gzprint`, every `memory_partition_unit::visualizer_print`, `shader_core_stats::visualizer_print`, `memory_stats_t::visualizer_print`, `power_stat_t::visualizer_print`, then writes global cycle/instruction counts and `time_vector_print_interval2gzfile`; callees such as `dram_t::visualizer_print` reset partial counters while printing.
- Symptom: The function is a linear list of trace sections with no named contract for section order, reset timing, or which callee mutates interval counters. Several output labels are spread across other modules, but the overall frame boundary lives here.
- Consequence: Reordering or moving one print call can change interval semantics, especially for partial counters reset by callees. Downstream visualizer tools may also depend on exact ordering and labels even though those contracts are not centralized.
- Suggested remedy: Before any structural change, document the emitted section order and which `visualizer_print` callees reset interval state. If refactoring later, introduce a small section registry or explicit ordered list only after golden-output coverage exists.
- Validation if refactored later: Decompress visualizer logs before/after and compare section order, labels, global counter placement, and interval reset behavior across at least two sampling intervals.
- Skill rule to extract: Flag reporting functions whose callees both print and reset state when output order is not documented as a protocol.

### Finding 6: Trace formatting is repeated across stdout, FILE, and gzip paths

- Issue name: Multiple output sinks duplicate the same latency distribution format
- Category: duplicated logic / fragile trace handling
- Risk level: low
- Refactor suitability: good
- Evidence with file/function/class names: `my_time_vector::print_dist`, `print_to_file`, and `print_to_gzfile`; `print_to_file` and `print_to_gzfile` separately emit `LDmemlatdist:` and `STmemlatdist:` loops; `time_vector_print` and `time_vector_print_interval2gzfile` expose different sinks.
- Symptom: The same distribution calculation and label/loop formatting are implemented separately for stdout, `FILE*`, and `gzFile`.
- Consequence: A future label, spacing, rounding, or distribution fix can land in one sink and not the others. Since visualizer traces are external artifacts, even small formatting drift can break parser compatibility or make debugging output disagree with compressed output.
- Suggested remedy: Extract a tiny sink-neutral formatter or helper that accepts a writer callback for emitting labels and integer values. Keep exact text output byte-compatible during the first extraction.
- Validation if refactored later: Generate stdout/FILE/gzip output from identical tracker state and compare decompressed gzip text with FILE text for label spelling, spaces, and newlines.
- Skill rule to extract: Flag trace modules with repeated `fprintf`/`gzprintf`/`cout` loops for the same labels and values.

### Finding 7: Dormant/commented visualizer code adds cognitive clutter

- Issue name: Large obsolete cache-miss block remains inside `visualizer_printstat`
- Category: cognitive overload / accidental complexity
- Risk level: low
- Refactor suitability: good
- Evidence with file/function/class names: `gpgpu_sim::visualizer_printstat()` contains a large commented block that prints several `CacheMissRate_*` visualizer lines and resets shader cache windows.
- Symptom: The active function is followed by a long disabled implementation that references old cache-miss output and state-reset behavior.
- Consequence: Maintainers must decide whether the block is dead code, a feature flag, or a behavior reminder. Because it includes reset calls, uncommenting or partially porting it could change simulator interval semantics.
- Suggested remedy: In a future cleanup-only change, either remove the block after confirming it is not a documented visualizer format requirement, or move the historical note to a design/report document with the reason it remains disabled.
- Validation if refactored later: Verify no downstream visualizer parser expects the disabled `CacheMissRate_*` labels and compare active visualizer output before/after removal.
- Skill rule to extract: Flag large commented-out reporting code when it contains state mutation or output labels that look like dormant protocol.

## 4. Cross-File Dependencies

- `gpu-sim.h` stores visualizer config fields: `g_visualizer_enabled`, `g_visualizer_filename`, and `g_visualizer_zlevel`; it also creates a timestamp-based default filename.
- `gpu-sim.cc` registers `-visualizer_enabled`, `-visualizer_outputfile`, and `-visualizer_zlevel`; initializes `time_vector_create(NUM_MEM_REQ_STAT)`; initializes stat-tool visualizer loggers when visualizer is enabled; calls `visualizer_printstat()` during periodic and final stat paths.
- `stat-tool.cc` provides `cflog_visualizer_gzprint` and `shader_CTA_count_visualizer_gzprint`, which are emitted at the start of each visualizer frame.
- `l2cache.cc`, `dram.cc`, `shader.cc`, `mem_latency_stat.cc`, and `power_stat.cc` implement `visualizer_print(gzFile)` methods called directly or indirectly by `gpgpu_sim::visualizer_printstat()`.
- `mem_fetch.h` defines `enum mf_type` values used to choose load/store tracking paths.
- `mem_fetch_status.tup` defines `mem_fetch_status` values used as vector slots for latency distribution output.
- `shader.cc` and memory/interconnect paths set statuses such as `IN_ICNT_TO_MEM` and `IN_SHADER_FETCHED`; the time-vector code assumes those slots represent meaningful latency boundaries.
- Config files commonly set `-visualizer_enabled 0`, even though the default registered in `gpu-sim.cc` is enabled; this makes visualizer behavior easy to miss in normal runs.

## 5. Recommended Future Refactor Actions

1. Add a golden-output characterization for visualizer-enabled runs before changing implementation.
2. Document the current visualizer frame order and identify which `visualizer_print` callees reset interval counters.
3. Wrap `g_my_time_vector` and `visualizer_first_printstat` into an explicit simulator-owned visualizer state object, keeping existing C-style functions as adapters at first.
4. Extract load/store tracking duplication into a small per-kind helper while preserving the existing merged-MSHR asymmetry.
5. Replace raw internal `int` type/slot handling with typed helper functions around `enum mf_type` and `enum mem_fetch_status`.
6. Unify `LDmemlatdist`/`STmemlatdist` formatting across stdout, `FILE*`, and `gzFile` using byte-compatible writer helpers.
7. Investigate whether `time_vector_update`/`check_time_vector_update` are active in current builds; if unused, decide whether to preserve as compatibility API or quarantine as legacy visualizer support.
8. Remove or archive the disabled `CacheMissRate_*` block only after confirming downstream tools do not depend on those labels.

## 6. Do-Not-Touch Notes

- Do not casually change visualizer label strings such as `globalcyclecount`, `globalinsncount`, `globaltotinsncount`, `LDmemlatdist`, `STmemlatdist`, or labels emitted by delegated `visualizer_print` methods.
- Do not reorder `visualizer_printstat()` sections without golden-output comparison; section order may be part of the visualizer parser contract.
- Do not change interval counter reset timing in callees like `dram_t::visualizer_print` while only intending to clean up formatting.
- Do not change `mem_fetch_status.tup` ordering without checking `my_time_vector` output columns and any downstream visualizer consumers.
- Do not assume `g_my_time_vector` is per-GPU or per-kernel; today it is process-global.
- Do not remove `time_vector_*` public functions until all includes and any external/link-time users have been checked, even if direct `rg` results look sparse.
- Do not change default visualizer file truncation/append behavior without testing repeated simulation runs in one process.
