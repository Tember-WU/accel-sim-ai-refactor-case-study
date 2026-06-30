# Brooks Review Report: gpgpu-sim mem_latency_stat

## 1. Scope

Inspected files:

- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_latency_stat.h`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_latency_stat.cc`

Briefly followed important call sites in:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc`: constructs `memory_stats_t`, periodically rolls per-window latency, and prints memory stats at kernel end.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram.cc`: records DRAM access stats and reads `mem_access_type_stats` for visualizer output.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram_sched.cc`: writes row locality, queue latency, and power-style read/write counters directly into `memory_stats_t`.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/l2cache.cc`: calls `memlatstat_icnt2mem_pop`, defines `memory_stats_t::visualizer_print`, resets L2 per-window stats, and aggregates L2 cache sub-stats into memory stats.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`: calls `memlatstat_read_done` when responses are accepted by shader-side buffers.

No `.brooks-lint.yaml` was found at the project root during this review, so default Brooks risk categories were used.

## 2. Responsibility Summary

`memory_stats_t` appears to own global memory-system statistics for latency, DRAM bank access distribution, row locality, L2 visualizer counters, per-window latency buckets, memory-controller access histograms, and power-facing read/write totals. It is created by `gpgpu_sim`, shared with memory partitions, DRAM, L2, shader clusters, the visualizer path, and power-stat code.

The module is not only a latency-stat collector. It also allocates and exposes the backing storage for many cross-file counters, computes timestamp-derived latency histograms, logs shader memory visualizer events, updates PTX source-line traffic, prints human-readable reports, and carries state that other modules mutate directly. That makes it a high-change-propagation module: small structural changes can alter simulator statistics, visualizer output, power counters, or trace-derived latency behavior.

## 3. Main Findings

### Finding 1: Public mutable stat bag leaks ownership across DRAM, scheduler, L2, shader, and power code

- Issue name: `memory_stats_t` exposes storage instead of owning stat update semantics
- Category: dependency disorder / unclear ownership-lifetime / change propagation
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `memory_stats_t` public fields in `mem_latency_stat.h` lines 55-125 include latency tables, bank arrays, L2 counters, row-locality arrays, and power counters; direct writers include `frfcfs_scheduler::data_collection` and `frfcfs_scheduler::schedule` in `dram_sched.cc`, `dram_t::scheduler_frfcfs` in `dram_sched.cc`, `dram_t::visualizer_print` in `dram.cc`, and `memory_sub_partition::visualizer_print` in `l2cache.cc`.
- Symptom: Most state is public and callers mutate raw arrays/counters directly. The class has a few methods, but the real update protocol is spread through several files.
- Consequence: A future refactor of one metric can silently break another consumer because the invariants are not localized. For example, row-locality counters are allocated here, updated in the scheduler, printed here, and interpreted as memory behavior by external output.
- Suggested remedy: Later, introduce narrow update methods around one stat family at a time, starting with row locality and L2 visualizer counters. Keep public fields temporarily as compatibility shims while moving direct writes behind named operations.
- Validation if refactored later: Diff `memlatstat_print` output, DRAM visualizer output, AerialVision L2 output, power stats, row locality counters, and latency histograms before/after on the same trace.
- Skill rule to extract: Flag stat classes whose public fields are written by multiple simulator stages; require per-stat-family ownership before structural refactors.

### Finding 2: Constructor performs large manual allocation and initialization for unrelated stat families

- Issue name: `memory_stats_t` constructor is a long mixed-responsibility initialization block
- Category: cognitive overload / mixed responsibilities / unclear ownership-lifetime
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `memory_stats_t::memory_stats_t` in `mem_latency_stat.cc` lines 49-186 allocates row-locality arrays, latency tables, bank read/write arrays, memory-access-type tables, L2 visualizer counters, power counters, and queue-position histograms.
- Symptom: One constructor mixes dimension calculation, raw `calloc` calls, zeroing fixed histograms, mode-dependent allocation for `position_of_mrq_chosen`, and initialization of several independent statistic groups.
- Consequence: Adding a new stat or changing a dimension requires understanding all allocation shapes and cross-file uses at once. Allocation failures are unchecked, ownership is implicit, and there is no visible destructor boundary to pair with the allocated arrays.
- Suggested remedy: Later, extract allocation into internal helper structs by stat family, such as latency histograms, bank access stats, row locality stats, L2 window stats, and MC queue stats. A low-risk first step is to add private initialization helpers without changing storage layout.
- Validation if refactored later: Run constructor/destructor characterization under ASAN/Valgrind if available, then compare zero-initialized printed stats for both SST and non-SST configurations before any traffic.
- Skill rule to extract: Split legacy stat constructors by metric family before changing allocation types; initialization order and zero defaults are simulator contracts.

### Finding 3: `memlatstat_print` is a monolithic report generator with duplicated table/skew logic

- Issue name: Memory statistics printing duplicates bank-table aggregation patterns
- Category: duplicated logic / cognitive overload / fragile stat handling
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `memory_stats_t::memlatstat_print` in `mem_latency_stat.cc` lines 279-539 prints SST summaries, latency histograms, row-locality tables, total/read/write access tables, skew calculations, per-bank average/max latency, MC bank-access histograms, and queue-position histograms.
- Symptom: The function repeatedly initializes `k`, `l`, `m`, min/max variables, loops over `n_mem` and `gpu_mem_n_bk`, prints a table, computes totals, and prints bank/chip skew. The total, read, and write access sections are structurally the same with different source arrays and labels.
- Consequence: Any formatting, edge-case, or division-by-zero fix must be repeated across sections. The long function also hides which outputs are legacy-stable and which are derived summaries, making future output cleanup risky for scripts that parse simulator stats.
- Suggested remedy: Later, extract pure print helpers for fixed-size histograms, per-bank matrices, and skew summaries. Preserve exact labels and spacing at first; only deduplicate control flow.
- Validation if refactored later: Golden-diff stdout for `memlatstat_print` across no-traffic, balanced-traffic, skewed-traffic, SST mode, and `GPU_MEMLATSTAT_MC` enabled cases.
- Skill rule to extract: For simulator report functions, deduplicate table traversal only after pinning exact output text with golden files.

### Finding 4: Latency bucket calculation is duplicated and partly unguarded

- Issue name: LOGB2 histogram updates encode repeated assumptions about bucket sizes
- Category: duplicated knowledge / fragile stat handling
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `memlatstat_done` updates `mf_lat_table[LOGB2(mf_latency)]` with an `idx < 32` assert; `memlatstat_read_done` updates `icnt2sh_lat_table[LOGB2(icnt2sh_latency)]` with no local bound check; `memlatstat_icnt2mem_pop` updates `icnt2mem_lat_table[LOGB2(icnt2mem_latency)]` with no local bound check; `memlatstat_lat_pw` updates `mf_lat_pw_table[LOGB2(...)]`.
- Symptom: The same "compute elapsed cycles, bucket by LOGB2, increment fixed histogram, update max/total" pattern appears in several methods, but only one path asserts the bucket range. Table sizes are repeated as raw constants `32` and `24` in the header, constructor, and print loops.
- Consequence: A long simulation latency or timestamp-ordering bug can corrupt memory or crash inconsistently depending on which latency path overflows. Changing histogram resolution requires coordinated edits in declarations, memset calls, print loops, and update sites.
- Suggested remedy: Later, centralize latency histogram updates in a small helper that knows table length and handles/asserts overflow consistently. Name the histogram dimensions with constants before changing behavior.
- Validation if refactored later: Compare `mf_lat_table`, `icnt2mem_lat_table`, `icnt2sh_lat_table`, `mf_lat_pw_table`, max latencies, and average latency outputs on traces with short and long memory latencies.
- Skill rule to extract: Fixed-size simulator histograms should have one bucket-update helper and named dimensions before widening or changing bucket semantics.

### Finding 5: Timestamp-derived stat updates rely on hidden pipeline ordering

- Issue name: Latency stats assume specific `mem_fetch` timestamp events have already occurred
- Category: hidden ordering dependencies / fragile trace handling
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `memlatstat_done` subtracts `mf->get_timestamp`; `memlatstat_read_done` subtracts `mf->get_return_timestamp`; `memlatstat_icnt2mem_pop` subtracts `mf->get_timestamp`; callers include `memory_sub_partition::push` in `l2cache.cc`, `dram_t::push` in `dram.cc`, and response acceptance in `simt_core_cluster::icnt_cycle` and `sst_simt_core_cluster::icnt_cycle_SST` in `shader.cc`.
- Symptom: The stats module reads timestamps that are set by different pipeline stages, but its interface accepts only `mem_fetch *` and does not express which lifecycle state the request must be in.
- Consequence: Moving a `set_status`, changing a response queue, or adding a new memory path can produce plausible but wrong latency tables. The code may still compile and run because timestamp readiness is an implicit convention rather than a checked precondition.
- Suggested remedy: Later, document preconditions on each `memlatstat_*` method and consider event-specific wrappers such as `record_icnt_to_memory_pop` and `record_shader_response_accept` that pair with the lifecycle transition being measured.
- Validation if refactored later: Diff `maxmflatency`, `avg_icnt2mem_latency`, `avg_icnt2sh_latency`, `mrq_lat_table`, `mf_lat_table`, and mem_fetch status traces before/after.
- Skill rule to extract: Any stat method that computes latency from a request timestamp should name the pipeline event it measures and the required prior timestamp setter.

### Finding 6: Visualizer L2 stats are implemented outside the source file and reset as a side effect of printing

- Issue name: `memory_stats_t` behavior is split between `mem_latency_stat.cc` and `l2cache.cc`
- Category: mixed responsibilities / dependency disorder / hidden ordering dependencies
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `visualizer_print` and `clear_L2_stats_pw` are declared in `mem_latency_stat.h` but implemented in `l2cache.cc` lines 644-663; `memory_sub_partition::visualizer_print` in `l2cache.cc` lines 869-878 aggregates L2 sub-stats into `memory_stats_t`; `visualizer_print` then calls `clear_L2_stats_pw` after writing values.
- Symptom: A class declared as memory latency stats has some of its methods implemented in the L2 cache file, and printing visualizer stats mutates the per-window L2 counters.
- Consequence: Maintainers looking only at `mem_latency_stat.cc` will miss part of the class behavior. Reordering visualizer calls, splitting reports, or adding another visualizer consumer can accidentally clear counters before another output path observes them.
- Suggested remedy: Later, move method implementations beside the class or make an explicit `L2WindowStats` helper owned by L2/visualizer code. If preserving location, document that visualizer printing consumes and resets L2 per-window counters.
- Validation if refactored later: Compare AerialVision output over multiple visualizer intervals, especially `Ltwowritemiss`, `Ltwowritehit`, `Ltworeadmiss`, `Ltworeadhit`, and `averagemflatency`.
- Skill rule to extract: Flag class methods implemented in another subsystem file when those methods mutate state; hidden reset-on-print behavior needs explicit ownership.

### Finding 7: DRAM access accounting combines memory latency stats, shader visualizer logs, and PTX line stats

- Issue name: `memlatstat_dram_access` updates three reporting systems at once
- Category: mixed responsibilities / change propagation / fragile stat handling
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `memory_stats_t::memlatstat_dram_access` in `mem_latency_stat.cc` lines 230-254 updates bank read/write arrays, shader memory access logs, total bank counts, `mem_access_type_stats`, and `ptx_file_line_stats_add_dram_traffic`.
- Symptom: A function named as a memory-latency stat hook also logs shader-level memory access visualization and updates PTX file-line traffic whenever `mf->get_pc()` is valid.
- Consequence: A future caller that only wants DRAM bank accounting may accidentally trigger source-line traffic stats, and a future change to PTX stats may need to reason about DRAM bank accounting. This increases the chance of undercounting or double-counting when new request types or writeback paths are added.
- Suggested remedy: Later, split the hook internally into named operations: bank access accounting, visualizer access logging, access-type classification, and source-line traffic accounting. Keep the public call site stable until behavior is characterized.
- Validation if refactored later: Compare `shader_mem_acc_log` output, PTX file-line DRAM traffic, `totalbankreads`, `totalbankwrites`, `mem_access_type_stats`, and DRAM visualizer breakdown for reads, writes, writebacks, and instruction/constant/texture traffic.
- Skill rule to extract: Stat hooks with one pipeline event should not hide multiple reporting sinks; separate sinks internally before changing call sites.

### Finding 8: Raw arrays have implicit dimensions and no visible cleanup boundary

- Issue name: Manual memory ownership obscures stat dimensions and lifetime
- Category: unclear ownership/lifetime / accidental complexity
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `memory_stats_t` stores raw `unsigned **`, `unsigned ***`, and `unsigned long long **` fields in `mem_latency_stat.h`; the constructor allocates them with `calloc`/`malloc` in `mem_latency_stat.cc` lines 58-185; no destructor is declared in `mem_latency_stat.h`.
- Symptom: Dimensions are encoded in comments and allocation loops rather than types. Some arrays are indexed by `[shader][dram][bank]`, others by `[dram][bank]`, `[access_type][dram][bank]`, and flat `m_n_mem * nbk`.
- Consequence: It is easy to pass the wrong dimension pair, reuse a raw pointer after a future ownership change, or leak memory in repeated simulator construction. The absence of an owner type also makes unit testing individual stat families harder.
- Suggested remedy: Later, introduce typed containers or small matrix wrappers one family at a time. Begin with low-risk arrays that are only allocated/printed here, then move to arrays written by external modules after update methods exist.
- Validation if refactored later: Compile with address sanitizers if available; run repeated construction/destruction tests and compare all printed stat matrices for identical dimensions and zero defaults.
- Skill rule to extract: Before replacing raw multi-dimensional stat arrays, document each axis and migrate only after callers use named accessors.

## 4. Cross-File Dependencies

- `gpgpu_sim` owns lifetime: `gpgpu_sim::gpgpu_sim` constructs `memory_stats_t`, passes it into shader clusters, memory partitions, and power stats; `gpgpu_sim::update_stats` calls `memlatstat_lat_pw`; kernel-end stat printing calls `memlatstat_print`.
- `memory_config` controls dimensions and modes: `m_n_mem`, `nbk`, `dram_atom_size`, `gpgpu_memlatency_stat`, `GPU_MEMLATSTAT_MC`, `gpgpu_frfcfs_dram_sched_queue_size`, and `SST_mode`.
- `shader_core_config` contributes shader/warp dimensions used for `max_warps`.
- `mem_fetch` supplies timestamps, return timestamps, shader id, access type, write/read identity, PC, data size, and decoded DRAM chip/bank address fields.
- `dram_t::push` calls `memlatstat_dram_access` after queue insertion and request accounting.
- `dram_t::visualizer_print` reads `mem_access_type_stats` directly to emit per-bank access-class breakdowns.
- `frfcfs_scheduler` and `dram_t::scheduler_frfcfs` write row locality, MRQ latency, read/write totals, and queue-position histograms directly into public `memory_stats_t` fields.
- `memory_sub_partition::push` calls `memlatstat_icnt2mem_pop` when traffic arrives from interconnect into a memory sub-partition.
- `simt_core_cluster::icnt_cycle` and `sst_simt_core_cluster::icnt_cycle_SST` call `memlatstat_read_done` when data responses leave the cluster response FIFO for shader-side units.
- `l2cache.cc` implements `memory_stats_t::visualizer_print` and `clear_L2_stats_pw`, and aggregates per-window L2 cache sub-stats into public L2 counters.
- `ptx-stats` is updated from `memlatstat_dram_access` through `m_gpu->gpgpu_ctx->stats->ptx_file_line_stats_add_dram_traffic`.
- `stat-tool` visualizer hooks are called through `shader_mem_lat_log` and `shader_mem_acc_log`.
- `power_stat_t` receives a `memory_stats_t *` and relies on public power-facing totals such as `total_n_access`, `total_n_reads`, and `total_n_writes`.

## 5. Recommended Future Refactor Actions

1. Add characterization tests or golden-output captures for `memlatstat_print`, visualizer L2 output, DRAM access breakdown, and latency histograms before editing stat logic.
2. Group `memory_stats_t` fields by metric family in comments or small private helper sections: latency histograms, bank access matrices, row locality, L2 visualizer window stats, MC queue stats, and power counters.
3. Extract internal print helpers for fixed histograms, per-bank matrices, and bank/chip skew summaries while preserving exact output text.
4. Add named constants or small wrapper functions for histogram sizes `32` and `24`, then centralize `LOGB2` bucket updates with consistent bounds behavior.
5. Introduce update methods for externally mutated row-locality counters before changing their storage representation.
6. Split `memlatstat_dram_access` internally into bank accounting, shader visualizer logging, access-type classification, and PTX source-line traffic accounting.
7. Move or explicitly document `visualizer_print` and `clear_L2_stats_pw` ownership; avoid leaving reset-on-print behavior invisible in `l2cache.cc`.
8. Replace raw arrays with typed containers only after dimensions are documented and direct external writes have been narrowed.
9. Add method precondition comments for timestamp-dependent hooks, especially `memlatstat_read_done` and `memlatstat_icnt2mem_pop`.

## 6. Do-Not-Touch Notes

- Do not casually change printed labels or table order in `memlatstat_print`; simulator tooling or regression scripts may parse stdout.
- Do not change the meaning of `gpgpu_memlatency_stat` or `GPU_MEMLATSTAT_MC` gates without checking legacy stat output.
- Preserve SST-mode behavior in `memlatstat_read_done` and `memlatstat_print`; SST uses a reduced latency-accounting path.
- Preserve the timing event measured by each timestamp subtraction. `mf->get_timestamp()` and `mf->get_return_timestamp()` are set by other pipeline stages.
- Do not change `LOGB2` bucket semantics until histogram consumers and golden outputs are updated together.
- Do not move row-locality counter updates out of FR-FCFS scheduling code unless the metric is intentionally redefined and re-baselined.
- Do not change visualizer reset timing for L2 per-window counters without checking AerialVision interval output.
- Do not change `dram_atom_size` scaling for bank read/write totals or access-type stats without validating DRAM traffic breakdowns.
- Do not replace raw arrays wholesale while other modules still index them directly; first create named access/update paths.
- Preserve PTX source-line DRAM traffic accounting from `memlatstat_dram_access` unless a new owner is introduced deliberately.
