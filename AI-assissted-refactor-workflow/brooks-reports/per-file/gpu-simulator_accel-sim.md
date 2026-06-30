# Brooks Review Report: gpu-simulator/accel-sim

## 1. Scope

Inspected files:

- `gpu-simulator/accel-sim.h`
- `gpu-simulator/accel-sim.cc`

Briefly followed important call sites in:

- `gpu-simulator/main.cc`
- `gpu-simulator/python_wrapper/python_wrapper.cc`
- `gpu-simulator/main.py`
- `gpu-simulator/trace-parser/trace_parser.cc`
- `gpu-simulator/trace-driven/trace_driven.h`

This module is the top-level trace-driven Accel-Sim orchestration layer. It creates the GPGPU-Sim context and trace-mode simulator, registers and parses simulator/trace options, reads the command list, stages kernel windows, launches kernels respecting stream availability, advances the performance model, prints stats, and tears down completed trace kernels.

## 2. Responsibility Summary

`accel_sim_framework` appears to own the trace-driven simulator session lifecycle. It is both a composition root and a runtime scheduler: it wires global GPGPU-Sim state, owns trace parser/config objects, keeps the active kernel window, manages stream-busy state, performs host-to-device memcpy commands, drives cycle simulation, and finalizes trace/kernel objects.

The class is a useful top-level facade for CLI and Python callers, but its boundary is shallow: callers see a handful of public methods while the implementation exposes many coupled responsibilities and implicit ordering constraints. Most future refactors should preserve it as the external entry point while moving narrower responsibilities behind it.

## 3. Main Findings

### Finding 1: Constructor Shadowing Breaks Member Ownership

- Issue name: Local simulator pointer shadows the member
- Category: unclear ownership/lifetime / hidden ordering dependency
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `accel_sim_framework::accel_sim_framework(std::string config_file, std::string trace_file)` in `accel-sim.cc` declares `gpgpu_sim *m_gpgpu_sim` locally before calling `init`; `accel_sim_framework::init` in `accel-sim.h` asserts the member `m_gpgpu_sim`; Python binding in `gpu-simulator/python_wrapper/python_wrapper.cc` exposes the string constructor and `gpu-simulator/main.py` calls it.
- Symptom: The CLI constructor assigns the class member, but the string constructor initializes a local variable with the same name. The member remains uninitialized while the object continues through `m_gpgpu_sim->init()` on the local pointer and then `init()` on the member.
- Consequence: The Python-facing path can assert, dereference garbage, or behave differently from the CLI path. Because the two constructors duplicate setup logic, future initialization changes can fix one entry point and leave the other broken.
- Suggested remedy: Later, extract a shared constructor helper or delegating constructor path that assigns all owned members exactly once. Rename local variables during the refactor so member ownership is visually unambiguous.
- Validation if refactored later: Instantiate through both `main.cc` and `main.py`/pybind, confirm `init()` sees a valid `m_gpgpu_sim`, and run at least a minimal trace-driven simulation through each entry point.
- Skill rule to extract: Flag constructors that duplicate initialization logic and declare locals with the same names as owning members, especially when public bindings expose both paths.

### Finding 2: Initialization Order Is an Implicit Protocol

- Issue name: Fragile simulator/session bootstrap sequence
- Category: hidden ordering dependency / fragile config handling
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: both constructors in `accel-sim.cc` call `gpgpu_trace_sim_init_perf_model`, then `m_gpgpu_sim->init`, then assign `tracer = trace_parser(tconfig.get_traces_filename())`, then `tconfig.parse_config`, then `init`; `accel_sim_framework::init` calls `m_gpgpu_sim->getShaderCoreConfig`, computes `window_size`, and reads `tracer.parse_commandlist_file`.
- Symptom: Correct startup depends on a non-obvious order spanning option registration, command-line parsing, GPU config initialization, trace parser construction from a mutable config field, trace latency parsing, and command-list loading. None of this protocol is named or locally documented as a single state transition.
- Consequence: Moving `parse_config`, parser construction, GPU initialization, or `init()` during a future cleanup can change trace file selection, latency settings, concurrent-kernel window sizing, or command-list availability. Failures would likely surface later in simulation rather than at the setup point.
- Suggested remedy: Later introduce a narrow `initialize_session` or `build_trace_session` helper that encodes the order as one named operation, with precondition checks for config filename, parser readiness, GPU config readiness, and nonzero kernel window.
- Validation if refactored later: Compare configuration dumps, parsed trace filename, command-list count, `window_size`, and first kernel header output before and after the change for both CLI and Python constructors.
- Skill rule to extract: Flag top-level simulator bootstrap code where config parsing, global model construction, parser construction, and workload loading are interleaved without a named lifecycle boundary.

### Finding 3: `simulation_loop` Mixes Scheduling, Launch Policy, Cycle Driving, Stats, and Termination

- Issue name: Monolithic trace simulation loop
- Category: cognitive overload / mixed responsibilities
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `accel_sim_framework::simulation_loop` in `accel-sim.cc` handles command parsing, stream conflict checks, kernel launch logging, kernel launch state mutation, simulation stepping, cleanup triggers, stats updates, simulation-time printing, max-cycle termination, and loop exit.
- Symptom: One loop owns several policy decisions at different abstraction levels: filling the kernel window, deciding whether a CUDA stream is busy, deciding whether the simulator can start a kernel, advancing cycles until a kernel finishes, and printing/terminating on limit conditions.
- Consequence: Small changes to scheduling, logging, stat cadence, or termination conditions require editing the same control loop. That raises the risk of changing launch order or cleanup behavior while making an apparently local observability or scheduling change.
- Suggested remedy: Later extract behavior-preserving helpers such as `launch_ready_kernels`, `is_stream_busy`, `should_cleanup`, and `report_cycle_progress`. Keep `simulation_loop` as the readable orchestration method.
- Validation if refactored later: Compare launch order, stream IDs, kernel UIDs, stat print boundaries, max-cycle behavior, and final simulation output on single-stream and multi-stream command lists.
- Skill rule to extract: Flag simulator main loops that both make scheduling decisions and perform stats/termination side effects; prefer named helpers around stable sub-decisions.

### Finding 4: Kernel Cleanup Owns Multiple Lifetimes and Sentinel Semantics

- Issue name: Cleanup conflates kernel, trace stream, stream state, and stats
- Category: unclear ownership/lifetime / hidden ordering dependency
- Risk level: high
- Refactor suitability: avoid for casual refactors
- Evidence with file/function/class names: `accel_sim_framework::cleanup` in `accel-sim.cc` removes stream IDs from `busy_streams`, calls `tracer.kernel_finalizer(k->get_trace_info())`, deletes `k->entry()`, deletes `k`, erases `kernels_info`, conditionally breaks, asserts `k`, and calls `m_gpgpu_sim->print_stats(finished_kernel_cuda_stream_id)`. It initializes `finished_kernel_cuda_stream_id` as `unsigned long long finished_kernel_cuda_stream_id = -1`.
- Symptom: A single method owns several independent lifetimes and side effects, with different behavior depending on normal completion, max-cycle termination, or inactive simulator state. It also uses an unsigned `-1` sentinel for stats printing.
- Consequence: Future changes to trace finalization, kernel object ownership, stream accounting, or stat reporting can leak trace pipes, double-delete kernel entries, print stats for a sentinel stream, or accidentally clean more kernels than intended during early termination.
- Suggested remedy: Treat cleanup as a sensitive lifecycle boundary. Later split the method into explicit operations: identify finished kernels, release stream occupancy, finalize trace resources, destroy kernel objects, and print stats with an explicit optional stream ID or named sentinel.
- Validation if refactored later: Run normal completion, concurrent kernels on distinct streams, repeated kernels on the same stream, max-cycle termination, and inactive-simulator termination while checking stats output and leak/ASan behavior.
- Skill rule to extract: Flag cleanup methods that delete objects, close parser resources, mutate scheduler state, and print stats in one pass, especially when sentinel values cross API boundaries.

### Finding 5: Command-List Processing Duplicates Trace Grammar Decisions Outside the Parser

- Issue name: Command type policy leaks into the simulator facade
- Category: duplicated knowledge / fragile trace handling
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `trace_parser::parse_commandlist_file` classifies `MemcpyHtoD` and `kernel` lines into `trace_command::m_type`; `accel_sim_framework::parse_commandlist` in `accel-sim.cc` branches on those types, parses memcpy payloads, opens kernel traces, and asserts on unknown commands.
- Symptom: The parser owns command-list lexical classification, while `accel_sim_framework` owns command execution and some command-specific parsing decisions. Unsupported command handling is a bare assertion in the simulator facade.
- Consequence: Adding or changing a trace command requires coordinated edits in parser classification, simulator dispatch, command execution, diagnostics, and possibly cleanup. Unknown command behavior is not locally recoverable or descriptive.
- Suggested remedy: Later keep command execution in the facade but move command payload parsing and validation behind typed command objects or parser helpers, so `parse_commandlist` dispatches already-validated data.
- Validation if refactored later: Golden-test command lists with `MemcpyHtoD`, kernel entries, ignored GPU-to-CPU entries, unknown commands, malformed memcpy fields, and relative kernel paths.
- Skill rule to extract: Flag external trace/file-format commands when lexical parsing and semantic execution are split across modules without a typed intermediate contract.

### Finding 6: Framework Header Exposes Heavy Implementation Dependencies and Mutable Lifecycle Methods

- Issue name: Shallow facade with high include fan-out
- Category: dependency disorder / change propagation risk
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `accel-sim.h` includes trace parser, trace-driven simulator, CUDA simulation, GPGPU-Sim internals, interconnect wrapper, option parser, and global context headers; public methods include `init`, `parse_commandlist`, `cleanup`, `simulate`, `create_kernel_info`, and `gpgpu_trace_sim_init_perf_model`.
- Symptom: The public header exposes implementation-level lifecycle operations and pulls in many concrete simulator dependencies. Python bindings also expose several methods that are primarily internal lifecycle steps.
- Consequence: Consumers can call lifecycle methods out of order, and any change in low-level simulator headers can force rebuilds or API churn at the top-level facade. The class looks like a stable session API but exports internal phases that depend on hidden object state.
- Suggested remedy: Later narrow the public API around construction plus `simulation_loop`, moving helper methods private where possible and considering forward declarations for owned pointer types. Keep bindings compatible until Python users are audited.
- Validation if refactored later: Build CLI and Python wrapper, verify no external code depends on manual `init`, `parse_commandlist`, `cleanup`, or `simulate` calls, and run smoke simulations through both entry points.
- Skill rule to extract: Flag facade headers that include many low-level simulator headers and expose internal lifecycle methods as public API.

### Finding 7: Manual Ownership Has No Session Destructor

- Issue name: Raw top-level allocations lack symmetric teardown
- Category: unclear ownership/lifetime
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: constructors allocate `new gpgpu_context`; `gpgpu_trace_sim_init_perf_model` allocates `new gpgpu_sim_config`, `new trace_gpgpu_sim`, and `new stream_manager`; `accel_sim_framework` has no visible destructor in `accel-sim.h` or `accel-sim.cc`.
- Symptom: The session creates long-lived simulator globals through raw pointers and relies on process lifetime or external ownership conventions rather than an explicit `accel_sim_framework` teardown contract.
- Consequence: This may be acceptable for a one-shot CLI, but it becomes fragile for Python embedding, repeated simulations in one process, tests, or future tooling. Leaks and stale global simulator state can accumulate across sessions.
- Suggested remedy: Do not retrofit broad ownership casually. Later document which allocations are intentionally process-lifetime globals, then add targeted RAII only where repeated-session use is required and supported.
- Validation if refactored later: Run repeated construction/destruction from Python in one process, check for leaked contexts/stream managers/GPU objects, and confirm global GPGPU-Sim state is not reused incorrectly.
- Skill rule to extract: Flag top-level framework classes exposed to embedders when they allocate simulator contexts with `new` but define no ownership/destructor policy.

### Finding 8: Header Lacks an Include Guard

- Issue name: Missing include guard in public header
- Category: accidental complexity / change propagation risk
- Risk level: low
- Refactor suitability: good
- Evidence with file/function/class names: `gpu-simulator/accel-sim.h` begins with includes and class definition but has no `#ifndef`/`#define` guard or `#pragma once`.
- Symptom: The header can be included multiple times in the same translation unit, relying only on downstream headers to guard themselves.
- Consequence: As the facade is included by CLI and Python wrapper code, future includes or inline definitions can produce duplicate declarations, slower builds, or confusing compile failures.
- Suggested remedy: Later add a conventional include guard or `#pragma once` in a trivial, isolated change.
- Validation if refactored later: Rebuild `gpu-simulator` and the Python wrapper.
- Skill rule to extract: Flag source/header pairs where a public header has no include guard, especially when it includes heavy concrete dependencies.

## 4. Cross-File Dependencies

- `gpu-simulator/main.cc` constructs `accel_sim_framework(argc, argv)` and calls `simulation_loop`; it also prints final GPGPU-Sim exit markers expected by scripts.
- `gpu-simulator/python_wrapper/python_wrapper.cc` exposes the string constructor and public lifecycle methods to Python.
- `gpu-simulator/main.py` constructs `accel_sim_framework('gpgpusim.config', 'kernelslist.g')` and calls `simulation_loop`, exercising the string-constructor path.
- `gpu-simulator/trace-parser/trace_parser.cc` provides command-list parsing, memcpy parsing, kernel-header parsing, and kernel trace finalization used by `init`, `parse_commandlist`, and `cleanup`.
- `gpu-simulator/trace-driven/trace_driven.h` supplies `trace_config`, `trace_gpgpu_sim`, `trace_kernel_info_t`, and `trace_function_info` used by the framework.
- GPGPU-Sim internals provide `gpgpu_context`, `gpgpu_sim`, `gpgpu_sim_config`, `stream_manager`, `icnt_reg_options`, `option_parser_*`, and runtime methods such as `can_start_kernel`, `launch`, `cycle`, `finished_kernel`, `print_stats`, and `cycle_insn_cta_max_hit`.
- `accelsim_version.h` supplies the build version printed during construction.

## 5. Recommended Future Refactor Actions

1. Fix the string-constructor shadowing issue in isolation, then verify CLI and Python construction paths.
2. Extract shared constructor/bootstrap logic so both constructors follow exactly one initialization sequence.
3. Add a small lifecycle/state comment or helper around the required setup order: option registration, command-line parsing, GPU init, parser construction, trace config parsing, and command-list loading.
4. Extract `simulation_loop` helpers for stream-busy checks, ready-kernel launch, cleanup decision, and progress/stat reporting.
5. Split `cleanup` into smaller lifecycle operations after adding characterization around normal and early-termination cleanup.
6. Move public helper methods that are not intended for external callers toward private API, after auditing Python wrapper usage.
7. Add an include guard to `accel-sim.h`.
8. Document process-lifetime versus session-lifetime ownership for `gpgpu_context`, GPU config, simulator, and stream manager before introducing destructors or smart pointers.

## 6. Do-Not-Touch Notes

- Do not change the bootstrap order casually; trace filename selection, trace latency parsing, GPU config initialization, and command-list parsing depend on it.
- Do not change concurrent-kernel `window_size` behavior without validating `gpgpu_concurrent_kernel_sm`, `get_max_concurrent_kernel`, stream occupancy, and launch order.
- Do not remove the stream-busy check unless GPGPU-Sim stream semantics are revalidated; it prevents launching multiple kernels on the same CUDA stream at once.
- Do not close or delete `kernel_trace_t` earlier than `cleanup`; downstream trace-driven execution reads from the still-open trace stream.
- Do not change the `cycle_insn_cta_max_hit` cleanup path without validating max-cycle/max-instruction termination and stats output.
- Do not change final GPGPU-Sim exit marker printing in `main.cc`/`main.py` without checking scripts that parse simulator output.
- Do not make broad ownership/destructor changes to GPGPU-Sim global objects without checking whether the simulator assumes process-lifetime globals.
