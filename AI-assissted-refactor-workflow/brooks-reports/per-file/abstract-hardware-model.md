# Brooks Review Report: abstract_hardware_model

## 1. Scope

Inspected files:

- `gpu-simulator/gpgpu-sim/src/abstract_hardware_model.h`
- `gpu-simulator/gpgpu-sim/src/abstract_hardware_model.cc`

Brief call-site/context checks:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` calls `warp_inst_t::generate_mem_accesses()` during functional execution and uses `warp_inst_t::do_atomic()` through pipeline/writeback paths.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_fetch.cc`, `l2cache.cc`, and `shader.cc` depend on `warp_inst_t` atomic callback behavior.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc` defines `increment_x_then_y_then_z()` and uses checkpoint load paths.
- `gpu-simulator/gpgpu-sim/src/cuda-sim/cuda-sim.cc` owns many `gpgpu_t` texture and memory operations declared in this header.
- Many core headers include `abstract_hardware_model.h`, including `shader.h`, `gpu-sim.h`, `mem_fetch.h`, `gpu-cache.h`, `cuda-sim.h`, `ptx_ir.h`, and `stream_manager.h`.

These files form a central simulator model header/implementation pair for instruction metadata, warp instructions, memory accesses, kernel launch state, SIMT reconvergence, functional GPU memory, texture bindings, checkpoint helpers, and core execution helpers.

## 2. Responsibility Summary

This module appears to own the common data model shared between functional simulation, timing simulation, CUDA runtime emulation, memory coalescing, texture binding snapshots, kernel/CTA/thread iteration, SIMT reconvergence, and register pipeline containers. It is less an "abstract hardware model" in the narrow sense and more a cross-layer simulator substrate: low-level instruction/memory representations, runtime launch bookkeeping, callback dispatch, checkpoint serialization, and several pieces of execution control all meet here.

That centrality makes the file valuable but fragile. It hides substantial simulator semantics behind public structs/classes, while also exposing many concrete fields and container types directly to downstream modules.

## 3. Main Findings

### Finding 1: Header is a shared god module

- Issue name: Shared god header with many independent responsibilities
- Category: mixed responsibilities / cognitive overload / dependency disorder
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names:
  - `abstract_hardware_model.h` declares hardware limits, memory-space enums, power coefficients, `kernel_info_t`, `core_config`, `simt_stack`, `gpgpu_functional_sim_config`, `gpgpu_t`, texture structs, `memory_space_t`, `mem_access_t`, `inst_t`, `warp_inst_t`, `checkpoint`, `core_t`, and `register_set`.
  - Direct include fan-out is broad: `shader.h`, `gpu-sim.h`, `mem_fetch.h`, `gpu-cache.h`, `cuda-sim.h`, `ptx_ir.h`, `memory.h`, `stream_manager.h`, and others include it.
- Symptom: A single header publishes several unrelated concepts: runtime kernel lifecycle, memory transaction shape, instruction decoding state, texture binding maps, SIMT stack mechanics, checkpoint IO, core execution, and pipeline register storage.
- Consequence: Any change to one concept can trigger recompilation and review across much of the simulator. Developers must understand unrelated domains before safely editing a focused behavior, which raises change propagation risk and makes future extraction harder.
- Suggested remedy: Later, split by stable conceptual boundaries with compatibility wrappers: instruction/memory access model, SIMT stack/core execution helpers, kernel launch/runtime state, texture binding state, and checkpoint IO. Start with leaf abstractions that have few callers, not with the whole header.
- Validation if refactored later: Confirm identical simulator outputs for representative PTX/SASS traces, compile all downstream include users, and compare generated memory transactions, kernel IDs, stream behavior, and stats counters before/after.
- Skill rule to extract: If one header exports more than one simulator layer's vocabulary, mark it as a change-propagation hotspot and prefer boundary-preserving extractions over behavior edits.

### Finding 2: Memory coalescing logic is long, duplicated, and semantics-dense

- Issue name: Duplicated coalescing setup across normal and atomic paths
- Category: duplicated logic / cognitive overload / fragile trace handling
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names:
  - `warp_inst_t::generate_mem_accesses()` dispatches shared, texture, constant, global, local, and param-space behavior in one long routine.
  - `warp_inst_t::memory_coalescing_arch()` and `warp_inst_t::memory_coalescing_arch_atomic()` repeat segment-size selection based on `gpgpu_coalesce_arch`, `gmem_skip_L1D`, `cache_op`, and `data_size`.
  - Both paths feed `memory_coalescing_arch_reduce_and_send()`, but construct transactions differently.
- Symptom: The normal and atomic coalescing functions duplicate architectural segmentation knowledge while differing in subtle transaction conflict behavior. `generate_mem_accesses()` also mixes memory-space classification, shared-memory bank conflict modeling, stats updates, cache block grouping, queue mutation, and idempotence control.
- Consequence: Adding or adjusting a memory coalescing architecture, sector size, local-memory split rule, or trace-driven multi-address behavior requires coordinated edits across multiple dense routines. A partial edit could silently alter memory transaction counts or byte masks while preserving compilation.
- Suggested remedy: Extract pure helper functions first: segment sizing, access-type classification, shared-memory bank conflict counting, cache-block grouping, and transaction reduction. Keep `warp_inst_t` mutation at the edges until the extracted logic is well covered.
- Validation if refactored later: Golden-test memory transaction address, size, active mask, byte mask, sector mask, queue length, `cycles`, and uncoalesced/shared-bank stats for global, local, param-local, const, texture, shared, atomic, and cross-segment accesses.
- Skill rule to extract: When two simulator paths duplicate architectural constants or segmentation rules but differ in queue construction, refactor only after creating transaction-level golden tests.

### Finding 3: Initialization and lifetime ownership are implicit

- Issue name: Raw ownership and partial initialization contracts
- Category: unclear ownership/lifetime / hidden ordering dependencies
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names:
  - `kernel_info_t` owns `m_param_mem` through `new memory_space_impl<8192>` and deletes it in `~kernel_info_t()`, but stores non-owning `function_info *`, parent/child `kernel_info_t *`, active `ptx_thread_info *`, and stream pointers.
  - `kernel_info_t::create_stream_cta()`, `get_default_stream_cta()`, and `destroy_cta_streams()` allocate streams and hand destruction to `g_stream_manager`.
  - `gpgpu_t` allocates `m_global_mem`, `m_tex_mem`, `m_surf_mem`, opens `ptx_inst_debug_file`, and stores texture attribute/info pointers, but its destructor is empty.
  - `warp_inst_t` has two constructors with different field initialization coverage; the default constructor leaves several fields unset compared with `warp_inst_t(const core_config *)`.
  - `register_set` allocates `warp_inst_t` objects with `new` and has no visible destructor reclaiming them.
- Symptom: Ownership is encoded in comments, call order, and destructor side effects rather than type structure. Several pointer members can be owning, borrowed, or manager-owned depending on context.
- Consequence: Future refactors can easily introduce leaks, double destroys, or use-after-free bugs, especially around dynamic parallelism streams, texture metadata, and pipeline register movement. Incomplete default initialization also makes object state depend on which constructor a caller happened to use.
- Suggested remedy: Document ownership per field before changing behavior. Later, introduce narrow owner wrappers or destructors for clearly owned allocations, and separate "borrowed context" pointers from owned resources. Normalize constructors without changing public layout in the first pass.
- Validation if refactored later: Run ASan/LSan where possible, stress CDP stream creation/destruction, texture bind/unbind/rebind paths, checkpoint/resume, and register pipeline movement. Verify no changes to stream registration order or kernel completion callbacks.
- Skill rule to extract: Flag any simulator class that mixes `new`/`delete`, manager-owned raw pointers, and borrowed context pointers without explicit ownership comments before recommending RAII migration.

### Finding 4: Kernel metadata duplicates launch and texture snapshot knowledge

- Issue name: Parallel kernel constructors duplicate launch initialization
- Category: duplicated knowledge / hidden ordering dependencies
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names:
  - The two `kernel_info_t` constructors repeat setup for `m_kernel_entry`, grid/block dimensions, `m_next_cta`, `m_next_tid`, running core count, UID allocation, param memory allocation, parent kernel state, launch latency, TB latency, and `cache_config_set`.
  - Only the texture-snapshot constructor initializes `m_NameToCudaArray` and `m_NameToTextureInfo`.
  - The stream-ID constructor initializes `m_streamID`; the texture-snapshot constructor does not visibly initialize `m_streamID`.
- Symptom: Common launch-state setup is copied between constructors, while mode-specific state is interleaved with common state.
- Consequence: A future change to kernel launch bookkeeping, latency accounting, UID allocation, or CTA/thread cursor initialization can be applied to one constructor but missed in the other. If callers assume `get_streamID()` is always valid, the texture-snapshot path is particularly fragile.
- Suggested remedy: Extract a private common initializer or delegating constructor that initializes every invariant field once, then layer stream and texture snapshot setup explicitly. Preserve the current API until call sites are audited.
- Validation if refactored later: Compare kernel UID assignment, stream IDs, `m_kernel_TB_latency`, CTA iteration, texture snapshot behavior, and parent/child CDP behavior for kernels launched with and without texture binding snapshots.
- Skill rule to extract: Constructor pairs that initialize the same domain object for different modes should be checked for missing-field drift, especially when public getters expose the duplicated state.

### Finding 5: Checkpoint and SIMT resume parsing are fragile text protocols

- Issue name: Ad hoc checkpoint parsing with assert-only failure handling
- Category: fragile config/stat/trace handling / cognitive overload
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names:
  - `checkpoint::load_global_mem()` reads lines into fixed buffers, tokenizes with `strtok`, infers address records from leading `g`, `s`, or `l`, and writes 4-byte chunks to memory.
  - `simt_stack::resume()` reads fixed-width text fields with `strtok` and `atoi`, assuming token count, order, and valid values.
  - `simt_stack::print_checkpoint()` defines the matching text output shape, but the format is not centralized.
- Symptom: Serialization and parsing knowledge is duplicated between print/load paths and represented as positional text with minimal validation.
- Consequence: Small formatting changes, wider numeric values, malformed checkpoint files, or mixed checkpoint versions can fail through assertions or silently produce wrong simulator state. Future refactors could also change one side of the format without updating the other.
- Suggested remedy: Define small named parse/write helpers for checkpoint records and SIMT stack entries. Keep the text format stable, but centralize field order and validation.
- Validation if refactored later: Round-trip checkpoint files for global/local/shared memory and SIMT stacks, include malformed-line tests, and compare resumed PC, reconvergence PC, active masks, call depth, branch divergence cycle, warp ID, and warp size.
- Skill rule to extract: Treat simulator checkpoint and trace text as versioned protocols; never refactor parsing or printing without round-trip and malformed-input checks.

### Finding 6: Public mutable fields leak invariants across modules

- Issue name: Data model exposes mutation-heavy internals
- Category: dependency disorder / change propagation risk
- Risk level: medium
- Refactor suitability: avoid initially
- Evidence with file/function/class names:
  - `inst_t` exposes decoded instruction fields directly: `pc`, `op`, barrier/reduction fields, operand arrays, memory space, cache op, latency, initiation interval, and register bank data.
  - `warp_inst_t` exposes CDP and dependency-barrier flags publicly: `m_is_cdp`, `m_is_ldgsts`, `m_is_ldgdepbar`, `m_is_depbar`, and `m_depbar_group_no`.
  - `gpgpu_t` exposes checkpoint and cycle fields publicly, while also declaring memory and texture operations.
  - `kernel_info_t` exposes launch/start/end cycle, launch latency, cache config, and kernel TB latency publicly.
- Symptom: Many simulator invariants are maintained by convention across callers rather than through methods that encode valid state transitions.
- Consequence: External modules can rely on incidental representation details, creating Hyrum's-Law contracts. Tightening encapsulation later may break consumers that mutate fields in undocumented order.
- Suggested remedy: Do not attempt a broad encapsulation sweep first. Instead, inventory actual external writes, add intent-revealing accessors only around one invariant at a time, and preserve field layout until tests prove behavior parity.
- Validation if refactored later: Use compiler-assisted call-site migration, then compare full simulator stats and traces. Pay special attention to decoded instruction fields written by PTX/SASS parsing and pipeline stages.
- Skill rule to extract: Public mutable simulator fields are not automatically easy encapsulation targets; first map write sites and identify the invariant each write participates in.

### Finding 7: Atomic callback behavior has hidden timing/order contracts

- Issue name: Atomic callback execution depends on scattered call sites
- Category: hidden ordering dependencies / change propagation risk
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names:
  - `warp_inst_t::do_atomic()` executes per-lane callbacks when `m_isatomic`, `should_do_atomic`, and active masks allow it.
  - `warp_inst_t::broadcast_barrier_reduction()` repeats nearly the same callback execution loop without the same guard conditions.
  - Call sites include `shader.cc` writeback paths, `mem_fetch::do_atomic()`, `l2cache.cc`, and `cuda-sim.cc` forced functional execution.
- Symptom: Callback execution semantics are spread across instruction state, memory fetches, cache return paths, shader writeback, and CUDA simulation paths. The distinction between normal atomics, forced atomics, and barrier reduction callback broadcast is implicit.
- Consequence: Moving or deduplicating callback code could execute atomics too early, too late, twice, or not at all. Barrier reductions may also diverge from atomic callback rules if one loop changes and the other does not.
- Suggested remedy: Before refactoring, write down the callback lifecycle as a state machine: registration, masking, memory-system ownership, forced execution, and reduction broadcast. Extract the common callback invocation helper only after preserving the current guard differences.
- Validation if refactored later: Test global atomic operations through functional and timing paths, memory-system-delayed atomics, forced atomic execution, inactive-lane masking, and barrier reduction callbacks.
- Skill rule to extract: When callback execution is reachable from both functional and timing paths, preserve call ordering as a first-class simulator semantic.

## 4. Cross-File Dependencies

Important dependencies and callers/callees visible from the scan:

- `abstract_hardware_model.cc` depends on `gpgpu_context`, `cuda-sim`, `memory`, `ptx-stats`, `ptx_ir`, `gpu-sim`, `gpgpusim_entrypoint`, and `option_parser`.
- `gpgpu-sim/shader.cc` calls `warp_inst_t::generate_mem_accesses()`, `warp_inst_t::do_atomic()`, and `warp_inst_t::broadcast_barrier_reduction()`.
- `gpgpu-sim/mem_fetch.cc` calls `warp_inst_t::do_atomic()` through `mem_fetch::do_atomic()`.
- `gpgpu-sim/l2cache.cc` and shader pipeline paths trigger atomic completion callbacks.
- `gpgpu-sim/gpu-sim.cc` defines `increment_x_then_y_then_z()` declared in the header and uses checkpoint loading for local/shared state.
- `cuda-sim/cuda-sim.cc` implements many `gpgpu_t` methods declared here, including texture binding/unbinding and global memory operations.
- `cuda-sim/cuda_device_runtime.cc` depends on `kernel_info_t::cta_has_stream()` for CDP stream validation.
- Headers across timing, memory, CUDA simulation, stats, hashing, and stream management include this header directly, making it a compile-time and conceptual dependency hub.

## 5. Recommended Future Refactor Actions

1. Add characterization tests or golden traces around `warp_inst_t::generate_mem_accesses()` before any memory coalescing edits.
2. Extract pure segment-size and access-type helper functions from coalescing code without changing queue mutation.
3. Introduce a private common initializer for `kernel_info_t` constructors and verify all fields are initialized consistently.
4. Write ownership comments for raw pointers in `kernel_info_t`, `gpgpu_t`, `warp_inst_t`, `core_t`, and `register_set` before RAII changes.
5. Centralize checkpoint/SIMT stack record parse and write helpers while preserving current text format.
6. Build an include-dependency map for `abstract_hardware_model.h` and split only leaf types first.
7. Inventory external writes to public fields in `inst_t`, `warp_inst_t`, `kernel_info_t`, and `gpgpu_t` before introducing accessors.
8. Document the atomic callback lifecycle across functional execution, memory fetch, cache, and shader writeback paths.

## 6. Do-Not-Touch Notes

- Do not casually change memory coalescing transaction formation, segment reduction, byte masks, sector masks, or active masks; these affect timing, stats, and trace comparability.
- Do not change the order or conditions for atomic callback execution without validating functional and timing paths.
- Do not alter CTA/thread iteration semantics from `increment_x_then_y_then_z()` or `kernel_info_t` cursors without checking launch scheduling.
- Do not change texture binding snapshot behavior at kernel launch; asynchronous bind/unbind semantics depend on the snapshot maps.
- Do not remove asserts or convert them to recoverable errors in simulator-invariant paths without deciding whether the failure is user input, trace corruption, or internal bug detection.
- Do not change checkpoint text formats casually; existing checkpoint/resume files may be relying on positional fields.
- Do not make broad public-field encapsulation changes in one patch; downstream modules likely rely on current representation and mutation order.
- Do not change stream creation/destruction ownership in CDP paths without validating `stream_manager` registration and finished-kernel notification behavior.
