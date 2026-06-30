# Risk Map

## Low-Risk Starting Points

Prefer these when the user asks for early behavior-preserving cleanup:

- local helper extraction from long functions without changing control flow
- config string parsing helpers with identical accepted inputs
- output formatting helpers that produce byte-identical labels/order/values
- comments documenting ownership, initialization order, or invariants
- assertions for assumptions already required by existing code
- small local renames with obvious meaning and tight scope

Good early candidates often include option/config parsing and narrow trace parser cleanup, provided compatibility is preserved.

## Scope-Wide Low-Risk Sweeps

When the full workflow asks for low-risk refactoring across all Accel-Sim-related files, apply low-risk changes file by file rather than concentrating the whole round in one module. Suitable per-file actions include:

- extracting one tiny local helper around repeated mechanical code;
- replacing an obvious local magic constant with a named constant;
- narrowing variable scope or renaming a small local variable with clear meaning;
- isolating string/path/config formatting without changing bytes printed or values parsed;
- adding a supporting comment for a non-obvious existing contract when paired with executable cleanup in the same file or nearby module.

Do not force a change into a file whose only available edits would touch high-risk simulator semantics. Mark it `skipped-high-risk` or `skipped-no-safe-change` and document the reason.

## Medium-Risk Areas

Plan first and ask for approval before editing:

- trace parser staged parsing
- trace instruction decoder decomposition
- opcode/memory/power/latency/cache classification helpers
- simulator initialization cleanup
- stats collection versus stats printing separation
- friend-access reduction or narrow context objects
- replacing parallel scalar fields with structured data
- malformed config validation

For these, state exactly which outputs remain unchanged and recommend before/after comparisons.

## Scope-Wide Medium-Risk Sweeps

When the full workflow asks for medium-risk refactoring across all Accel-Sim-related files, still keep each file's patch bounded. A controlled medium-risk sweep should use one of these patterns per eligible file:

- extract a well-bounded helper from an existing large function while preserving order and side effects;
- split parsing, formatting, or setup logic behind the same public API;
- introduce a narrow read-only context/helper object without changing ownership;
- consolidate parallel scalar handling only when assignments and uses remain mechanically equivalent;
- add explicit documentation of a high-risk boundary and skip executable refactoring for that file if behavior cannot be proven stable.

Do not interpret "all files" as permission to refactor scheduler, cache, memory, DRAM, SIMT, warp execution, trace ownership, or stat timing semantics. Those files may receive tightly scoped readability extraction only if it is mechanically equivalent and strongly validated; otherwise skip and report.

## Shader.cc Focused Aggressive Sweeps

When the user explicitly chooses `shader.cc` as the only refactor target, use `references/shader-cc-focused-mode.md` and classify risk at the function/block level instead of treating the whole file as uniformly untouchable.

Allowed low-risk work in `shader.cc`:

- read the whole file and collect many local opportunities;
- extract file-local helpers that preserve exact statement order and side effects;
- name repeated local predicates without changing truth conditions;
- narrow local variable scope;
- add comments for existing scheduler, pipeline, operand collector, or ownership contracts;
- consolidate repeated mechanical loops only when iteration order, mutation order, and outputs stay identical.

Controlled medium-risk work in `shader.cc`:

- split long stage functions into file-local helpers when the helper boundary is mechanically obvious;
- isolate operand collector or scoreboard-adjacent checks without changing scheduling decisions;
- separate stat/log formatting from computation when emitted text, values, and timing stay identical.

Still high-risk and usually skipped:

- changing fetch/decode/issue/execute/writeback order;
- changing scheduler choices, dual-issue behavior, scoreboard hazards, SIMT stack behavior, active masks, warp state transitions, memory issue timing, `ldst_unit` timing, specialized-unit handling, or stats timing.

Aggressive means keep going through safe local opportunities across the file. It does not mean optimize or simplify simulator semantics.

## High-Risk Areas

Do not casually edit:

- `gpgpu_sim::cycle` and `sst_gpgpu_sim::SST_cycle` phase order
- shader `cycle`, fetch/decode/issue/execute/writeback order
- scheduler behavior, dual issue, hazards, scoreboard, and dispatch register use
- SIMT stack, active masks, warp execution semantics
- LDGSTS, LDGDEPBAR, DEPBAR, barriers, atomics, tensor, specialized-unit handling
- cache/memory/DRAM/interconnect behavior and timing
- kernel launch, CTA issue, warp initialization, and runtime cache preference timing
- trace instruction allocation/deletion ownership between trace warp fetch, base decode, issue, and deletion
- `kernel_trace_t` stream lifetime and parser finalization
- opcode map selection across binary versions
- latency/initiation interval semantics
- stat names, report order, sampling time, and reset timing
- command-line option names and config file compatibility

If a requested change touches these areas, stop before editing and produce a risk analysis plus validation plan.

## Module-Specific Notes

Trace-driven:
- Preserve parsed fields: `op`, `sp_op`, `memory_op`, `cache_op`, `space`, latency, initiation interval, active mask, and special flags.
- Preserve trace initialization order and instruction lifetime ownership.

Shader:
- Treat stage order and scheduler decisions as semantics.
- Prefer comments and small local readability improvements until characterization exists.

GPU root:
- Treat top-level cycle phases, kernel lifecycle, stats printing, visualizer, power hooks, and runtime launches as observable behavior.
- Preserve `gpu_sim_cycle` increment timing and stat reset timing.

Option parser:
- Preserve public C API, `-config` behavior, bool optional-value semantics, duplicate-name behavior, `OPT_CSTR` lifetime assumptions, and printed config format.

Trace parser:
- Preserve trace version behavior, lineinfo consumption, opcode-derived memory-width override, address decompression, command-list prefixes, kernel trace stream lifetime, and cleanup ordering.

Stats/reporting:
- Printing is behavior. Preserve names, order, values, reset timing, and downstream script compatibility.

Memory/cache/DRAM:
- Treat request timing, packet fields, cache policy, memory-space classification, DRAM commands, and interconnect movement as simulator semantics.
