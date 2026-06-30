# Brooks Review Report: gpu-simulator/trace-driven

## 1. Scope

Inspected files:
- `gpu-simulator/trace-driven/trace_driven.h`
- `gpu-simulator/trace-driven/trace_driven.cc`

Briefly followed important call sites in:
- `gpu-simulator/accel-sim.cc`
- `gpu-simulator/accel-sim.h`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.h`
- `gpu-simulator/trace-parser/trace_parser.cc`

This module provides the trace-driven variants of GPGPU-Sim/Accel-Sim kernel, warp, shader-core, cluster, and simulator objects. It converts parsed trace records into `warp_inst_t`-compatible instructions, wires trace-backed shader cores into the simulator, initializes per-warp trace streams, and adapts trace-mode execution to the existing fetch/decode/issue pipeline.

## 2. Responsibility Summary

The module appears to own trace-mode adaptation for the performance model: trace kernel metadata, opcode-map selection, trace instruction decoding, trace latency configuration, warp trace cursor state, trace-backed shader-core creation, trace-backed warp initialization, and trace-mode substitutes for functional execution and SIMT-stack behavior.

That is a broad ownership surface. The useful conceptual center is "translate trace records into the existing shader pipeline contract," but the file also owns configuration parsing, binary-version dispatch, object construction, memory-space classification, power-model opcode specialization, and dynamic instruction lifetime.

## 3. Main Findings

### Finding 1: Monolithic Trace Instruction Decoder

- Issue name: Monolithic trace instruction decoder
- Category: Cognitive overload / mixed responsibilities
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `trace_warp_inst_t::parse_from_trace_struct` in `trace_driven.cc` lines 155-407.
- Symptom: One long method initializes base instruction fields, active masks, opcode lookup, power-model specialization, register mapping, latency lookup, memory address loading, memory-space classification, barrier handling, LDGSTS/DEPBAR flags, and FP16 throughput adjustment.
- Consequence: Adding or validating one instruction semantic requires reading unrelated logic and risks changing decode, memory, latency, and power behavior together. The function is also a high-conflict area for future ISA work.
- Suggested remedy: Later extract behavior-preserving helpers around stable sub-decisions: common field initialization, opcode/power classification, register mapping, memory operand classification, synchronization special cases, and throughput overrides. Keep the public `parse_from_trace_struct` contract as the orchestration point during the first refactor.
- Validation if refactored later: Run trace-driven baseline comparisons for representative memory, atomic, barrier, tensor, specialized-unit, and FP16 traces. Add characterization checks for parsed `op`, `sp_op`, `memory_op`, `space`, `cache_op`, `latency`, `initiation_interval`, and LDGSTS/DEPBAR flags.
- Skill rule to extract: Flag any trace instruction parsing routine over 100 lines that mutates both ISA classification and simulator execution state; recommend extracting decision-specific helpers before adding new opcodes.

### Finding 2: Opcode, Memory, Power, and Latency Knowledge Are Interleaved

- Issue name: Interleaved trace semantics
- Category: Duplicated knowledge / change propagation risk
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `get_oprnd_type` in `trace_driven.cc` lines 132-153, `trace_warp_inst_t::parse_from_trace_struct` lines 192-244 and 253-404, `trace_config::set_latency` lines 467-505, and ISA opcode maps included at lines 43-49.
- Symptom: The same instruction category decision flows through several representations: opcode maps choose `opcode_category`, `get_oprnd_type` maps categories to operand classes, special opcode strings override power-model `sp_op`, `trace_config::set_latency` maps categories to latency, and the large switch maps concrete opcodes to memory/cache/barrier behavior.
- Consequence: A new opcode or category can be partially integrated and still compile, producing silent simulator drift: correct decode with wrong latency, correct latency with wrong power class, or correct memory operation with wrong cache policy.
- Suggested remedy: Later introduce a single trace instruction classification table or descriptor object that groups opcode category, operand type, latency category, power specialization, and memory behavior where practical. Start with read-only characterization around existing decisions before consolidation.
- Validation if refactored later: Build an opcode classification fixture from existing trace opcode maps and assert that representative opcodes preserve category, operand type, memory/cache state, and latency selection.
- Skill rule to extract: When a simulator file maps the same opcode/category through three or more independent switches or maps, flag it as duplicated domain knowledge and require characterization before consolidation.

### Finding 3: Dynamic Instruction Ownership Is an Implicit Fetch/Issue Contract

- Issue name: Raw pointer lifetime crosses pipeline stages
- Category: Unclear ownership/lifetime / hidden ordering dependency
- Risk level: high
- Refactor suitability: avoid for casual refactors
- Evidence with file/function/class names: `trace_shd_warp_t::get_next_trace_inst` allocates `new trace_warp_inst_t` at `trace_driven.cc` lines 60-68; `trace_shader_core_ctx::get_next_inst` returns it as `const warp_inst_t *` at lines 582-600; `trace_shader_core_ctx::issue_warp` deletes `pI` after delegating to `shader_core_ctx::issue_warp` at lines 660-668. The base `shader_core_ctx::decode` may request two instructions and stores the returned pointers in the warp instruction buffer.
- Symptom: Ownership is not expressed in the type system. The instruction is heap-allocated in the warp, passed through the base decode/scheduler path as a const raw pointer, copied into a pipeline register during issue, and then deleted by the trace-mode override.
- Consequence: Any future change to decode buffering, scheduler issue behavior, dual-issue paths, or early returns can leak, double-delete, or delete an instruction still assumed live by base GPGPU-Sim code.
- Suggested remedy: Do not change this casually. If refactored later, first document the ownership contract at the override boundary, then consider a narrow owner wrapper inside trace-mode ibuffer handling or a trace-specific allocation pool with explicit release at issue.
- Validation if refactored later: Run ASan/LSan or equivalent on trace-driven simulations with single-issue, dual-decode, memory, and scheduler-stall scenarios. Confirm no leaks or use-after-free and no change in instruction counts.
- Skill rule to extract: Flag any trace-mode `get_next_inst` implementation that returns heap-allocated raw pointers and relies on a later virtual `issue_warp` override for deletion.

### Finding 4: Trace Initialization Depends on Ordering Across Base Class and Parser State

- Issue name: Hidden trace launch ordering
- Category: Hidden ordering dependency / fragile trace handling
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `trace_shader_core_ctx::init_warps` calls `shader_core_ctx::init_warps` before `init_traces` in `trace_driven.cc` lines 567-580; `init_traces` clears warp traces, passes their vectors to `trace_kernel_info_t::get_next_threadblock_traces`, then calls `get_start_trace_pc` and `set_kernel` at lines 608-625. `trace_shd_warp_t::get_start_trace_pc` asserts non-empty traces at lines 81-84.
- Symptom: Correct behavior requires base warp initialization to run before trace vectors are filled, parser output to contain at least one instruction per initialized warp, and `set_kernel` to happen before `get_next_trace_inst` needs `m_kernel_info`.
- Consequence: Empty trace blocks, parser changes, or a future reordering in launch initialization fail via assertions or null dereferences rather than a local, diagnosable trace-mode error.
- Suggested remedy: Later encapsulate trace warp loading into a small operation that validates parser output, assigns kernel ownership before first use, and reports kernel/CTA/warp context on failure.
- Validation if refactored later: Characterize normal CTA launch, empty or truncated trace input, partial warp CTAs, and concurrent kernel windows. Preserve existing successful baseline outputs while improving failure locality.
- Skill rule to extract: Flag any trace initialization path where parser-filled vectors are immediately dereferenced by assertion without contextual validation.

### Finding 5: Trace Config Parsing Has No Local Validation

- Issue name: Fragile latency config parsing
- Category: Fragile config handling / duplicated knowledge
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `trace_config::reg_options` in `trace_driven.cc` lines 411-452, `trace_config::parse_config` lines 454-466, and `trace_config::set_latency` lines 467-505.
- Symptom: Latency/initiation options are stored as raw `char *`, parsed with unchecked `sscanf`, and copied into parallel scalar fields and arrays. Invalid strings, missing fields, zero initiation values, or stale defaults are not rejected locally.
- Consequence: Bad trace config can silently produce default, uninitialized, or nonsensical timing state that later looks like a simulator modeling issue rather than a configuration error.
- Suggested remedy: Later extract a small `latency,initiation` parser that returns success/failure with option name context, validates positive values, and stores category latency settings in one indexed structure instead of parallel fields.
- Validation if refactored later: Add config parser characterization for valid defaults, architecture trace config files, malformed values, missing commas, zero values, and specialized-unit indices.
- Skill rule to extract: Flag unchecked `sscanf` config parsing into simulator timing fields, especially when option strings encode multiple values.

### Finding 6: Trace-Mode Subclasses Recreate Base Simulator Wiring

- Issue name: Parallel simulator construction hierarchy
- Category: Dependency disorder / change propagation
- Risk level: medium
- Refactor suitability: avoid unless coordinated with GPGPU-Sim integration
- Evidence with file/function/class names: `trace_gpgpu_sim::createSIMTCluster` in `trace_driven.cc` lines 508-514 mirrors cluster allocation; `trace_simt_core_cluster::create_shader_core_ctx` lines 516-524 mirrors `exec_simt_core_cluster::create_shader_core_ctx` in `shader.cc`; constructors in `trace_driven.h` lines 165-202 call creation methods during construction.
- Symptom: Trace mode uses a parallel subclass hierarchy to replace simulator, cluster, shader-core, and warp types, while relying on base class initialization order and protected members.
- Consequence: Changes to base simulator construction, cluster ordering, scheduler creation, or warp allocation must be propagated into the trace-mode hierarchy. A missed update can break only trace-driven mode.
- Suggested remedy: Treat this as an integration boundary, not a quick cleanup. Later consider a factory hook for shader-core/warp creation so exec and trace modes share cluster allocation flow while differing only at object construction points.
- Validation if refactored later: Compare core counts, cluster/core simulation order, scheduler initialization, warp counts, and baseline kernel statistics across exec-compatible and trace-driven configurations.
- Skill rule to extract: Flag parallel subclass hierarchies that duplicate simulator object construction and access base protected storage directly.

### Finding 7: Trace Kernel Metadata Exposes Internals via Friendship and Raw Pointers

- Issue name: Broad metadata intimacy
- Category: Unclear ownership/lifetime / dependency disorder
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `trace_kernel_info_t` stores raw `trace_config *`, `trace_parser *`, and `kernel_trace_t *` in `trace_driven.h` lines 107-111; `trace_shd_warp_t` is declared as a friend at line 113; `trace_shd_warp_t::get_next_trace_inst` reaches into `m_kernel_info->OpcodeMap`, `m_tconfig`, and `m_kernel_trace_info` at `trace_driven.cc` lines 64-66.
- Symptom: Warp instruction creation depends on private kernel metadata through a friend relationship rather than a narrow decode context API.
- Consequence: Kernel metadata layout becomes part of the warp decode contract. Future changes to parser ownership, kernel cleanup, or opcode-map selection can ripple into warp code and lifetime assumptions.
- Suggested remedy: Later expose a small immutable trace decode context from `trace_kernel_info_t` instead of friend access to all private fields. Keep parser ownership and kernel finalization behavior unchanged in the first step.
- Validation if refactored later: Confirm concurrent-kernel window behavior, cleanup via `accel_sim_framework::cleanup`, and opcode-map selection for each supported binary version.
- Skill rule to extract: Flag friend access from warp/instruction classes into kernel metadata when the accessed fields could be represented as a narrow decode context.

## 4. Cross-File Dependencies

- `gpu-simulator/accel-sim.h` includes `trace_driven.h` and owns `trace_config`, `trace_parser`, and `trace_kernel_info_t *` kernel windows.
- `gpu-simulator/accel-sim.cc` constructs `trace_gpgpu_sim`, registers and parses trace options, creates `trace_kernel_info_t`, launches kernels, finalizes parser-owned trace data, and deletes kernel objects.
- `gpu-simulator/trace-parser/trace_parser.cc` supplies `kernel_trace_t` metadata and fills per-warp `std::vector<inst_trace_t>` objects via `get_next_threadblock_traces`.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` owns the base fetch/decode/issue pipeline. Trace mode overrides `get_next_inst`, `func_exec_inst`, `get_active_mask`, `get_pdom_stack_top_info`, and `issue_warp` to fit that pipeline.
- `gpu-simulator/ISA_Def/*_opcode.h` files provide architecture-specific opcode maps selected by `trace_kernel_info_t`.
- `gpu-simulator/ISA_Def/accelwattch_component_mapping.h` and `OpcodePowerMap` influence `sp_op` and power-model classification during trace parsing.
- `gpu-simulator/configs/tested-cfgs/*/trace.config` files depend on the trace latency/initiation option names registered by `trace_config::reg_options`.

## 5. Recommended Future Refactor Actions

1. Add characterization tests or a small diagnostic harness for `trace_warp_inst_t::parse_from_trace_struct` before changing structure.
2. Extract common field initialization and register mapping from `parse_from_trace_struct`.
3. Extract opcode/power/operand classification into a named helper or descriptor while preserving existing maps.
4. Extract memory/cache/barrier special-case handling from the decoder switch.
5. Replace unchecked latency/initiation parsing with a validating parser that includes option names in error messages.
6. Document the trace instruction pointer ownership contract between `get_next_trace_inst`, base decode/ibuffer behavior, and `issue_warp`.
7. Add contextual validation around empty or malformed per-warp trace vectors before calling `get_start_trace_pc`.
8. Introduce a narrow decode context accessor on `trace_kernel_info_t` to reduce friend-based access.
9. Investigate a future factory hook for trace-vs-exec shader core and warp construction to reduce parallel hierarchy drift.

## 6. Do-Not-Touch Notes

- Do not casually change the `trace_shader_core_ctx::issue_warp` deletion behavior; it is tied to heap allocation in `trace_shd_warp_t::get_next_trace_inst` and base pipeline copying semantics.
- Do not alter the order `shader_core_ctx::init_warps` then `init_traces` without validating CTA launch, active masks, and trace PCs.
- Do not change SASS-to-GPGPU register index adjustment (`+1`) without checking downstream scoreboard/register semantics.
- Do not change generic `LD`/`ST` memory-space classification from shared/local/global address ranges without trace-format and memory-model validation.
- Do not change `LDGSTS`, `LDGDEPBAR`, or `DEPBAR` flags casually; they interact with base shader issue behavior for async copy dependency handling.
- Do not change latency option names; existing architecture config files depend on them.
- Do not collapse opcode-map selection across binary versions without confirming each supported architecture map preserves current decode behavior.
- Do not treat the no-SIMT-stack trace-mode overrides as dead code; they intentionally adapt trace-provided active masks and PCs to the base shader pipeline.
