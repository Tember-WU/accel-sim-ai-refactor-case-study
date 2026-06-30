# Brooks Review Report: gpgpu-sim gpu-cache

## 1. Scope

Inspected files:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.h`: declares cache block states, line/sector cache blocks, cache configuration parsing, tag array, MSHR table, cache statistics, baseline/read-only/data/L1/L2 cache classes, texture cache, and cache event helpers.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc`: implements set-index hashing, tag probing/allocation/fill/flush behavior, MSHR readiness, cache stats aggregation/printing, baseline cache fill/cycle behavior, data-cache read/write policy handling, and texture-cache request/reorder behavior.

Brief call-site inspection:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` constructs `read_only_cache`, `tex_cache`, and `l1_cache`; calls cache `access`, `fill`, `cycle`, `next_access`, `flush`, `invalidate`, and stats methods from fetch/LDST paths.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/l2cache.cc` constructs `l2_cache`; drives `cache_cycle`, fill routing, miss queue pressure, forced tag access for memcopies, flush/invalidate, and L2 stat accumulation.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc` registers cache config options, mutates adaptive L1D cache config between kernels, and consumes aggregated L1/L2 cache stats.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.h` and `l2cache.h` expose cache pointers/configs as part of shader and memory-partition ownership.

## 2. Responsibility Summary

`gpu-cache` owns most timing-level cache behavior in GPGPU-Sim: address-to-tag/set mapping, cache-line and sector state, replacement candidate selection, MSHR merge/ready behavior, miss queue emission, fill completion, write policy semantics, read-only and texture-cache behavior, bandwidth port accounting, and cache statistics.

The module is also a convergence point for simulator integration concerns: it parses cache config strings, reaches into `mem_fetch`, allocates replacement `mem_fetch` objects, updates global GPU aggregate stats, logs visualizer stats through `shader_cache_access_log`, and exposes cache state to shader and L2 partition pipelines. This makes it a high-value but high-risk future refactor target: many local side effects are externally observable as timing, stalls, or reported stats.

## 3. Main Findings

### Finding 1: The header is a multi-subsystem implementation surface

- Issue name: `gpu-cache.h` concentrates config parsing, block behavior, stats containers, and cache APIs
- Category: cognitive overload / mixed responsibilities / dependency disorder
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpu-cache.h` defines `line_cache_block` at line 172, `sector_cache_block` at line 285, `cache_config::init` at line 569, `mshr_table` at line 1024, `cache_stats` at line 1204, `baseline_cache` at line 1280, `data_cache` at line 1509, and `tex_cache` at line 1751.
- Symptom: A maintainer reading the public cache boundary must absorb low-level block state machines, parser grammar, mutable config fields, stats storage, inheritance hierarchy, and nested FIFO implementations in one header.
- Consequence: Small interface changes carry broad compile and review blast radius. The header also makes internal design choices easy to depend on because many concepts are declared together and several fields are exposed or friended.
- Suggested remedy: Later, split declarations by responsibility only after characterization exists: cache block types, config parsing, stats, tag/MSHR internals, and public cache interfaces. Start with moving implementation-heavy inline bodies to `.cc` without changing class layout.
- Validation if refactored later: Full simulator compile plus before/after cache stats, miss status, stall reasons, and memory request traces for L1I, L1C, L1D, L1T, and L2 configurations.
- Skill rule to extract: Treat large simulator headers as dependency surfaces; first separate implementation bodies from declarations, then split ownership boundaries one at a time.

### Finding 2: `tag_array::probe` mixes hit classification, replacement policy, and dirty-line throttling

- Issue name: Tag probing decides too many cache behaviors at once
- Category: cognitive overload / mixed responsibilities / hidden ordering dependencies
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `tag_array::probe` in `gpu-cache.cc` lines 246-333 computes set/tag, classifies `HIT`, `HIT_RESERVED`, `SECTOR_MISS`, and `MISS`, selects invalid or victim lines, applies LRU/FIFO replacement, and filters replacement candidates using `m_dirty` and `m_config.m_wr_percent`.
- Symptom: A function named `probe` is not just querying tag state; it also chooses a future allocation index and encodes write-ratio backpressure semantics.
- Consequence: A future change to hit semantics, sector readability, replacement, or dirty-line policy can accidentally affect the others. Because callers often pass `probe_mode` or immediately call `access`, these implicit decisions become hard to validate by local reasoning.
- Suggested remedy: Later, extract side-effect-free helpers for status classification and replacement candidate selection. Preserve the returned `idx` semantics exactly during the first extraction.
- Validation if refactored later: Compare per-access `cache_request_status`, selected cache index, dirty-line count, LRU/FIFO victim choice, and write-ratio behavior across normal and sector caches.
- Skill rule to extract: In cache code, separate tag-status classification from victim selection before changing either behavior.

### Finding 3: Writeback request construction is duplicated across miss handlers

- Issue name: Evicted-block writeback emission repeats allocator and address-fixup logic
- Category: duplicated logic / duplicated knowledge / change propagation
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: Writeback `mem_fetch` creation and `set_chip`/`set_partition` fixup appears in `wr_miss_wa_naive` around `gpu-cache.cc` lines 1581-1591, `wr_miss_wa_fetch_on_write` around lines 1635-1645 and 1712-1722, `wr_miss_wa_lazy_fetch_on_read` around lines 1780-1790, and `rd_miss_base` around lines 1864-1874.
- Symptom: The same knowledge about evicted block address, writeback access type, byte/sector masks, modified size, stream ID, GPU cycle timestamp, and advanced L2 hashing chip/sub-partition correction is copied into multiple policy branches.
- Consequence: A future fix to writeback metadata or memory partition routing can easily land in one miss path and not another, producing policy-specific correctness or timing drift.
- Suggested remedy: Later, introduce a private `make_writeback_request` or `send_writeback_if_needed` helper owned by `data_cache`, with all current arguments preserved and no policy decisions hidden inside it.
- Validation if refactored later: Compare writeback counts, writeback addresses, byte/sector masks, chip/sub-partition IDs, miss queue contents, and stats for read misses plus each write-allocate policy.
- Skill rule to extract: When simulator request fabrication is duplicated, centralize construction metadata before changing policy logic.

### Finding 4: Fill paths encode fragile ownership and ordering assumptions

- Issue name: Sector split fills depend on `m_extra_mf_fields`, original request pointers, and manual deletes
- Category: unclear ownership/lifetime / hidden ordering dependencies
- Risk level: high
- Refactor suitability: avoid
- Evidence with file/function/class names: `baseline_cache::fill` in `gpu-cache.cc` lines 1231-1275 and `tex_cache::fill` lines 2103-2127 decrement `pending_read`, delete child `mem_fetch` objects, swap back to `get_original_mf()`, restore request address/data size, mark MSHRs ready or ROB entries ready, and erase extra fields. New split requests are allocated in `wr_miss_wa_fetch_on_write` lines 1685-1691 and `wr_miss_wa_naive` lines 1556-1561.
- Symptom: Request lifetime is tracked by raw pointers and side maps keyed by either original or child `mem_fetch` pointers. Correctness depends on child fills arriving until `pending_read` reaches zero before the original request is completed.
- Consequence: Refactoring fill order, deleting at a different point, or changing map keys can cause leaks, double deletes, missing fills, incorrect original request restoration, or changed MSHR/ROB readiness timing.
- Suggested remedy: Do not refactor this first. Later, document ownership transitions for original and child `mem_fetch` objects and add characterization traces before considering a small wrapper for split-fill bookkeeping.
- Validation if refactored later: Stress sector L1-to-sector L2 paths, texture sector FIFO paths, partial-sector fills, atomics, and multiple merged MSHR responses; compare deletion/ready order under ASAN if available.
- Skill rule to extract: Pointer lifetime in split-request simulator paths must be documented and characterized before any ownership abstraction is introduced.

### Finding 5: Cache statistics storage, aggregation, and formatting are intertwined

- Issue name: `cache_stats` owns data layout, mutation, aggregation, validation, and text output
- Category: fragile stat/trace handling / mixed responsibilities / duplicated knowledge
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `cache_stats` in `gpu-cache.h` line 1204 stores stream-indexed nested vectors; `inc_stats`, `inc_stats_pw`, and `inc_fail_stats` initialize similar matrices; `operator+` at `gpu-cache.cc` line 777 and `operator+=` at line 861 duplicate merge logic; `print_stats`, `print_fail_stats`, `get_sub_stats`, and `get_sub_stats_pw` reinterpret status/type combinations for different consumers.
- Symptom: The same dimensions (`streamID`, `NUM_MEM_ACCESS_TYPE`, cache statuses, fail reasons) are initialized, merged, and printed in several places with hand-written loops.
- Consequence: Adding a cache status, fail reason, or access type risks incomplete initialization, incorrect aggregation, or output drift. Stats changes are particularly risky because simulator reports may be treated as golden results.
- Suggested remedy: Later, extract matrix initialization and merge helpers inside `cache_stats` first. A later stats snapshot can separate reporting from storage while preserving exact output names.
- Validation if refactored later: Golden-compare `Cache_stats`, `Cache_fail_stats`, per-window stats, aggregate L1/L2 stats, and power/stat consumers across multiple streams.
- Skill rule to extract: Refactor simulator stats by centralizing data-shape operations before changing any printed or aggregated metric.

### Finding 6: Config parsing and mutable adaptive config are tightly coupled to cache internals

- Issue name: `cache_config::init` parses grammar, validates policy combinations, and exposes internals to many friends
- Category: fragile config handling / dependency disorder / change propagation
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `cache_config::init` in `gpu-cache.h` lines 569-758 parses the config string with `sscanf`, maps single-character policy tokens, rewrites streaming allocation policy, validates deadlock-prone combinations, sets line/sector dimensions, and stores many protected fields accessed by friend classes listed at lines 897-904. `gpu-sim.cc` lines 1391-1433 re-initializes L1D config dynamically for kernel-specific cache modes, and `shader.cc` lines 3591-3626 mutates associativity/allocation policy for adaptive streaming cache behavior.
- Symptom: Cache behavior depends on a mutable config object shared by caches, tag arrays, bandwidth management, shader setup, and GPU-level cache-mode switching.
- Consequence: A seemingly local config refactor can break adaptive cache resizing, streaming allocation, MSHR parameter stability, or deadlock guards. The friend list makes it unclear which fields are stable API versus internal representation.
- Suggested remedy: Later, add narrow accessor/query methods for policy combinations before encapsulating fields. Keep dynamic L1D config reinitialization and `m_mshrs.check_mshr_parameters` behavior intact.
- Validation if refactored later: Run configs covering disabled caches, normal/sector caches, streaming cache, PrefL1/PrefShared modes, adaptive cache config, and invalid policy combinations; compare config-derived associativity, allocation policy, MSHR parameters, and asserts.
- Skill rule to extract: Mutable simulator config objects should gain query methods before field encapsulation; adaptive reconfiguration paths are part of the behavior.

### Finding 7: Access policy dispatch hides a large state machine behind function pointers

- Issue name: Data-cache write/read policies are scattered across many small handlers with shared side effects
- Category: cognitive overload / change propagation / hidden ordering dependencies
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `data_cache::init` in `gpu-cache.h` lines 1528-1572 sets member-function pointers for write hit and write miss policies; `process_tag_probe` in `gpu-cache.cc` lines 1929-1974 dispatches on hit/miss and read/write; handlers from `wr_hit_wb` through `rd_miss_base` lines 1450-1880 update tag state, dirty counts, MSHRs, miss queues, writebacks, readability flags, and stats.
- Symptom: The policy matrix is compact at the dispatch point but spread across many methods with repeated side effects and different failure-stat handling.
- Consequence: Adding a policy or changing a shared side effect requires understanding the whole policy matrix. Missing one handler can create only-under-one-policy simulation divergence.
- Suggested remedy: Later, build a behavior table in documentation or tests before changing code. Extract shared mechanics, such as dirty marking or writeback emission, before changing dispatch structure.
- Validation if refactored later: Compare every supported write policy and write-allocate policy combination for status returns, fail reasons, MSHR usage, miss queue entries, dirty/readable masks, and cache events.
- Skill rule to extract: For config-dispatched state machines, map the policy matrix and shared side effects before introducing new abstractions.

### Finding 8: L1, L2, read-only, and texture caches share event/stat vocabulary but not one lifecycle model

- Issue name: Similar cache interfaces have different readiness and fill semantics
- Category: duplicated knowledge / dependency disorder / cognitive overload
- Risk level: medium
- Refactor suitability: avoid
- Evidence with file/function/class names: `baseline_cache::cycle` line 1216 drains miss queues and samples port utility; `read_only_cache::access` line 1883 returns `HIT` for immediate read-only hits; `data_cache::access` line 1977 uses `process_tag_probe`; `l1_cache::access` and `l2_cache::access` delegate at lines 2000 and 2009; `tex_cache::access` line 2021 never returns `HIT` and routes hits through fragment/result FIFOs; `tex_cache::cycle` line 2063 manages request FIFO, ROB, fragment FIFO, and result FIFO.
- Symptom: The public cache API looks uniform, but each cache type has different meanings for `HIT`, `HIT_RESERVED`, readiness, fill, and port availability.
- Consequence: Attempts to generalize L1/L2/read-only/texture cache behavior can silently break shader and memory-partition assumptions about when a request is ready and which status means stall versus completion.
- Suggested remedy: Avoid broad unification initially. Later, document each cache type's lifecycle contract and only extract common helpers where readiness semantics are identical.
- Validation if refactored later: Compare shader fetch, constant memory, texture memory, L1D, and L2 request lifecycles, including `access_ready`, `next_access`, fill routing, and stall classification.
- Skill rule to extract: A common interface does not imply common lifecycle semantics; document per-implementation status meanings before unifying cache classes.

### Finding 9: Small duplicated or suspicious details indicate report-sensitive behavior

- Issue name: Minor duplicate constants and stat formulas could mask legacy contracts
- Category: duplicated knowledge / fragile stat handling
- Risk level: low
- Refactor suitability: good
- Evidence with file/function/class names: `MAX_WARP_PER_SHADER` is defined three times in `gpu-cache.h` lines 550, 553, and 554. `tag_array::windowed_miss_rate` computes `n_miss` from `m_miss + m_sector_miss` and then adds `m_sector_miss` again at `gpu-cache.cc` lines 475-482, while `new_window` assigns `m_prev_snapshot_miss` twice at lines 485-489.
- Symptom: Some local code looks mechanically duplicated or stale, but it may feed visualizer/windowed stats rather than request correctness.
- Consequence: Cleanup is tempting, but changing formulas or macros can alter AerialVision/per-window output or compile expectations even when cache timing remains unchanged.
- Suggested remedy: Later, remove duplicate macro definitions and review windowed miss-rate math behind a stats golden test. Treat formula changes as behavior changes, not formatting cleanup.
- Validation if refactored later: Compare windowed cache stats, visualizer output, and any code relying on `MAX_WARP_PER_SHADER` after cleanup.
- Skill rule to extract: In simulator code, suspicious stats formulas need golden-output validation before being corrected.

## 4. Cross-File Dependencies

- `shader.cc` owns L1 instruction, constant, texture, and data cache instances; its fetch and LDST paths interpret cache request statuses as stalls, hits, misses, reservations, and delayed completions.
- `l2cache.cc` owns L2 cache instances inside `memory_sub_partition`; it calls `waiting_for_fill`, `fill_port_free`, `fill`, `cycle`, `data_port_free`, `access`, `flush`, `invalidate`, `get_stats`, and per-window stat methods.
- `gpu-sim.cc` registers cache option strings and write-ratio/bank/latency/adaptive-cache knobs, reinitializes L1D config for kernel cache preferences, and aggregates L1/L2 stats through `gpgpu_sim`.
- `shader.h` stores cache config objects and cache pointers as part of shader core and LDST unit state; adaptive cache config mutates `l1d_cache_config` before cache use.
- `mem_fetch` and `mem_access_t` supply address, masks, access type, stream ID, warp metadata, status transitions, original split-request links, and allocation metadata used throughout cache access/fill paths.
- `mem_fetch_allocator` fabricates writeback and write-allocate requests for data-cache miss handlers.
- `mem_fetch_interface` is the lower-level memory port used by baseline and texture caches; miss queues depend on `full` and `push` behavior.
- `stat-tool.h`, `shader_cache_access_log`, and cache stats print paths make hit/miss/fail counters externally observable.
- `hashing.h`, `addrdec.h`, and `linear_to_raw_address_translation` affect set-index selection, L2 partition-aware indexing, and chip/sub-partition correction for writebacks.
- Compile-time constants such as `SECTOR_SIZE`, `SECTOR_CHUNCK_SIZE`, `NUM_MEM_ACCESS_TYPE`, and cache status/fail enums are shared assumptions across cache blocks, stats, and callers.

## 5. Recommended Future Refactor Actions

1. Add characterization coverage for L1I, L1C, L1T, L1D, and L2 cache access/fill/status behavior before extracting helpers.
2. Move implementation-heavy inline code from `gpu-cache.h` to `gpu-cache.cc` where possible without changing class layout or public field access.
3. Extract `tag_array::probe` helpers for status classification and replacement candidate selection, preserving `idx` and status results exactly.
4. Centralize writeback `mem_fetch` construction and chip/sub-partition fixup in a private `data_cache` helper.
5. Centralize `cache_stats` matrix initialization and merge loops before changing any printed stats.
6. Document the data-cache policy matrix: read/write, hit/miss/sector miss/reservation fail, write policy, write-allocate policy, events, fail counters, and tag side effects.
7. Document split-request ownership for original and child `mem_fetch` objects in `baseline_cache::fill` and `tex_cache::fill`.
8. Add narrow query methods on `cache_config` for policy combinations before reducing friend access or hiding fields.
9. Treat texture cache as a separate lifecycle model; do not merge its hit/readiness behavior into baseline cache abstractions early.
10. Validate and then clean up duplicate macros and windowed miss-rate formulas as stats-affecting changes.

## 6. Do-Not-Touch Notes

- Do not casually change `cache_request_status` meanings; shader and memory-partition stall logic depend on exact distinctions among `HIT`, `HIT_RESERVED`, `MISS`, `SECTOR_MISS`, `MSHR_HIT`, and `RESERVATION_FAIL`.
- Do not reorder tag access, MSHR insertion, miss queue push, `mem_fetch::set_status`, event emission, or stats increments without trace comparison.
- Do not alter `m_extra_mf_fields` keying or child/original `mem_fetch` deletion timing without split-sector characterization.
- Do not assume texture cache hits can return `HIT`; comments and callers rely on texture hits becoming `HIT_RESERVED` until fragment/result FIFO completion.
- Do not change writeback chip/sub-partition correction for advanced L2 hashing without address-routing regression checks.
- Do not treat cache stats, fail stats, per-window stats, visualizer stats, or aggregate L1/L2 stats as secondary; they are simulator outputs.
- Do not encapsulate `cache_config` fields in one sweep; shader adaptive config and cache internals currently rely on mutable shared config state.
- Do not change dirty-line throttling via `m_wr_percent` inside replacement selection without workloads that exercise write-heavy L1D behavior.
- Do not modify `SECTOR_SIZE`/`SECTOR_CHUNCK_SIZE` assumptions or sector mask indexing without validating normal and sector cache block behavior.
- Do not broadly unify L1/L2/read-only/texture cache classes until their different lifecycle contracts are explicitly captured.
