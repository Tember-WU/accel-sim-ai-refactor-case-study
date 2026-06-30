---
name: accel-sim-refactor
description: >
  Behavior-preserving Accel-Sim / GPGPU-Sim C++ refactoring guidance. Use when
  modifying or reviewing simulator code for readability, maintainability,
  modularity, helper extraction, comments, assertions, or cleanup in
  trace-driven simulation, shader pipeline, especially focused or aggressive
  `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` refactoring, GPU simulation
  control, option/config parsing, statistics/reporting, cache/memory/DRAM, or
  simulator framework code.
  Do not use for changing modeling assumptions, adding architecture features,
  changing simulator semantics, optimizing host runtime or simulated IPC, or
  changing benchmark methodology unless the user explicitly asks.
---

# Accel-Sim Refactor

## Project Goal

Preserve original simulation behavior first. Improve readability, maintainability, modularity, and local reasoning second. Prefer small, reviewable, behavior-preserving patches.

Use Brooks reports as a risk map and knowledge base, not as an exhaustive issue list. Large files may contain smaller local refactor opportunities not listed in the reports.

Relevant references:
- Read `references/brooks-report-usage.md` before using Brooks reports.
- Read `references/risk-map.md` when classifying risk or touching known fragile modules.
- Read `references/shader-cc-focused-mode.md` when the user asks to refactor only `shader.cc`, to use profiling critical-path results, or to do a broad/aggressive pass over shader pipeline code.
- Read `references/validation-checklist.md` before proposing or running validation.
- Read `references/validation-commands.md` before choosing build/run commands.
- Read `references/git-policy.md` before editing or reporting changes.
- Read `references/assertion-comment-policy.md` before adding assertions, input validation, or comments.

## Shader.cc Focused Refactor Mode

When the user asks to refactor only `shader.cc`, asks to focus on the profiled shader hot path, or asks for a broad/aggressive refactor of `shader.cc`, use focused mode instead of the full workflow. In this mode:

- Target exactly `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc`.
- Read `references/shader-cc-focused-mode.md` before planning or editing.
- Read the entire file and produce an opportunity inventory before the first patch.
- Inspect related headers/callers as needed, but do not edit files other than `shader.cc` unless the user explicitly expands scope.
- Treat "aggressive" as permission to continue through many safe local opportunities in multiple batches, not permission to change simulator semantics.
- Prefer multiple reviewable batches over one giant patch; run validation between batches.
- Stop if a desired cleanup requires changing stage order, scheduler decisions, warp/SIMT semantics, timing, stats, public interfaces, or cross-file ownership contracts.

## Full Workflow Mode

When the user asks to run the full Accel-Sim refactor workflow, first read:

`AI-assissted-refactor-workflow/workflow.md`

Then follow the round files referenced by that workflow in order:

1. `AI-assissted-refactor-workflow/rounds/round0-preflight.md`
2. `AI-assissted-refactor-workflow/rounds/round1-low-risk.md` - must perform a scope-wide low-risk sweep across Accel-Sim-related source files. Each eligible file in scope must receive a behavior-preserving low-risk refactor, or the report must document why no safe executable change exists for that file.
3. `AI-assissted-refactor-workflow/rounds/round2-medium-risk.md` - must perform a scope-wide controlled medium-risk sweep across the same Accel-Sim-related source inventory. Each eligible file must receive a controlled behavior-preserving medium-risk refactor, or the report must document why the file is unsafe for Round 2.
4. `AI-assissted-refactor-workflow/rounds/round3-global-validation.md` - performs an integrated final source cleanup/refactor across the workflow scope before global validation.

Execute the workflow round by round. Do not skip validation gates.

Proceed automatically from one round to the next only if the previous round reports `PASS`.

Stop immediately if:
- preflight fails,
- build fails,
- validation results differ from baseline in key simulator stats,
- new warnings/errors/assertions appear,
- unrelated source files are modified,
- a requested change touches forbidden simulator semantics,
- the workflow would overwrite baseline results.

Do not `git add`, `git commit`, or `git push` unless the user explicitly asks.

If the workflow stops, create or update the relevant round report with:
- failure point,
- suspected cause,
- changed files,
- validation result,
- recommended next action.

### Scope-Wide Round Expectations

For full workflow mode, "all Accel-Sim-related files" means the source files under the workflow scope that participate in simulator behavior or simulator-facing configuration/reporting:

- `gpu-simulator/accel-sim.cc`
- `gpu-simulator/accel-sim.h`
- `gpu-simulator/main.cc`
- `gpu-simulator/python_wrapper/`
- `gpu-simulator/trace-driven/`
- `gpu-simulator/trace-parser/`
- `gpu-simulator/gpgpu-sim/src/`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/`
- simulator-facing helper headers and C/C++ source files under `gpu-simulator/`

Normally exclude generated files, benchmark traces, build outputs, logs, validation outputs, scripts that launch benchmarks unless the round explicitly plans a workflow-script-only edit, and files outside the Accel-Sim simulator source boundary.

For each round, create or update a source inventory that lists every in-scope file, its risk category, whether it is tracked or ignored by Git, whether a Brooks per-file report exists, and the round action:

- `refactored`
- `supporting-comment-only`
- `skipped-no-safe-change`
- `skipped-high-risk`
- `skipped-not-source`

A scope-wide round may include many small patches, but every patch must stay local, behavior-preserving, and reviewable. Do not turn a scope-wide sweep into a broad architecture rewrite or formatting sweep. If any file cannot be safely changed without touching forbidden semantics, skip that file and document the reason instead of forcing a risky edit.

When Git ignores in-scope source files, do not rely on `git diff` alone. Use a manifest/checksum audit before and after editing for ignored source trees, and include the manifest diff summary in the round report. Stop if the manifest shows a file changed outside the planned scope.


## Destructive Command Policy

During full workflow execution, never delete files or directories automatically. Do not run `rm`, `rm -r`, `rm -rf`, `rmdir`, `find ... -delete`, `git clean`, `git reset`, `git checkout -- <file>`, `git restore <file>`, or equivalent destructive commands.

If cleanup, deletion, reset, restore, or overwrite appears necessary, stop and ask the user first.

If a round output directory already contains files, do not clear it. Report the conflict and ask the user how to proceed.

## Scope

Cover:
- `gpu-simulator/`
- `gpu-simulator/trace-driven/`
- `gpu-simulator/trace-parser/`
- `gpu-simulator/gpgpu-sim/src/`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/`
- option/config parsing code
- statistics/reporting code
- initialization and simulation control code
- helper utilities and scripts only when relevant

Normally ignore unless explicitly requested:
- `hw_run/`
- `checkpoint_files/`
- `example_trace/`
- `sim_run_*/`
- generated output files
- benchmark trace data
- logs
- compiled artifacts

## Core Rules

- Preserve simulator semantics, public APIs, config option names, output labels, output formats, initialization order, and ownership/lifetime contracts unless the user explicitly approves a behavior change.
- Treat behavior-preserving as preserving: completion status, kernel count, simulated instruction count, simulated cycles/IPC when relevant, stat names and output format, config option names and valid config behavior, kernel launch ordering, trace parser behavior, and simulator semantics.
- Never optimize host wall-clock runtime, simulated cycles, or simulated IPC unless the user explicitly asks.
- Never claim performance improvement unless measured under identical environment, trace, config, and build settings.
- Distinguish host wall-clock runtime, simulated cycles, simulated IPC, and functional correctness/completion.
- Necessary comments, documentation, and assertions are allowed when they clarify existing assumptions or make hidden invariants explicit.
- Assertions must only enforce assumptions already required by existing code.
- Do not add assertions or stricter config/trace validation that rejects previously valid behavior unless the user explicitly approves a behavior change.
- Do not remove assertions unless replacing them with equivalent or better validation.
- Do not change benchmark scripts unless requested.
- Inspect `git status` before editing when possible, do not overwrite unrelated user changes, and never `git add`, `git commit`, or `git push` unless explicitly asked.

## Brooks Reports

Before touching a file, check `AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md` and whether a corresponding per-file report exists under `AI-assissted-refactor-workflow/brooks-reports/per-file/`.

Treat findings as:
- risk hints
- known issue patterns
- cross-file dependency notes
- do-not-touch constraints
- validation prompts

Do not treat findings as:
- a complete list of allowed refactors
- permission to change behavior
- proof that an issue still exists in current source

When proposing a refactor, state whether it addresses:
- an existing Brooks finding
- a newly discovered local issue
- a documentation/assertion gap
- a validation gap

If a new local issue is found outside Brooks reports, record it in the proposal, classify risk, explain why it is safe or unsafe to address, avoid expanding patch scope without user approval, and optionally suggest adding it to the Brooks finding index later.

Do not edit Brooks reports by default. Suggest report/index updates only when the user asks for documentation maintenance or when the final summary needs to name a follow-up.

## Risk Classification

Low risk means behavior-preserving and easy to validate. In the full workflow, a low-risk round should still include executable source cleanup; comments alone are supporting work, not a completed refactor round:
- extract small helper functions from long functions without changing control flow
- consolidate duplicated string/path/config parsing logic while preserving accepted input behavior
- isolate formatting/reporting logic from computation when output remains identical
- replace repeated magic constants with named constants only when semantics are obvious
- add comments documenting existing behavior, ownership, initialization order, or invariants as support for a source refactor
- add assertions for assumptions already required by existing code
- improve local variable names when scope is small and meaning is clear
- split mechanical setup code from orchestration code while preserving order
- wrap repeated parsing logic without changing accepted input behavior

Medium risk can be useful but requires a plan and explicit user approval before editing:
- split very large functions such as trace instruction decoding
- extract opcode, memory, power, latency, or cache classification helpers
- reorganize trace parser logic
- separate statistics collection from statistics printing
- clean simulator initialization code
- reduce friend access or introduce narrow context objects
- replace parallel scalar fields with structured data
- improve config validation when malformed inputs are involved

High risk requires stopping before edits and producing a risk analysis plus validation plan:
- shader pipeline semantics
- fetch/decode/issue/execute/writeback ordering
- scheduler behavior
- warp execution semantics
- SIMT stack behavior
- active mask semantics
- cache and memory model behavior
- DRAM timing behavior
- interconnect behavior
- kernel launch ordering
- CTA/warp initialization order
- trace-driven instruction allocation/deletion ownership contract
- trace parser ownership of kernel trace data
- opcode map selection across binary versions
- LDGSTS, LDGDEPBAR, DEPBAR, barrier, atomic, tensor, and special instruction handling
- latency and initiation interval semantics
- statistics timing and names
- command-line option names and config file compatibility

## Required Workflow Before Editing

Before modifying source code:

1. Identify the file/module being changed.
2. Inspect `git status` when possible.
3. Check the Brooks findings index and relevant per-file report if available.
4. Inspect current source code, call sites, and class relationships.
5. Summarize the current responsibility of the code.
6. Classify the requested change as low, medium, or high risk.
7. State whether the change is behavior-preserving.
8. Describe expected unchanged behavior.
9. Produce a small patch plan.
10. Ask for confirmation if the change is medium or high risk, broad, or touches simulator semantics.

If the user asks to edit directly, still include a short proposal before making changes unless the edit is very small and low risk.

## Required Workflow While Editing

- Make the smallest useful patch.
- Keep one patch focused on one refactor goal.
- Avoid unrelated formatting.
- Avoid mixing helper extraction, renaming, formatting, assertion changes, and logic cleanup in one patch unless explicitly approved.
- Avoid broad formatting and `clang-format` on large legacy files unless requested.
- Preserve public APIs unless explicitly approved.
- Preserve initialization order unless explicitly justified.
- Preserve existing output names and formats.
- Preserve config option names.
- Do not change simulator semantics to make the code look cleaner.

## Required Workflow After Editing

After each refactor:
- Summarize `git diff`.
- State whether the patch addresses a Brooks finding, a newly discovered local issue, or both.
- Propose or run validation appropriate to the risk level.

Validation must distinguish build validation, small trace validation, and full benchmark validation. Do not hard-code a universal command; discover reliable commands from `run_simulator_command.txt`, `short-tests.sh`, `README.md`, `AI-assissted-refactor-workflow/`, and existing validation notes. If paths, configs, traces, or environment requirements are uncertain, ask the user or provide a validation plan instead of guessing.

Minimum validation should consider:
- build check
- small trace-driven benchmark if available
- before/after simulator completion
- kernel count
- total simulated instructions
- total cycles
- total IPC
- selected important stats
- absence of new warnings/errors

Use `AI-assissted-refactor-workflow/baseline/run_baseline.sh` and baseline results as project-local comparison clues when appropriate. Do not assume benchmark data under ignored paths should be inspected unless validation requires it or the user asks.

Validation honesty:
- If only build passes, say only build was validated.
- If a small trace was not run, say behavior equivalence is not fully validated.
- If stats differ, stop and analyze before continuing.
- Do not claim performance improvement unless measured under identical environment, trace, config, and build.

## File-Specific Rules

Trace-driven code:
- Treat trace instruction decoding as high-value and high-risk.
- Prefer helper extraction that preserves exact decision order and output fields.
- Do not change trace instruction lifetime ownership casually.
- Do not reorder trace initialization.
- Do not alter special instruction flags casually.
- Add comments for implicit contracts before attempting ownership or pipeline refactors.

Shader pipeline:
- Treat fetch/decode/issue/execute ordering as simulator semantics.
- Do not refactor scheduler/pipeline code unless the user explicitly chooses it and accepts stronger validation.
- Prefer documentation and local readability improvements over structural rewrites.

Config/option parsing:
- Treat as a good early refactor candidate.
- Preserve option names and existing config compatibility.
- If validation changes malformed-input behavior, call it out as a behavior change.

Stats/reporting:
- Preserve stat names and output format unless the user asks otherwise.
- Separate formatting only if before/after output is identical.
- Do not change when stats are sampled or accumulated.

Memory/cache/DRAM:
- Treat as high-risk simulator semantics.
- Avoid logic changes.
- Prefer comments, small helper extraction, and no-op readability cleanup only with strong validation.
- Do not change cache policy, memory space classification, DRAM timing, or interconnect behavior casually.

## Refactor Proposal Format

Use this format for every refactor proposal:

```markdown
# Refactor Proposal: <title>

## Target Files
- ...

## Motivation
- Brooks finding addressed:
- Newly discovered issue:
- Why this matters:

## Current Behavior to Preserve
- ...

## Proposed Change
- ...

## Risk Classification
- Low / Medium / High
- Why:

## Expected Benefits
- readability:
- maintainability:
- debugging:
- validation:

## Validation Plan
- build:
- benchmark:
- stats to compare:
- failure signs:

## Patch Plan
1.
2.
3.

## Do-Not-Touch Constraints
- ...
```

## Refactor Summary Format

After editing, report:

```markdown
# Refactor Summary

## Files Changed
- ...

## What Changed
- ...

## What Did Not Change
- simulator semantics:
- config interface:
- stats output:
- initialization order:
- ownership/lifetime:

## Validation Performed
- commands:
- results:

## Remaining Risks
- ...

## Follow-up Suggestions
- ...
```
