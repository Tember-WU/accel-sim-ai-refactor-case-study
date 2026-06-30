# NN Benchmark Profiling Report

## Workload

- Benchmark: `nn-rodinia-2.0-ft`
- Config: `QV100-SASS`
- Run directory: `sim_run_12.8/nn-rodinia-2.0-ft/__data_filelist_4_3_30_90___data_filelist_4_3_30_90_result_txt/QV100-SASS`
- Simulator binary: `sim_run_12.8/gpgpu-sim-builds/accelsim-commit-3016c65_modified_105.0_26-05-16-02-41-49gpgpu-sim_git-commit-6c3cf4f_modified_561.0/accel-sim.out`
- Profiling method used for conclusions: Valgrind Callgrind instruction profiling.

## Validation

The baseline run and Callgrind run both completed successfully.

Final simulator stats matched:

- `gpu_tot_sim_cycle = 30251`
- `gpu_tot_sim_insn = 6714538`
- `gpu_tot_ipc = 221.9609`

Timing:

- Baseline wall time: 21.469582 sec
- Callgrind wall time: 507.862266 sec
- Callgrind slowdown: about 23.7x

## Main Hot Path

The dominant inclusive path for this workload is:

`accel_sim_framework::simulation_loop`
-> `accel_sim_framework::simulate`
-> `gpgpu_sim::cycle`
-> `simt_core_cluster::core_cycle`
-> `shader_core_ctx::cycle`

Top call-edge costs from Callgrind:

| Approx. % of total Ir | Function | File |
| ---: | --- | --- |
| 99.64% | `accel_sim_framework::simulation_loop()` | `gpu-simulator/accel-sim.cc` |
| 98.54% | `gpgpu_sim::cycle()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc` |
| 75.71% | `simt_core_cluster::core_cycle()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 75.64% | `shader_core_ctx::cycle()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 30.45% | `shader_core_ctx::execute()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 19.38% | `shader_core_ctx::read_operands()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 19.08% | `ldst_unit::L1_latency_queue_cycle()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 17.46% | `data_cache::access(...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc` |
| 17.09% | `tag_array::probe(..., std::bitset<4ul>, ...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc` |
| 16.97% | `l1_cache::access(...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc` |
| 16.86% | `tag_array::probe(..., mem_fetch*, ...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc` |
| 15.87% | `gpgpu_sim::issue_block2core()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc` |
| 15.83% | `simt_core_cluster::issue_block2core()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 12.49% | `shader_core_ctx::fetch()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 10.46% | `shader_core_ctx::issue()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 10.40% | `scheduler_unit::cycle()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 8.50% | `data_cache::process_tag_probe(...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc` |
| 8.50% | `opndcoll_rfu_t::allocate_reads()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 8.36% | `gpgpu_sim::select_kernel()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc` |
| 8.12% | `tag_array::access(...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc` |
| 8.06% | `opndcoll_rfu_t::arbiter_t::allocate_reads()` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 7.39% | `opndcoll_rfu_t::allocate_cu(unsigned int)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` |
| 7.18% | `trace_kernel_info_t::get_next_threadblock_traces(...)` | trace-driven / trace-parser path |
| 6.95% | `baseline_cache::send_read_request(...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc` |
| 5.60% | `inst_trace_t::parse_from_string(...)` | trace-parser path |
| 5.04% | `Scoreboard::checkCollision(...)` | `gpu-simulator/gpgpu-sim/src/gpgpu-sim/scoreboard.cc` |

Percentages above are call-edge costs. They are useful for ranking hot paths, but they are not exclusive time and should not be summed.

## Refactor Implications

Best critical-area candidates from this run:

1. `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-cache.cc`
   - Hot functions include `data_cache::access`, `tag_array::probe`, `l1_cache::access`, `data_cache::process_tag_probe`, and `baseline_cache::send_read_request`.
   - This is performance-critical but semantically high-risk because cache behavior is simulator behavior.
   - Good refactor style: local helper extraction, naming cleanup, comments documenting invariants, and very careful validation.

2. `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`
   - Hot functions include `shader_core_ctx::cycle`, `execute`, `read_operands`, `fetch`, `issue`, `scheduler_unit::cycle`, and operand collector functions.
   - This is the core shader pipeline path, so it is also high-risk.
   - Good refactor style: avoid reordering; prefer narrow readability changes around repeated local logic.

3. Trace-driven / trace-parser path
   - Hot functions include `trace_kernel_info_t::get_next_threadblock_traces` and `inst_trace_t::parse_from_string`.
   - This is probably the most promising refactor target if the goal is maintainability with less risk than shader scheduling or cache timing.
   - It is still medium/high risk because trace instruction decoding and ownership affect simulator behavior.

4. `gpu-simulator/gpgpu-sim/src/gpgpu-sim/scoreboard.cc`
   - `Scoreboard::checkCollision` appears in the hot path.
   - This is tied to issue/scheduling semantics, so refactor conservatively.

## Files Produced

- `nn_baseline_stdout.txt`
- `nn_baseline_stderr.txt`
- `nn_baseline_time.txt`
- `nn_callgrind.out`
- `nn_callgrind_annotate.txt`
- `nn_callgrind_top_callees.txt`
- `nn_callgrind_top_callees.csv`
- `nn_callgrind_top_self.txt`
- `nn_callgrind_top_self.csv`
- `nn_callgrind_stdout.txt`
- `nn_callgrind_stderr.txt`
- `nn_callgrind_time.txt`

## Notes

- I also tried gdb-based sampling, but container ptrace restrictions and async gdb behavior made those results unreliable. The gdb artifacts are kept for transparency but should not be used for conclusions.
- Callgrind measures host-side instruction execution, not simulated GPU cycles. It is appropriate for choosing critical simulator code to inspect/refactor.
