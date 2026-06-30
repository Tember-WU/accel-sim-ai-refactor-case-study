# Brooks Review Report: gpgpu-sim power_interface

## 1. Scope

Inspected files:

- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/power_interface.h`
- `/accel-sim/accel-sim-framework/gpu-simulator/gpgpu-sim/src/gpgpu-sim/power_interface.cc`

Briefly followed important call sites and adjacent definitions in:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc`: initializes AccelWattch/McPAT, calls per-cycle power simulation mode, calls hardware/hybrid mode at kernel stats print time, and resets wrapper counters.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.h`: defines `hw_perf_t` CSV column indexes and power configuration fields.
- `gpu-simulator/gpgpu-sim/src/accelwattch/gpgpu_sim_wrapper.h/.cc`: receives translated counters through the wrapper API.

No source files were modified. This report file is the only intended output.

## 2. Responsibility Summary

`power_interface` is a boundary adapter between GPGPU-Sim runtime statistics and the AccelWattch/McPAT wrapper. It translates simulator counters, hardware CSV columns, hybrid override flags, DVFS settings, and kernel/window accumulation state into calls on `gpgpu_sim_wrapper`.

The module appears to own three related but distinct workflows: power model initialization, per-cycle simulation-mode counter export, and hardware/hybrid kernel-mode counter export. It also parses the hardware performance CSV and mutates `power_stat_t` kernel baselines after each hardware/hybrid calculation.

## 3. Main Findings

### Finding 1: Hardware/hybrid power calculation is a monolithic translation routine

- Issue name: `calculate_hw_mcpat` mixes CSV parsing, hybrid selection, stat aggregation, wrapper calls, baseline mutation, and cleanup
- Category: cognitive overload / long function / mixed responsibilities
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `calculate_hw_mcpat` in `power_interface.cc` begins at line 226 and runs through the final `power_stats->clear()` at line 567. Its declaration in `power_interface.h` has 15 parameters.
- Symptom: One function handles hardware row lookup, CSV numeric conversion, hybrid fallback decisions, aggregate execution totals, per-component wrapper updates, NoC accounting, power compute/dump sequencing, kernel baseline snapshots, and stat clearing.
- Consequence: Adding or correcting a single power component requires understanding the whole AccelWattch hardware/hybrid protocol. A local-looking edit can change CSV interpretation, aggregation behavior, wrapper ordering, or next-kernel deltas.
- Suggested remedy: Later, split the routine internally into pure stages without changing external behavior: parse/select hardware row, resolve hybrid values, export wrapper counters, update kernel baselines, and finalize power output. Keep the public call stable until characterization exists.
- Validation if refactored later: Golden-diff AccelWattch reports for power modes 1 and 2, with hybrid flags both enabled and disabled, for single-kernel and multi-kernel workloads, with `g_aggregate_power_stats` on and off.
- Skill rule to extract: Flag adapter functions that both translate input data and mutate next-interval baselines; extract stages before changing formulas.

### Finding 2: Simulation and hardware paths duplicate component export knowledge

- Issue name: McPAT wrapper component mapping is repeated across `mcpat_cycle` and `calculate_hw_mcpat`
- Category: duplicated logic / duplicated knowledge / change propagation risk
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `mcpat_cycle` maps instruction, cache, memory, execution, lane, NoC, and final compute/dump calls between lines 68-181; `calculate_hw_mcpat` repeats the same wrapper families from lines 292-544, with additional aggregate/non-aggregate branches at lines 289-311 and 410-520.
- Symptom: The same conceptual component list is encoded in two large functions, and in `calculate_hw_mcpat` several exports are duplicated again between aggregate and non-aggregate branches.
- Consequence: A new power component, changed wrapper contract, or corrected formula must be propagated to several locations. Drift is easy: one path may update simulation mode while hardware/hybrid mode remains stale.
- Suggested remedy: Later, introduce small component-specific exporters, such as instruction counters, cache counters, execution-unit counters, lane activity, memory controller, and NoC. Start with helpers that take already-resolved values so formulas remain visible and testable.
- Validation if refactored later: Compare wrapper input traces or final power output for simulation mode 0 and hardware/hybrid modes before/after on the same stat windows.
- Skill rule to extract: When two power modes export the same wrapper component families, require a shared mapping layer or explicit reason for divergence.

### Finding 3: Hardware CSV schema is a fragile positional protocol

- Issue name: `parse_hw_file` and `calculate_hw_mcpat` depend on unchecked vector indexes from `hw_perf_t`
- Category: fragile config/stat/trace handling / duplicated knowledge / hidden ordering dependencies
- Risk level: high
- Refactor suitability: good
- Evidence with file/function/class names: `hw_perf_t` indexes are defined in `gpu-sim.h` lines 116-135; `parse_hw_file` fills `vector<string> hw_data` from comma-split lines at `power_interface.cc` lines 192-224; `calculate_hw_mcpat` reads indexes such as `HW_CYCLES`, `HW_L1_RH`, `HW_DRAM_RD`, and `HW_NOC` throughout lines 249-539.
- Symptom: The CSV row is represented as a raw `vector<string>` with positional indexes. The parser does not check file open success, row length, header presence, malformed rows, quoted commas, or numeric conversion errors before callers index and `std::stod` fields.
- Consequence: A missing column, blank line, renamed benchmark, or malformed hardware trace can crash or misattribute power data far from the parsing point. Changing the CSV format requires coordinated edits in `gpu-sim.h`, option documentation, the parser, and every indexed read.
- Suggested remedy: Later, introduce a `HwPowerRow` parser that validates row width and converts named fields once. Keep enum indexes as an internal compatibility map while returning a typed row or explicit parse failure.
- Validation if refactored later: Exercise valid rows, blank lines, short rows, non-numeric fields, benchmark-only fallback rows, exact-kernel matches, and missing files; verify current successful cases produce identical wrapper values.
- Skill rule to extract: Raw CSV rows should not escape parser boundaries; convert positional trace data into a validated typed record before use.

### Finding 4: Hybrid override condition is duplicated per field

- Issue name: `power_simulation_mode == 2 && accelwattch_hybrid_configuration[...]` is repeated as control logic
- Category: duplicated knowledge / cognitive overload / change propagation risk
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `calculate_hw_mcpat` repeats the hybrid-selection condition for cycles, voltage, L1, constant cache, shared memory, L2, idle SMs, pipeline duty, DRAM, and NoC at lines 251, 258, 271-283, 324, 337, 352-364, 376, 387, 398-404, and 532.
- Symptom: The policy "use simulated delta for this hardware metric only in AccelWattch hybrid mode when the corresponding flag is set" is expressed inline for every metric.
- Consequence: Adding a new hybrid metric or changing the mode rule requires many manual edits. The repetition also hides field-specific anomalies because every block looks structurally similar.
- Suggested remedy: Later, introduce a small resolver function or object, for example `use_simulated_hw_metric(metric)`, and per-metric value helpers that make the source of each value explicit.
- Validation if refactored later: Run a matrix of hybrid flag combinations and compare each resolved wrapper input to the pre-refactor path.
- Skill rule to extract: Repeated mode-and-flag expressions over an indexed configuration array should be centralized before adding new metrics.

### Finding 5: Kernel baseline mutation is hidden and order-sensitive

- Issue name: `calculate_hw_mcpat` updates future delta baselines as a tail side effect
- Category: hidden ordering dependencies / unclear ownership-lifetime / fragile stat handling
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `gpu-sim.cc` calls `mcpat_reset_perf_count`, then `calculate_hw_mcpat`, then later `mcpat_reset_perf_count` again around lines 1537-1555. Inside `calculate_hw_mcpat`, kernel baseline fields such as `l1r_hits_kernel`, `dram_rd_kernel`, and `noc_tr_kernel` are updated at lines 551-566, followed by `power_stats->clear()` at line 567.
- Symptom: The function's signature reads like a calculation/export operation, but it also establishes the baseline for the next kernel and clears stats. Callers must preserve ordering with wrapper resets and kernel stats printing.
- Consequence: Moving `power_stats->clear()`, calling `calculate_hw_mcpat` twice, or reordering kernel-end reporting can produce wrong deltas while still compiling and producing plausible output.
- Suggested remedy: Later, make the interval lifecycle explicit with named operations such as `snapshot_kernel_power_baselines` and `clear_power_interval_stats`, even if they remain called from inside `calculate_hw_mcpat` at first.
- Validation if refactored later: Compare per-kernel and aggregate power stats across at least two consecutive kernels, including hybrid counters that subtract `*_kernel` baselines.
- Skill rule to extract: Any stats function that computes deltas and then updates baseline state should expose the baseline lifecycle in its name or surrounding API.

### Finding 6: Public interface passes too many primitive/raw parameters

- Issue name: `calculate_hw_mcpat` exports simulator context as a long primitive parameter list
- Category: cognitive overload / dependency disorder / unclear ownership-lifetime
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `calculate_hw_mcpat` declaration in `power_interface.h` lines 51-58 accepts config, shader config, wrapper, power stats, sample frequency, total/current cycle, total/current instruction, mode, DVFS flag, hardware file, benchmark name, kernel name, hybrid configuration pointer, and aggregate flag.
- Symptom: Callers must know which pieces of `gpgpu_sim_config`, `power_config`, current kernel state, and `power_stat_t` are required and pass them in the correct order. Several values are duplicated from `config` despite `config` already being passed.
- Consequence: The interface is easy to call incorrectly during future refactors. It also leaks low-level ownership details, such as mutable `char *` config strings and a raw boolean array indexed by `hw_perf_t`.
- Suggested remedy: Later, introduce a small immutable request/context struct for hardware power calculation, preferably assembled at the existing `gpu-sim.cc` call site. Do this after function-internal responsibilities are split so the struct does not become another stat bag.
- Validation if refactored later: Compile-time call-site reduction plus output comparisons for modes 1 and 2; verify no ownership change for config strings or kernel name.
- Skill rule to extract: Long adapter signatures that pass both a config object and individual fields from that config should be collapsed only after responsibilities are clarified.

### Finding 7: Ownership and null/error assumptions are implicit at the power boundary

- Issue name: Wrapper, stat, config string, and file assumptions are unchecked
- Category: unclear ownership/lifetime / fragile config/stat/trace handling
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `init_mcpat`, `mcpat_cycle`, `mcpat_reset_perf_count`, and `calculate_hw_mcpat` dereference `wrapper`, `power_stats`, `shdr_config`, `hwpowerfile`, and `benchname` without guards; `parse_hw_file` opens `hwpowerfile` and indexes `hw_data` without checking stream state.
- Symptom: The module relies on upstream initialization and configuration validity, but those preconditions are not documented in the interface.
- Consequence: Configuration errors or partial initialization fail as assertions, exceptions, or undefined indexing rather than clear diagnostics. This is especially risky for hardware CSV mode because user-provided files are part of the path.
- Suggested remedy: Later, document required non-null pointers and valid config fields in the header, then add narrow validation at the CSV boundary. Avoid changing simulator assertions until expected failure behavior is characterized.
- Validation if refactored later: Test missing hardware file, empty benchmark name, absent wrapper, and malformed row behavior under the same build settings used for regression.
- Skill rule to extract: Boundary adapters may rely on simulator-owned pointers, but user-provided file/config inputs need explicit validation at the boundary.

### Finding 8: Possible swapped baseline assignments for constant/shared-memory counters require careful characterization

- Issue name: Tail baseline updates appear inconsistent with earlier subtraction sites
- Category: fragile stat handling / duplicated knowledge
- Risk level: medium
- Refactor suitability: avoid until characterized
- Evidence with file/function/class names: Earlier in `calculate_hw_mcpat`, constant-cache hybrid mode subtracts `power_stats->cc_accesses_kernel` from `get_const_accessess(1)` at lines 324-327, while shared-memory hybrid mode subtracts `power_stats->shared_accesses_kernel` from `get_shmem_access(1)` at lines 337-340. At the tail, `shared_accesses_kernel` is assigned from `get_const_accessess(1)` and `cc_accesses_kernel` is assigned from `get_shmem_access(1)` at lines 553-554.
- Symptom: The baseline names and assigned source counters look reversed relative to the subtraction sites.
- Consequence: If this is accidental, per-kernel hybrid deltas for constant cache and shared memory may be wrong after the first kernel. If downstream baselines or historical output depend on it, a direct fix could change established results.
- Suggested remedy: Do not auto-fix. First create a focused characterization with two kernels that exercise constant memory and shared memory separately, then determine whether the names, assignments, or subtraction sites are the true source of truth.
- Validation if refactored later: Compare `set_ccache_power` and `set_shrd_mem_power` wrapper inputs across consecutive kernels with hybrid flags `HW_CC_ACC` and `HW_SHRD_ACC` enabled independently.
- Skill rule to extract: When a baseline field name conflicts with its assigned counter, flag as characterization-first; do not rename or swap behavior without per-counter evidence.

## 4. Cross-File Dependencies

- `gpgpu_sim::init` in `gpu-sim.cc` calls `init_mcpat` when `g_power_simulation_enabled` is set.
- Main simulation loops in `gpu-sim.cc` call `mcpat_cycle` for power simulation mode 0; one call is guarded by `g_power_simulation_mode == 0`, while another visible call in the same file is guarded only by `g_power_simulation_enabled`.
- Kernel-end statistics in `gpu-sim.cc` call `mcpat_reset_perf_count`, `calculate_hw_mcpat` for modes greater than 0, `print_power_kernel_stats`, and another `mcpat_reset_perf_count`.
- `gpgpu_sim_config` / `power_config` own power filenames, trace filenames, steady-state settings, DVFS mode, hardware performance file name, benchmark name, power simulation mode, aggregate flag, and `accelwattch_hybrid_configuration`.
- `hw_perf_t` in `gpu-sim.h` defines the positional contract for hardware CSV columns consumed by `parse_hw_file` and `calculate_hw_mcpat`.
- `power_stat_t` supplies simulator counters and owns per-kernel baseline fields such as `l1r_hits_kernel`, `dram_rd_kernel`, `noc_tr_kernel`, and aggregate execution totals.
- `shader_core_config` supplies shader count, clock-gated lanes, and SP-unit counts used in active-lane normalization.
- `gpgpu_sim_wrapper` is the downstream facade for AccelWattch/McPAT setup, component counter export, compute, trace output, steady-state detection, metrics calculations, and dump behavior.

## 5. Recommended Future Refactor Actions

1. Capture golden AccelWattch/McPAT output for simulation, hardware, and hybrid modes before editing this module.
2. Add a validated `HwPowerRow` parser around `parse_hw_file` while preserving the current benchmark/kernel fallback behavior.
3. Extract hybrid value resolution helpers for L1, L2, DRAM, NoC, voltage, cycles, idle SMs, and pipeline duty.
4. Split `calculate_hw_mcpat` into internal stages: row selection, value resolution, wrapper export, output finalization, baseline snapshot, and stat clear.
5. Deduplicate wrapper component export between `mcpat_cycle` and hardware/hybrid mode after wrapper inputs can be compared directly.
6. Introduce a small request/context struct for `calculate_hw_mcpat` only after the internal stages have names.
7. Document header-level preconditions for non-null wrapper/stat/config pointers and valid CSV/config strings.
8. Characterize the `shared_accesses_kernel` / `cc_accesses_kernel` assignments before any behavioral cleanup.
9. Add focused tests or trace-driven checks for multi-kernel aggregate and non-aggregate power stats, since baseline ordering is the risky part.

## 6. Do-Not-Touch Notes

- Do not casually change wrapper call order around `compute`, `update_components_power`, trace printing, steady-state detection, metrics calculation, `dump`, and counter resets.
- Do not change `tot_inst + inst`, `tot_cycle + cycle`, or `stat_sample_freq` semantics without checking power trace intervals and steady-state detection.
- Preserve the first-cycle skip in `mcpat_cycle`; it prevents using unavailable power numbers on the initial sample.
- Preserve the hardware CSV benchmark/kernel fallback behavior until a typed parser has compatibility tests.
- Do not change `hw_perf_t` enum ordering without migrating every hardware CSV producer and consumer together.
- Do not reinterpret `accelwattch_hybrid_configuration` flags casually; each flag chooses hardware CSV data versus simulated counter data for one metric.
- Do not change aggregate power-stat accumulation formulas without testing multi-kernel workloads and `g_aggregate_power_stats`.
- Do not rename or swap constant-cache/shared-memory baseline fields before characterizing the apparent mismatch across consecutive kernels.
- Preserve active-lane clamping to 32.0 and pipeline-duty clamping to 0.8 unless the power model contract is updated.
- Treat `power_stats->clear()` timing as part of the kernel interval protocol.
