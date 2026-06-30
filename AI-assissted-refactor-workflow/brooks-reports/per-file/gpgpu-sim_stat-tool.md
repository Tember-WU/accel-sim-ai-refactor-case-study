# Brooks Review Report: gpgpu-sim/stat-tool

## 1. Scope

Inspected files:
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/stat-tool.h`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/stat-tool.cc`

Briefly followed call sites in:
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_latency_stat.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/visualizer.cc`

This module implements legacy simulator statistic logging helpers: snapshot scheduling, spill-to-file scheduling, control-flow locality logging, warp occupancy logging, shader memory access/latency logging, cache access/miss logging, CTA count logging, and text/gzip visualizer output helpers.

## 2. Responsibility Summary

`stat-tool` appears to own a process-global statistics logging subsystem. It provides logger classes (`thread_CFlocality`, `thread_insn_span`, `insn_warp_occ_logger`, `linear_histogram_logger`, `linear_histogram_snapshot`) and C-style global APIs used by simulator, shader, cache, memory-stat, and visualizer code.

The module owns both data collection and output semantics. It decides when logger snapshots occur, when archived snapshots are spilled to stdout, how different events map into histogram bins, what textual labels are emitted, and which loggers participate in visualizer output. This makes it a central compatibility point for simulator stats and visualization traces.

## 3. Main Findings

### Finding 1: Global snapshot/spill scheduler has hidden lifecycle and interval assumptions

- Issue name: Process-global snapshot/spill registry with stale timing state
- Category: hidden ordering dependencies / unclear ownership-lifetime / change propagation
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `stat-tool.cc` globals `min_snap_shot_interval`, `next_snap_shot_cycle`, `list_ss_trigger`, `spill_interval`, `next_spill_cycle`, `list_spill_log`; functions `add_snap_shot_trigger`, `remove_snap_shot_trigger`, `try_snap_shot`, `set_spill_interval`, `spill_log_to_file`; callers `gpgpu_sim::init`, `gpgpu_sim::cycle`, `gpgpu_sim::print_stats`
- Symptom: Snapshot and spill state is stored in file-scope globals. `add_snap_shot_trigger` changes `min_snap_shot_interval` and `next_snap_shot_cycle`, but `remove_snap_shot_trigger` only removes the pointer and does not recompute or reset timing state. `try_snap_shot` assumes all intervals are perfect multiples and calls `snap_shot(current_cycle)` on every registered logger whenever the minimum interval fires.
- Consequence: Logger lifetime and simulator lifecycle are coupled by convention rather than an explicit owner. Recreating loggers, changing one logger interval, or removing the minimum-interval logger can leave global timing state inconsistent. Adding a logger with a different cadence risks changing all snapshot timing, not only that logger. This is classic Hyrum's Law territory: callers may depend on accidental snapshot cadence and output ordering.
- Suggested remedy: In a future refactor, introduce a small `stat_logger_registry` or `snapshot_scheduler` object that owns registered loggers, recomputes next wakeup from active intervals, and keeps spill scheduling separate from snapshot scheduling. Preserve the existing public C-style functions initially as adapters to avoid a broad call-site migration.
- Validation if refactored later: Run a short visualizer-enabled simulation and compare emitted `CFLog`, `ShdrWarpOcc`, `ShdrMemAcc`, `ShdrMemLat`, `ShdrCacheMiss`, and `ShdrCTACount` labels and cycle stamps before/after. Add characterization coverage for two loggers with different intervals, logger removal, final spill, and interval zero.
- Skill rule to extract: Flag file-scope registries that store both object pointers and scheduler state when removal does not update the scheduler invariant.

### Finding 2: Logger-family creation repeats registration and identity protocol

- Issue name: Repeated create/set-id/register boilerplate across stat families
- Category: duplicated logic / duplicated knowledge / change propagation
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `shader_warp_occ_create`, `shader_mem_acc_create`, `shader_mem_lat_create`, `shader_cache_access_create`, `shader_CTA_count_create`, `create_thread_CFlogger`; repeated calls to `assign`, `set_id`, `add_snap_shot_trigger`, and `add_spill_log`
- Symptom: Each logger family manually encodes the same construction sequence: allocate or assign loggers, set per-logger IDs, register for snapshots, and register for spilling. Some families always register even when `logging_interval` is zero, while `thread_CFlocality` and `shader_CTA_count_create` guard registration on nonzero interval.
- Consequence: Adding or changing a logger family requires remembering several scattered conventions. A future maintainer can easily add a logger that prints correctly but is not spilled, is spilled but not snapshotted, is registered at interval zero, or has unstable ID labels. Differences between families may be intentional, but the intent is not locally visible.
- Suggested remedy: Extract a narrow helper for "initialize vector of `linear_histogram_logger` and register active loggers" plus an explicit option for interval-zero behavior. Keep the current family-specific bin sizing and labels outside the helper so simulator stat semantics remain readable.
- Validation if refactored later: Characterize logger counts, IDs, registration counts, and final output labels for each create function. Verify that `gpgpu_cflog_interval == 0` still disables periodic logs exactly as before.
- Skill rule to extract: Flag repeated logger initialization sequences when registration, ID assignment, and interval guards are manually duplicated across stat families.

### Finding 3: Histogram bin encodings are fragile and spread through raw integers

- Issue name: Encoded stat layouts are raw formulas instead of named domain concepts
- Category: fragile stat handling / cognitive overload / dependency disorder
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `shader_mem_acc_create`, `shader_mem_acc_log`, `shader_mem_lat_log`, `shader_cache_access_create`, `shader_cache_access_log`, enum `cache_access_logger_types`, callers `mem_latency_stat.cc`, `gpu-cache.cc`, `shader.cc`, `gpu-sim.cc`
- Symptom: Memory access, memory latency, and cache access stats encode domain events into histogram positions with inline formulas and magic layout decisions. Examples include `2 * n_dram * (n_bank + 1)` for memory access allocation, `dram_id * s_mem_acc_logger_n_bank + bank + write_offset` for memory access logging, hand-coded log2/sqrt2 binning in `shader_mem_lat_log`, and `2 * type + miss` for cache access/miss. `gpu_sim::init` creates cache access loggers with `n_types == 3`, while `cache_access_logger_types` exposes four values and `shader.cc` logs `INSTRUCTION`.
- Consequence: The layout knowledge is duplicated between create functions, log functions, callers, and output consumers. A small change to cache types, DRAM/bank dimensions, or latency binning can silently break visualizer/stat output or assert at runtime. Because the output format is externally consumed, accidental bin shifts become compatibility breaks.
- Suggested remedy: First document the existing bin contracts in named helpers or constants, such as `cache_access_bin(type, miss)` and `mem_access_bin(dram_id, bank, rw)`, with explicit bounds checks. Only after characterization should consider typed enums for read/write and cache type counts. Treat the `n_types == 3` versus `INSTRUCTION` mismatch as a separate behavior investigation before changing it.
- Validation if refactored later: Add characterization tests or golden-output checks for representative read/write memory accesses, all cache enum values, latency boundaries around powers of two, and visualizer output parsing. Run with `gpgpu_cflog_interval != 0` to exercise these paths.
- Skill rule to extract: Flag stat modules where histogram allocation size and event-to-bin mapping are expressed as separate raw integer formulas.

### Finding 4: `stat-tool` mixes scheduler, storage, formatting, and simulator-specific stat domains

- Issue name: One module owns too many unrelated stat reasons to change
- Category: mixed responsibilities / cognitive overload / change propagation
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `stat-tool.h` declares snapshot interfaces, spill interfaces, thread control-flow locality classes, per-instruction warp occupancy classes, linear histogram classes, cache type IDs, and all public logger APIs; `stat-tool.cc` implements global scheduling, logger factories, event logging, histogram binning, text printing, gzip visualizer printing, and `gpgpu_context` PC-to-line translation.
- Symptom: A single header exposes many stat domains to every includer. Callers include `stat-tool.h` for narrow operations such as `shader_cache_access_log`, `shader_mem_lat_log`, `cflog_visualizer_gzprint`, or `spill_log_to_file`, but receive the full set of classes, zlib dependency, histogram dependency, and cache enum names.
- Consequence: The module is hard to modify reviewably because unrelated concerns share one compilation boundary and one public interface. Changing output formatting, adding a logger family, adjusting memory stat binning, or changing snapshot scheduling all happen in the same file and risk recompiling or perturbing unrelated users.
- Suggested remedy: In a future staged refactor, split along stable behavior seams: scheduler/registry, linear histogram logger, control-flow locality logger, shader event-to-bin adapters, and output adapters. Keep a compatibility facade header named `stat-tool.h` until all call sites are migrated.
- Validation if refactored later: Build the simulator after each extraction, then run a visualizer-enabled smoke simulation and compare stat labels/order. Include compile-only validation for `shader.cc`, `gpu-cache.cc`, `mem_latency_stat.cc`, `visualizer.cc`, and `gpu-sim.cc`.
- Skill rule to extract: Flag headers that expose multiple unrelated stat domains and low-level output dependencies to callers that only need one logging function.

### Finding 5: FILE and gzip output paths duplicate formatting knowledge

- Issue name: Parallel text and gzip print implementations can drift
- Category: duplicated logic / fragile trace handling
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `thread_insn_span::print_sparse_histo(FILE*)` and `thread_insn_span::print_sparse_histo(gzFile)`; `thread_CFlocality::print_visualizer(FILE*)` and `thread_CFlocality::print_visualizer(gzFile)`; `linear_histogram_snapshot::print_visualizer(FILE*)` and `linear_histogram_snapshot::print_visualizer(gzFile)`; `linear_histogram_logger::print_visualizer(FILE*)` and `linear_histogram_logger::print_visualizer(gzFile)`
- Symptom: The same trace format is implemented twice for plain `FILE*` and `gzFile` output. The loops, fallback `0 0` sparse entry, labels, reset behavior, and assertions are duplicated rather than shared.
- Consequence: A future formatting fix can land in one output path but not the other. Because visualizer traces are external artifacts, even small divergence in spaces, labels, line endings, or reset timing can break consumers or make compressed and uncompressed output disagree.
- Suggested remedy: Introduce a minimal writer abstraction or small templated formatting helper that accepts `fprintf`/`gzprintf`-style sinks while preserving exact emitted text. Start with the duplicated visualizer functions because they have compact, easy-to-characterize behavior.
- Validation if refactored later: Generate FILE and gz visualizer output from the same logger state and compare decompressed text byte-for-byte. Include empty sparse histograms and reset-at-snapshot behavior.
- Skill rule to extract: Flag paired `FILE*`/`gzFile` functions that duplicate trace-format loops and state mutation.

### Finding 6: Copy and ownership semantics are implicit and surprising

- Issue name: Logger copies reset state and raw pointers carry lifetime assumptions
- Category: unclear ownership/lifetime / hidden ordering dependencies
- Risk level: medium
- Refactor suitability: avoid for behavior changes, good for documentation/guardrails
- Evidence with file/function/class names: `thread_insn_span(gpgpu_context*)`, `thread_insn_span::operator=`, `insn_warp_occ_logger` copy constructor/operator=, `linear_histogram_logger` copy constructor/destructor, globals `thread_CFlogger`, `iwo_logger`, `s_warp_occ_logger`, `s_mem_acc_logger`, `s_mem_lat_logger`, `s_cache_access_logger`, `s_CTA_count_logger`
- Symptom: Logger classes are stored in vectors and copied during `assign`, but copy constructors often create fresh empty logger state rather than preserving samples or archives. Assignment operators print and assert. `thread_insn_span` stores a raw `gpgpu_context*` used later for PC-to-PTX-line translation. Global containers hold objects whose addresses are registered in global lists.
- Consequence: These semantics may be intentional for vector prototype construction, but they are not encoded as an explicit API contract. A maintainer who copies a logger expecting normal value semantics can silently lose collected stats or trip an assertion. Raw context and registered object addresses make object lifetime sensitive to creation/destruction ordering.
- Suggested remedy: Do not change copy behavior casually. First mark the existing semantics in comments or make construction helpers avoid relying on value copying. Later, consider deleting assignment/copy where unsupported and using explicit factory loops or `std::vector::emplace_back` if the codebase standard allows it.
- Validation if refactored later: Add characterization checks that vector logger creation still produces the same IDs and empty current/archive state. Run with visualizer enabled and ensure `thread_insn_span` can still translate PCs through `gpgpu_context`.
- Skill rule to extract: Flag classes stored by value in containers when copy constructors intentionally do not copy observable runtime state and assignment aborts.

## 4. Cross-File Dependencies

- `gpu-sim.cc` initializes this subsystem in `gpgpu_sim::init`: creates control-flow, CTA count, warp occupancy, memory access, memory latency, and cache access loggers; sets the spill interval to `gpgpu_cflog_interval * 40`.
- `gpu-sim.cc` drives periodic behavior from the main simulation cycle via `try_snap_shot(gpu_sim_cycle)` and `spill_log_to_file(stdout, 0, gpu_sim_cycle)`, and performs final spill/warp occupancy printing in `gpgpu_sim::print_stats`.
- `shader.cc` updates control-flow PC logging through `cflog_update_thread_pc`, updates CTA count via `shader_CTA_count_unlog`, and logs instruction cache accesses through `shader_cache_access_log`.
- `gpu-cache.cc` logs cache accesses and misses through `shader_cache_access_log`.
- `mem_latency_stat.cc` logs memory latency through `shader_mem_lat_log` and memory read/write bank accesses through `shader_mem_acc_log`.
- `visualizer.cc` emits compressed visualizer sections using `cflog_visualizer_gzprint` and `shader_CTA_count_visualizer_gzprint`.
- `stat-tool.cc` depends on `histogram.h` for `linear_histogram`, `abstract_hardware_model.h` for `address_type`, `tr1_hash_map.h` for PC span maps, `gpgpu_context` for PC-to-PTX-line translation, and zlib for compressed output.

## 5. Recommended Future Refactor Actions

1. Add characterization tests or golden-output fixtures for visualizer-enabled runs before changing implementation.
2. Extract a small scheduler/registry object behind the current global `try_snap_shot`, `add_snap_shot_trigger`, `remove_snap_shot_trigger`, `set_spill_interval`, and `spill_log_to_file` functions.
3. Extract shared logger-family initialization helpers for `linear_histogram_logger` vectors while preserving labels, IDs, and interval-zero behavior.
4. Encapsulate cache, memory-access, and memory-latency bin calculations behind named helpers with explicit bounds checks.
5. Investigate and characterize the cache access type-count contract before changing the `shader_cache_access_create(..., 3)` / `INSTRUCTION` interaction.
6. Unify duplicated FILE/gz visualizer formatting through a tiny writer abstraction and byte-compare output before/after.
7. Document or restrict copy/assignment semantics of logger classes so value construction remains intentional and accidental copies are visible.
8. Split `stat-tool.h` only after the above behavior is pinned down; keep a compatibility facade to reduce caller churn.

## 6. Do-Not-Touch Notes

- Do not change stat label strings such as `CFLog`, `InsnWarpOcc`, `ShdrWarpOcc`, `ShdrMemAcc`, `ShdrMemLat`, `ShdrCacheMiss`, and `ShdrCTACount` casually; downstream tools may parse them.
- Do not change snapshot cycle stamps, spill cadence, final-spill behavior, or output ordering without golden-output comparison.
- Do not change histogram bin formulas until existing visualizer/stat consumers are identified and characterized.
- Do not remove the sparse histogram `0 0` fallback unless the visualizer parser is updated and tested.
- Do not assume interval-zero behavior is uniform across logger families; some paths use it to disable periodic logging while still allowing visualizer/current-state output.
- Do not change `thread_insn_span` PC-to-PTX-line translation behavior without checking `gpgpu_context::translate_pc_to_ptxlineno` consumers.
- Do not replace raw global APIs in one step; many simulator subsystems include `stat-tool.h` for narrow C-style logging calls.
