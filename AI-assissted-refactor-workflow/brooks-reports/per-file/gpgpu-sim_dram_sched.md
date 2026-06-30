# Brooks Review Report: gpgpu-sim dram_sched

## 1. Scope

Inspected files:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram_sched.h`: declares `frfcfs_scheduler`, its queue/bin state, read/write scheduling mode, and the public scheduler API used by `dram_t`.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram_sched.cc`: implements FR-FCFS request insertion, per-bank row-bin scheduling, row-locality/stat collection, debug printing, and `dram_t::scheduler_frfcfs`.

Brief call-site inspection:

- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram.cc`: constructs `frfcfs_scheduler`, checks fullness/queue length through it, invokes `scheduler_frfcfs` from `dram_t::cycle`, and prints scheduler state through `visualize`.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/dram.h`: stores `m_frfcfs_scheduler`, exposes many DRAM internals to the scheduler through `friend class frfcfs_scheduler`, and owns bank timing/request state.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/gpu-sim.h` and `gpu-sim.cc`: define/register scheduler configuration, including FR-FCFS queue sizes, separate-write-queue enablement, and write high/low watermarks.
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/l2cache.cc`: computes shared credit limits from FR-FCFS queue-size settings, including the separate write queue.

## 2. Responsibility Summary

`dram_sched` owns the FR-FCFS memory scheduler for each DRAM partition. It accepts `dram_req_t` objects from `dram_t::mrqq`, stores them in per-bank row bins, chooses row-hit requests before older row-miss requests, optionally switches between read and write queues using high/low watermarks, updates row-buffer and latency statistics, and assigns selected requests back to `dram_t` bank slots.

The file is not only an algorithm module. It also reaches into DRAM timing state, global GPU cycle state, memory stats, request status tracing, queue-capacity policy, and read/write turnaround policy. That makes it a high-semantic-risk file: small local edits can change simulator timing, row locality, memory latency stats, or queue backpressure behavior.

## 3. Main Findings

### Finding 1: `schedule` mixes queue selection, row-hit policy, stats, and mutation

- Issue name: FR-FCFS selection routine has multiple responsibilities
- Category: cognitive overload / mixed responsibilities / change propagation
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `frfcfs_scheduler::schedule` in `dram_sched.cc` lines 109-199 switches read/write mode, selects current queue/bin structures, resolves row-hit vs row-miss behavior, calls `data_collection`, updates row-buffer stats, erases queue/bin entries, and decrements pending counters.
- Symptom: A single routine controls scheduling policy and several side effects whose ordering matters. Understanding the row-hit result requires tracking `m_mode`, queue aliases, `m_current_last_row`, map/list iterators, `data_collection`, and pending counters together.
- Consequence: A future change to only the scheduling policy can accidentally change stats timing, queue accounting, or row-bin cleanup. Because this function runs every DRAM cycle through `dram_t::scheduler_frfcfs`, such drift can alter performance results while still compiling and running.
- Suggested remedy: Later, extract small internal helpers behind the same public behavior: read/write mode update, queue-view selection, next-row-bin selection, request removal/accounting, and stats recording. Keep extraction mechanical first; do not change row-hit, row-miss, or counter update order.
- Validation if refactored later: Run trace-level characterization comparing scheduled request order, `prio`, row-buffer hit counters, `concurrent_row_access`, `row_access`, pending counts, and memory latency stats before/after for read-only, write-only, mixed, row-hit-heavy, and row-miss-heavy traffic.
- Skill rule to extract: In simulator hot paths, split long policy routines only after preserving the exact side-effect order with characterization tests.

### Finding 2: Read and write queue structures duplicate the same invariants

- Issue name: Parallel read/write queues require synchronized edits
- Category: duplicated logic / duplicated knowledge / change propagation
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `frfcfs_scheduler` members in `dram_sched.h` lines 57-67 define `m_queue`, `m_bins`, `m_last_row` and parallel `m_write_queue`, `m_write_bins`, `m_last_write_row`; constructor initialization in `dram_sched.cc` lines 42-68; insertion logic in lines 72-86; schedule queue-view aliases in lines 112-136.
- Symptom: The same queue/bin/last-row concept exists twice with different member names and separate allocation/initialization/insertion paths. The write path is conditionally allocated only when `seperate_write_queue_enabled` is set.
- Consequence: Any future queue behavior change, bin invariant fix, or cleanup logic must be applied to both queue families. Missing one side can create read/write asymmetry that appears only under separate-write-queue configurations.
- Suggested remedy: Later, introduce a small internal `BankedRowQueue` value that owns the per-bank list, row-bin map, and last-row pointer array. Then instantiate one for reads and optionally one for writes while keeping public counters and scheduling semantics unchanged.
- Validation if refactored later: Compare behavior with `-dram_seperate_write_queue_enable` off and on; verify queue capacity asserts, newest-at-front/oldest-at-back ordering, row-bin erasure, and read/write pending counters.
- Skill rule to extract: Parallel queue state for two traffic classes should be represented by one tested queue abstraction before adding new scheduling modes.

### Finding 3: Scheduler and DRAM have inappropriate intimacy

- Issue name: Scheduler mutates DRAM internals through friendship and raw pointers
- Category: dependency disorder / unclear ownership-lifetime / change propagation
- Risk level: high
- Refactor suitability: maybe
- Evidence with file/function/class names: `dram.h` stores `class frfcfs_scheduler *m_frfcfs_scheduler` and declares `friend class frfcfs_scheduler`; `frfcfs_scheduler` stores `dram_t *m_dram` in `dram_sched.h`; `data_collection` reads `m_dram->m_gpu`, `m_dram->id`; `schedule` updates `m_dram->access_num`, `write_num`, `read_num`, and hit counters.
- Symptom: The scheduler is nominally a separate class but depends on DRAM's internal identity, stats counters, GPU cycle access, and bank-current-row state passed from `dram_t`.
- Consequence: Changes to DRAM stats layout, cycle accounting, or bank state are coupled to scheduler internals. Conversely, refactoring scheduler code can change DRAM-level metrics. The `friend` boundary makes ownership and responsibility less visible to maintainers.
- Suggested remedy: Later, narrow the scheduler boundary by passing explicit context objects or callbacks for stats/cycle reporting, and by moving DRAM-level counter mutation either into `dram_t::scheduler_frfcfs` or a dedicated stats recorder. Do this incrementally; do not remove friendship until replacement accessors are stable.
- Validation if refactored later: Compare DRAM print/stat output, visualizer output, row-buffer locality metrics, and latency stats across FIFO and FR-FCFS configurations to ensure ownership changes did not alter metric updates.
- Skill rule to extract: A helper class declared as `friend` to its owner is a refactor warning; first document and pin the exact state it is allowed to observe or mutate.

### Finding 4: Raw ownership has no visible destructor or RAII boundary

- Issue name: Scheduler allocates arrays manually without corresponding cleanup in the class
- Category: unclear ownership/lifetime / accidental complexity
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `frfcfs_scheduler` declares raw pointer arrays in `dram_sched.h` lines 57-67 and allocates them with `new[]` in `dram_sched.cc` lines 42-68; no destructor is declared in `dram_sched.h`, and local search found no `frfcfs_scheduler::~frfcfs_scheduler` or `delete[]` cleanup.
- Symptom: Queue/bin arrays, last-row pointer arrays, and row-service arrays are allocated manually, while ownership and lifetime are implicit in the simulator's partition lifetime.
- Consequence: Short-lived simulator tools, repeated initialization in tests, or future multi-run embedding can leak scheduler storage. More importantly for refactoring, maintainers must preserve pointer validity across list/map mutations without a local owner type expressing that invariant.
- Suggested remedy: Later, replace raw arrays with `std::vector` of queue/bin structures or add a destructor as a compatibility-preserving first step. Prefer a typed container after behavior is characterized.
- Validation if refactored later: Run repeated construct/destroy harnesses under ASAN/Valgrind if available; compare request ordering and pointer stability under per-bank row-bin insertion/removal.
- Skill rule to extract: Legacy simulator components that allocate per-bank arrays should get explicit ownership boundaries before being reused in tests or multi-run drivers.

### Finding 5: Hidden ordering dependency in row-service stats

- Issue name: Row activation stats depend on when `data_collection` is called
- Category: hidden ordering dependencies / fragile stat handling
- Risk level: medium
- Refactor suitability: maybe
- Evidence with file/function/class names: `frfcfs_scheduler::data_collection` in `dram_sched.cc` lines 89-107 updates `max_servicetime2samerow`, resets `concurrent_row_access`, and increments `num_activates`; `schedule` calls it only when the current row has no bin and the oldest request selects a different row, lines 143-150.
- Symptom: The stats update is tied to one branch of row-bin selection, not to an explicit row activation event in `dram_t::issue_row_command`.
- Consequence: Moving selection logic, changing row-hit priority, or altering how `m_current_last_row` is cached can silently change row service time and activation statistics even if actual DRAM command timing remains the same.
- Suggested remedy: Later, rename/document this as scheduler-observed row-service transition, or move the stat update nearer the actual row activation/precharge state machine if semantics allow. Treat the latter as behavior-changing unless validated.
- Validation if refactored later: Compare `num_activates`, `max_servicetime2samerow`, `max_conc_access2samerow`, and row-buffer hit counts against a known trace with repeated same-row accesses and forced row switches.
- Skill rule to extract: Stats updated from scheduler branches must be labeled as scheduler-observed semantics before moving them toward hardware-event code.

### Finding 6: Queue fullness knowledge is split across scheduler, DRAM, config, and L2 credits

- Issue name: FR-FCFS capacity policy is encoded in multiple modules
- Category: duplicated knowledge / fragile config handling / change propagation
- Risk level: medium
- Refactor suitability: good
- Evidence with file/function/class names: `add_req` asserts against `gpgpu_frfcfs_dram_sched_queue_size` and `gpgpu_frfcfs_dram_write_queue_size`; `dram_t::full` in `dram.cc` lines 164-178 repeats separate read/write capacity logic; `memory_config::reg_options` in `gpu-sim.cc` registers `-gpgpu_frfcfs_dram_sched_queue_size`, `-dram_seperate_write_queue_enable`, and `-dram_write_queue_size`; `memory_config::init` parses write queue size/watermarks with `sscanf`; `l2cache.cc` lines 128-135 folds these sizes into shared credit limits.
- Symptom: The meaning of "full" for FR-FCFS queues is not owned by one object. Queue limits, unlimited behavior, read/write split behavior, write queue size, and credit arithmetic are distributed across scheduler, DRAM, memory config, and L2 arbitration metadata.
- Consequence: Changing queue capacity semantics, adding another traffic class, or fixing write-queue parsing can require coordinated edits in several files. A missed update could cause either false backpressure or unchecked queue growth.
- Suggested remedy: Later, centralize FR-FCFS queue-capacity queries in a small config/policy helper used by `dram_t::full`, scheduler asserts, and credit-limit calculation. Preserve the legacy behavior that sched queue size `0` means unlimited.
- Validation if refactored later: Exercise queue-limit `0`, finite read queue, separate write queue on/off, write queue size below/above watermarks, and L2 credit calculation; compare `full()` results and assertion thresholds.
- Skill rule to extract: When a simulator config value controls both queue admission and upstream credits, expose one policy query instead of duplicating the arithmetic.

### Finding 7: `dram_t::scheduler_frfcfs` lives in scheduler file and mixes handoff, stats, arbitration

- Issue name: DRAM orchestration method is implemented outside the DRAM implementation file
- Category: mixed responsibilities / dependency disorder / cognitive overload
- Risk level: low
- Refactor suitability: maybe
- Evidence with file/function/class names: `dram_t::scheduler_frfcfs` is implemented in `dram_sched.cc` lines 207-258, while `scheduler_fifo`, `cycle`, `issue_col_command`, and `issue_row_command` live in `dram.cc`.
- Symptom: The FR-FCFS-specific scheduler class and a `dram_t` orchestration method share one translation unit. The method drains `mrqq`, updates power/read/write stats, sets `mem_fetch` statuses, calls scheduler insertion/selection, rotates `prio`, assigns `bk[b]->mrq`, and updates memory-latency stats.
- Consequence: Maintainers must inspect both `dram.cc` and `dram_sched.cc` to understand one DRAM cycle's scheduling behavior. Changes to status tracing or latency stats may be made in the FR-FCFS path but missed in FIFO, or vice versa.
- Suggested remedy: Later, either move `dram_t::scheduler_frfcfs` beside other `dram_t` scheduling methods in `dram.cc`, or make `dram_sched.cc` clearly own all FR-FCFS orchestration by extracting status/stat handoff helpers. Prefer a file move only if build history and review scope make it low-noise.
- Validation if refactored later: Compare `mem_fetch` status transitions, `total_n_access`, read/write totals, bank assignment, `prio`, and `mrq_lat_table` updates before/after for FIFO and FR-FCFS modes.
- Skill rule to extract: A method defined in another module's file should either be pure algorithm support or explicitly documented as part of that module's ownership boundary.

### Finding 8: Debug printing ignores its output parameter and separate write queue

- Issue name: `print(FILE *fp)` does not honor its declared interface
- Category: cognitive overload / fragile diagnostics
- Risk level: low
- Refactor suitability: good
- Evidence with file/function/class names: `frfcfs_scheduler::print(FILE *fp)` in `dram_sched.cc` lines 201-205 calls `printf` directly and prints only `m_queue[b].size()`, not `m_write_queue[b].size()` when separate write queues are enabled.
- Symptom: The method signature implies caller-controlled output, but the implementation writes to stdout and shows only the read/main queue length.
- Consequence: Diagnostics can mislead when write queues are enabled, and future tooling that redirects DRAM debug output through `FILE *fp` will not capture scheduler lines.
- Suggested remedy: Later, switch to `fprintf(fp, ...)` and include write queue lengths under the separate-write-queue mode. Treat output text as observable if regression scripts parse it.
- Validation if refactored later: Compare `dram_t::visualize` output with separate write queue on/off and confirm redirected `FILE *` captures scheduler diagnostics.
- Skill rule to extract: Diagnostic helpers with `FILE *` parameters should honor the stream and include all mode-dependent state they own.

## 4. Cross-File Dependencies

- `dram_t` owns construction and invocation: `dram.cc` creates `m_frfcfs_scheduler` when `scheduler_type == DRAM_FRFCFS`, calls `scheduler_frfcfs` from `cycle`, and uses scheduler counts in `full`, `que_length`, and queue statistics.
- `dram.h` exposes DRAM internals to `frfcfs_scheduler` through a friend declaration and stores the raw scheduler pointer.
- `dram_req_t` supplies `bk`, `row`, `timestamp`, `rw`, and `mem_fetch *data`; the scheduler relies on these fields already being decoded by `dram_req_t` construction in `dram.cc`.
- `mem_fetch` status transitions are updated in `dram_t::scheduler_frfcfs` before insertion and after bank arbitration.
- `memory_config` supplies `nbk`, `scheduler_type`, FR-FCFS queue limits, `seperate_write_queue_enabled`, write queue size, and write high/low watermarks.
- `memory_stats_t` receives power/read/write totals, memory latency histograms, row access counters, same-row concurrency, same-row service time, and activation counts through both `dram_t::scheduler_frfcfs` and `frfcfs_scheduler`.
- `gpgpu_sim` cycle counters are read through `m_dram->m_gpu` for request status and row-service timing.
- `l2cache.cc` uses FR-FCFS queue-size settings to compute memory partition arbitration credits; queue-limit semantics therefore affect upstream admission.
- `dram_t::issue_row_command` and `issue_col_command` consume the bank request selected by this scheduler; row-hit and row-miss selection changes alter downstream command timing.

## 5. Recommended Future Refactor Actions

1. Add characterization tests or trace comparisons for FR-FCFS scheduling order, row-hit stats, pending counts, and latency stats before editing the scheduler.
2. Extract an internal `BankedRowQueue` that owns per-bank request lists, row bins, and last-row pointers, then use it for both read and write queues.
3. Split `frfcfs_scheduler::schedule` into side-effect-preserving helpers for mode selection, queue view selection, row-bin choice, request removal, and stats updates.
4. Add explicit cleanup or replace raw arrays with RAII containers after pointer/iterator validity is characterized.
5. Centralize queue-capacity policy for FR-FCFS read/write queues so `add_req`, `dram_t::full`, and L2 credit calculation use the same semantics.
6. Document whether `data_collection` represents scheduler row switching or actual DRAM activation; only move it after stats golden tests exist.
7. Decide whether `dram_t::scheduler_frfcfs` belongs with the rest of `dram_t` in `dram.cc` or whether `dram_sched.cc` intentionally owns the entire FR-FCFS orchestration path.
8. Fix `frfcfs_scheduler::print` in a behavior-aware diagnostics pass: honor `FILE *fp` and show write queue state when enabled.
9. Introduce a small scheduler-state dump helper before adding new debug or trace fields, so read/write queues remain symmetric.

## 6. Do-Not-Touch Notes

- Do not casually change newest-at-front / oldest-at-back queue behavior; `add_req` pushes new requests to the front and `schedule` selects from the back of row bins.
- Do not change row-hit preference semantics without comparing request order and row-buffer locality metrics.
- Do not change when `data_collection` is called unless row-service and activation stats are explicitly re-baselined.
- Do not change `m_mode` switching thresholds casually; high/low watermark behavior affects read/write turnaround and starvation behavior.
- Do not treat `gpgpu_frfcfs_dram_sched_queue_size == 0` as an ordinary finite queue size; existing code treats it as unlimited in `dram_t::full`.
- Do not remove the `prio` update behavior in `dram_t::scheduler_frfcfs`; it participates in bank arbitration fairness.
- Do not assume separate write queue behavior is covered by read-queue tests; it uses distinct storage, counters, capacity limits, and mode switching.
- Do not move scheduler stats into DRAM command issue code unless the intended metric changes from scheduler-observed row service to command-observed row activation.
- Do not alter `mem_fetch::set_status` ordering in `scheduler_frfcfs` without checking trace/stat consumers.
