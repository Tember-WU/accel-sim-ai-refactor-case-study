# Brooks Review Report: gpgpu-sim dram

## 1. Scope

Inspected files:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram.h`: declares `dram_req_t`, per-bank and per-bank-group timing state, DRAM queue interfaces, counters, power/stat surfaces, and the `dram_t` memory-controller model.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram.cc`: implements DRAM request construction, input/return queues, FIFO scheduling, per-cycle DRAM command issue, bank timing transitions, row/bank-level stats, print/visualizer output, and power-stat export.

Brief call-site inspection:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/l2cache.cc`: constructs and deletes `dram_t`, calls `full`, `push`, `cycle`, `return_queue_top/pop`, `dram_log`, `visualizer_print`, and `set_dram_power_stats`.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram_sched.cc`: implements `dram_t::scheduler_frfcfs`, consumes `dram_req_t`, mutates `dram_t` bank slots, and updates memory stats.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.cc`: hosts `dram_t::dram_log` and consumes DRAM power/visualizer statistics through partition-level calls.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/mem_latency_stat.cc` and `mem_fetch` status paths are indirectly involved through request-status and memory-latency accounting.

## 2. Responsibility Summary

`dram_t` appears to own the timing-level DRAM controller for one memory partition. It accepts decoded `mem_fetch` requests, wraps them as `dram_req_t`, models bank/bank-group timing constraints, chooses row and column commands, advances return latency, completes or returns memory requests, and exports statistics to the simulator, power model, visualizer, and text reports.

The module is also a convergence point for several separate concerns: scheduler selection, queue-capacity policy, DRAM command semantics, request lifetime, bank arbitration, row-buffer locality metrics, bandwidth bottleneck diagnosis, output formatting, and power-stat snapshots. That breadth makes this file high risk for tactical refactors: many counters and status transitions are observable simulator behavior even though they are implemented as local side effects.

## 3. Main Findings

### Finding 1: `cycle` is a full controller pipeline in one routine

- Issue name: Per-cycle DRAM orchestration has too many simultaneous responsibilities
- Category: cognitive overload / long function / mixed responsibilities / hidden ordering dependencies
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `dram_t::cycle` in `dram.cc` lines 290-553 handles return queue drain, scheduler dispatch, queue-depth stats, pre-issue BLP/row-hit stats, dual-bus vs single-bus command search, idle/activity accounting, bandwidth bottleneck classification, timing-counter decrement, and optional visualization.
- Symptom: Understanding one DRAM cycle requires keeping more than a dozen mutable counters and timing fields in mind while also tracking command issue order and post-issue stat collection. The function mixes hardware-state transitions, statistics, and diagnostics at multiple abstraction levels.
- Consequence: A future change intended to adjust only scheduling or timing can silently alter row-buffer locality, bandwidth-utilization counters, return latency, or visualizer output. Because `memory_partition_unit::dram_cycle` calls `m_dram->cycle()` every DRAM tick, tiny ordering changes can become simulator-wide behavioral changes.
- Suggested remedy: Later, extract side-effect-preserving private helpers around existing phases: return-data drain, scheduler selection, pre-issue stat sampling, command issue, post-issue bandwidth classification, and counter decay. Do not change phase order during the first extraction.
- Validation if refactored later: Run before/after characterization on FIFO and FR-FCFS configurations comparing per-cycle command counts, `n_act/n_pre/n_rd/n_wr`, return queue contents, `mem_fetch` status transitions, bandwidth bottleneck counters, row-buffer locality counters, and visualizer output.
- Skill rule to extract: In simulator cycle functions, first identify and preserve the phase order; helper extraction is acceptable only when each helper maps to one existing phase with unchanged side effects.

### Finding 2: Column-command read and write paths duplicate timing and accounting knowledge

- Issue name: Read/write issue paths are parallel branches with shared command semantics
- Category: duplicated logic / duplicated knowledge / change propagation
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `dram_t::issue_col_command` in `dram.cc` lines 555-633 has separate READ and WRITE branches that both check row/bank readiness, switch `rw`, push to `rwq`, increment `txbytes`, set `CCDc`/`CCDLc`, account bandwidth, update access counters, print debug lines, and clear `bk[j]->mrq` when transfer completes.
- Symptom: The two branches differ in a small set of timing constraints and counters (`RCDc/WTRc/RTPc/n_rd` versus `RCDWRc/RTWc/WTPc/n_wr`) but repeat the same command issue sequence.
- Consequence: Fixes to common column-issue behavior can be applied to one branch and missed in the other. Adding a new stat, status transition, or data-bus rule risks read/write asymmetry that only appears under mixed traffic.
- Suggested remedy: Later, extract common column-issue mechanics into a helper that takes a small read/write timing profile or enum. Keep the existing readiness predicates explicit until tests prove a shared predicate does not obscure timing semantics.
- Validation if refactored later: Compare read-only, write-only, mixed read/write, L2 writeback, and L2 write-allocate traces for command counts, `rwq` minimum latency, `txbytes`, `n_rd/n_rd_L2_A/n_wr/n_wr_WB`, `WTRc/RTWc`, and request completion order.
- Skill rule to extract: When read/write DRAM command paths share mechanics but differ in timing constants, centralize the mechanics while leaving timing predicates visible and trace-tested.

### Finding 3: Stats collection is interleaved with hardware behavior

- Issue name: Performance counters and diagnostic metrics are updated inside command logic
- Category: fragile stat/trace handling / mixed responsibilities / change propagation
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `dram_t::cycle` lines 352-405 and 472-529 samples BLP, row-hit readiness, bandwidth waste, and bottleneck causes; `issue_col_command` lines 577-584 and 613-618 updates access-type and bandwidth counters; `issue_row_command` lines 660-676 updates ACT/PRE counters; `print`, `print_stat`, `visualizer_print`, and `set_dram_power_stats` expose overlapping subsets of the same counters.
- Symptom: Hardware events and metric updates are not separated by a stable stats boundary. The meaning of a counter depends on exactly where in the cycle it is sampled, before or after command issue, and on whether it is cumulative, partial, or print-only.
- Consequence: Refactoring command issue or moving code across a sampling point can preserve functional request completion while changing reported performance metrics. That is especially risky in Accel-Sim, where stats output is often treated as the simulator result.
- Suggested remedy: Later, introduce a `dram_stats` or recorder boundary only after documenting each counter's sampling point. As a first safe step, group existing stat updates into named private methods without changing when they run.
- Validation if refactored later: Golden-compare simulator stats, visualizer traces, power-stat inputs, row-buffer locality, bandwidth bottleneck output, and `mrqq_length` distributions across representative kernels.
- Skill rule to extract: Treat simulator statistics as observable behavior; before moving stats code, name each metric's sampling point and compare full output, not just request results.

### Finding 4: Raw ownership and request lifetime are implicit

- Issue name: `dram_t` allocates queues/banks/requests manually without a local destructor contract
- Category: unclear ownership/lifetime / accidental complexity
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `dram_t::dram_t` in `dram.cc` lines 99-127 allocates `bkgrp`, `bk`, `rwq`, `mrqq`, `returnq`, and optionally `m_frfcfs_scheduler`; `push` allocates `dram_req_t`; `cycle` deletes completed `dram_req_t` and sometimes deletes writeback `mem_fetch`; `l2cache.cc` deletes `m_dram` in `memory_partition_unit::~memory_partition_unit`; local search found no `dram_t::~dram_t`.
- Symptom: Ownership is spread across queues, banks, scheduler, memory partition, and request completion branches. The header exposes raw pointers but does not declare cleanup or non-owning/owning intent.
- Consequence: Repeated simulator construction, future tests, or embedded runs can leak DRAM storage. More importantly, maintainers cannot easily tell which code owns a `mem_fetch` at each stage, making return/writeback changes fragile.
- Suggested remedy: Later, add an explicit destructor or convert private storage to RAII containers in small steps. Separately document the `mem_fetch` ownership transitions: L2-to-DRAM latency queue, `mrqq`, bank `mrq`, `rwq`, `returnq`, and writeback deletion.
- Validation if refactored later: Run repeated construct/destroy tests under ASAN/Valgrind if available; compare request lifecycle traces for normal reads, `L1_WRBK_ACC`, and `L2_WRBK_ACC`.
- Skill rule to extract: Before refactoring simulator queues, document ownership transfer for each pointer type and add cleanup boundaries that do not alter timing.

### Finding 5: Public mutable internals weaken the DRAM boundary

- Issue name: `dram_t` exposes partition, GPU, id, and config as public state
- Category: dependency disorder / unclear ownership / change propagation
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `dram.h` lines 134-143 exposes `m_memory_partition_unit`, `m_gpu`, `id`, and `m_config` publicly; `dram.h` line 247 declares `friend class frfcfs_scheduler`; `dram_sched.cc` relies on DRAM internals and GPU cycle state while selecting requests.
- Symptom: `dram_t` has a broad public API plus public raw state, so collaborators can couple to implementation details instead of stable operations.
- Consequence: Any future attempt to change config representation, cycle source, memory-partition interaction, or scheduler ownership may require coordinated edits outside `dram.cc`. Public fields also make it hard to know whether an invariant is local to DRAM or externally depended on.
- Suggested remedy: Later, identify actual external field uses and replace them with narrow accessors or explicit context passed to the scheduler. Keep the scheduler friendship until its state dependencies are fully mapped.
- Validation if refactored later: Compile all simulator targets and compare FR-FCFS/FIFO runs, request status traces, and scheduler stats after each field is encapsulated.
- Skill rule to extract: Public mutable state in a simulator model should be treated as a de facto API; encapsulate one field at a time only after call-site search confirms the dependency.

### Finding 6: Queue-capacity policy is duplicated across DRAM, scheduler, and partition admission

- Issue name: Backpressure semantics are spread across several layers
- Category: duplicated knowledge / fragile config handling / change propagation
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `dram_t::full` in `dram.cc` lines 164-179 encodes FIFO versus FR-FCFS fullness, separate write queue behavior, and unlimited queue size; `queue_limit` returns only `gpgpu_frfcfs_dram_sched_queue_size`; `dram_sched.cc::add_req` asserts against FR-FCFS queue sizes; `l2cache.cc` calls `m_dram->full` before issuing and before draining the latency queue.
- Symptom: "Can this request enter DRAM?" is not represented as one policy. The result depends on scheduler type, write/read status, queue-limit zero semantics, separate write queue enablement, and upstream partition timing.
- Consequence: Changing queue sizes, adding a traffic class, or tightening assertions can cause mismatched upstream backpressure and internal scheduler capacity. Bugs here may show up as deadlock, unchecked queue growth, or altered memory latency.
- Suggested remedy: Later, centralize DRAM admission policy behind one helper used by `full`, scheduler assertions, and any partition credit calculations. Preserve the legacy behavior that queue size `0` means unlimited.
- Validation if refactored later: Exercise FIFO, FR-FCFS finite queues, FR-FCFS unlimited queues, separate write queue on/off, and latency-queue admission; compare `full()` answers, queue lengths, and deadlock freedom.
- Skill rule to extract: Simulator backpressure rules should have one owner; config values that affect both admission and internal asserts must not be reinterpreted in multiple files.

### Finding 7: Config-dependent bank-group assumptions are fragile

- Issue name: Bank-group indexing has hidden limits and weak invalid-policy handling
- Category: fragile config handling / cognitive overload
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `dram_t::cycle` line 364 uses `std::bitset<8>` with a comment assuming at most 8 bank groups; `get_bankgrp_number` in `dram.cc` lines 876-886 supports `HIGHER_BITS` and `LOWER_BITS`, but the invalid-policy branch calls `assert(1)` and returns `0`; constructor setup in lines 99-115 derives bank group indices from `nbk / nbkgrp`.
- Symptom: Bank-group behavior depends on configuration values that are not locally validated. The bitset width, division assumptions, and invalid-policy path encode constraints indirectly.
- Consequence: A future memory configuration with more than 8 bank groups, non-divisible bank counts, or a bad bank-group policy can produce wrong stats or silently map groups to zero in non-obvious ways. The code may still run, making the error hard to diagnose.
- Suggested remedy: Later, add explicit config validation near construction for `nbkgrp`, `nbk % nbkgrp`, and policy enum values; replace fixed `bitset<8>` with a config-sized representation if larger bank groups are supported.
- Validation if refactored later: Run configs for existing bank-group counts plus boundary cases; verify group IDs, BLP group stats, and assertion behavior for invalid policies.
- Skill rule to extract: Config-derived hardware dimensions should be validated at construction, and stats containers should size from config rather than comments.

### Finding 8: Output responsibilities are duplicated and inconsistent

- Issue name: Reporting, visualizer, and power snapshots each hand-format overlapping counter sets
- Category: duplicated knowledge / fragile trace handling / mixed responsibilities
- Risk level: low
- Refactor suitability: good
- Evidence with file/function/class names: `dram_t::print` in `dram.cc` lines 695-784, `print_stat` lines 800-815, `visualizer_print` lines 817-858, and `set_dram_power_stats` lines 860-874 all expose partially overlapping DRAM counters. `print` writes both to `simFile` and directly to stdout via `printf`.
- Symptom: There are several output paths with their own field lists, names, formatting, interval reset behavior, and destination streams.
- Consequence: Adding or renaming a counter requires edits in multiple places, and diagnostics can diverge from visualizer or power-model inputs. Direct stdout printing also makes report capture less predictable.
- Suggested remedy: Later, introduce a small immutable snapshot struct for DRAM counters and let print, visualizer, and power paths format from that snapshot. Preserve exact output text if scripts parse it.
- Validation if refactored later: Compare text stats, stdout diagnostics, visualizer `.gz` output, and power-stat inputs before/after; include interval reset behavior for partial counters.
- Skill rule to extract: When simulator counters feed multiple consumers, snapshot once and format many times; treat output field names and reset timing as compatibility surface.

## 4. Cross-File Dependencies

- `memory_partition_unit` in `l2cache.cc` owns the `dram_t` instance, calls `cycle` every DRAM tick, pushes requests after `dram_latency`, drains `returnq`, and handles writeback completion/credits.
- `dram_sched.cc` implements the FR-FCFS path through `dram_t::scheduler_frfcfs` and `frfcfs_scheduler`, consuming `dram_req_t` fields and mutating DRAM bank request slots.
- `memory_config` supplies timing constants (`tCCD`, `tCCDL`, `tRTW`, `tWTR`, `tRCD`, `tRCDWR`, `tRAS`, `tRP`, `tRC`, `BL`, `CL`, `WL`), queue sizes, scheduler type, bank counts, bank-group indexing, bus mode, and atom size.
- `mem_fetch` is the request payload whose address, access type, data size, status, reply state, and sub-partition ID drive DRAM behavior and completion routing.
- `memory_stats_t` receives access/latency stats from `dram_t`, `dram_sched`, and `mem_latency_stat`, including row locality and request latency histograms.
- `fifo_pipeline` implements `mrqq`, `rwq`, and `returnq`; timing behavior depends on queue min lengths and pop/push order.
- `gpu-sim.cc` defines `dram_t::dram_log`, drives visualizer/power reporting through partition calls, and supplies GPU cycle counters used for request timestamps.
- `hashing.h` supplies bank-index hashing used by `dram_req_t`; bank selection is therefore coupled to address decoding and memory config.
- Compile-time flags `DRAM_VERIFY`, `DRAM_VIEWCMD`, and `DRAM_VISUALIZE` add observable debug/visualizer behavior inside the hot path.

## 5. Recommended Future Refactor Actions

1. Add characterization coverage for `dram_t::cycle` before extraction: command counts, request return order, status transitions, partial counters, and text/visualizer stats.
2. Split `cycle` into private phase helpers without reordering behavior: return drain, scheduler dispatch, pre-issue stats, command issue, post-issue stats, counter decay.
3. Extract common column-command mechanics from `issue_col_command` while preserving separate read/write timing predicates and counters.
4. Add an explicit `dram_t` destructor or RAII storage migration for banks, bank groups, queues, scheduler, and in-flight requests.
5. Document pointer ownership for `dram_req_t` and `mem_fetch` across `mrqq`, bank slots, `rwq`, `returnq`, writeback deletion, and memory partition credit return.
6. Centralize DRAM queue admission/capacity policy, including unlimited queue-size semantics and separate write queue behavior.
7. Validate bank-group config at construction and replace fixed-width group-stat assumptions if configs can exceed eight groups.
8. Introduce a DRAM stats snapshot or recorder after output golden files exist, then make print, visualizer, and power paths consume it.
9. Gradually encapsulate public `dram_t` fields after call-site searches prove which fields are true external dependencies.
10. Keep `scheduler_frfcfs` and `dram_sched` refactors coordinated with this file; the two modules currently share the same bank-state and stats invariants.

## 6. Do-Not-Touch Notes

- Do not reorder the phases inside `dram_t::cycle` casually; stats are sampled both before and after command issue.
- Do not change read/write turnaround counters (`RTWc`, `WTRc`) or `rwq->set_min_length` behavior without mixed-traffic validation.
- Do not alter when `mem_fetch::set_status`, `set_reply`, `set_done`, or writeback deletion occurs; trace and credit behavior depend on these transitions.
- Do not treat `gpgpu_frfcfs_dram_sched_queue_size == 0` as a finite queue; existing `full` semantics treat it as unlimited.
- Do not assume row-buffer locality, BLP, and bandwidth bottleneck counters are merely diagnostic; downstream reports may compare them.
- Do not change bank priority rotation or dual-bus row/column issue order without checking command-order and fairness effects.
- Do not move `dram_t::dram_log` or partial-counter resets without preserving `SAMPLELOG`, `DUMPLOG`, and visualizer interval semantics.
- Do not remove `friend class frfcfs_scheduler` or encapsulate DRAM internals in one sweep; scheduler behavior currently depends on those internals.
- Do not change bank indexing or bank-group indexing behavior without address-decoder and hashing regression checks.
