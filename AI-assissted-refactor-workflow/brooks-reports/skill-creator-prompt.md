$Skill Creator
Use Skill Creator to create a repo-local Codex skill for my Accel-Sim refactor project.

Please read and use these files as background knowledge:
- AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md
- AI-assissted-refactor-workflow/brooks-reports/per-file/gpu-simulator_trace-driven.md
- AI-assissted-refactor-workflow/brooks-reports/per-file/gpgpu-sim_shader.md
- AI-assissted-refactor-workflow/brooks-reports/per-file/gpgpu-sim_gpu-sim.md
- AI-assissted-refactor-workflow/brooks-reports/per-file/option_parser.md
- AI-assissted-refactor-workflow/brooks-reports/per-file/gpu-simulator_trace-parser.md
- any existing validation notes, run scripts, benchmark notes, or comparison notes under AI-assissted-refactor-workflow/

Create this repo-local Codex skill:
.agents/skills/accel-sim-refactor/SKILL.md

Skill name:
accel-sim-refactor

Overall goal:
Help refactor Accel-Sim safely while preserving the original simulation behavior. The main purpose is to improve readability, maintainability, modularity, and local reasoning. The skill should prefer small, reviewable, behavior-preserving changes. Necessary comments, documentation, and assertions may be added when they clarify existing assumptions or make hidden invariants explicit, but they must not change simulator semantics unless the user explicitly approves.

Important context:
The Brooks reports are preliminary audits of large and complex Accel-Sim source files. They identify major maintainability and architecture issues, but they are not an exhaustive list of all possible refactor opportunities. Large files may still contain many smaller local problems that were not listed in the reports. Therefore, the skill should use Brooks findings as a starting risk map and knowledge base, not as the complete set of allowed issues.

The skill must teach Codex how to:
1. use Brooks reports as prior knowledge,
2. inspect the current source code before proposing changes,
3. find additional local refactor opportunities when working on a file,
4. classify each possible change by risk,
5. avoid behavior-changing simulator modifications,
6. produce a clear refactor plan before editing,
7. validate behavior after editing.

The skill must include these sections:

1. When to use this skill
- Use when modifying or reviewing Accel-Sim / GPGPU-Sim C++ code for readability or maintainability.
- Use when working on trace-driven simulation, shader pipeline, GPU simulation control, option/config parsing, statistics code, cache/memory-related code, or simulator framework code.
- Use when the user asks for behavior-preserving refactor, code cleanup, helper extraction, documentation, assertion insertion, or maintainability analysis.
- Do not use for changing simulator modeling assumptions, adding new architecture features, changing performance model semantics, or changing benchmark methodology unless the user explicitly asks.

2. Project-specific goal
- Preserve simulation behavior first.
- Improve readability and maintainability second.
- Prefer small patches.
- Prefer local helper extraction, clearer naming, comments for non-obvious invariants, and assertions for existing assumptions.
- Never optimize host runtime or simulated IPC unless the user explicitly asks.
- Never claim performance improvement unless measured under identical environment, trace, config, and build settings.

3. How to use Brooks reports
- Before touching a file, check whether there is a corresponding Brooks report under AI-assissted-refactor-workflow/brooks-reports/.
- Treat Brooks findings as risk hints and known issue patterns.
- Do not assume Brooks reports are complete.
- If a new issue is found in the source but not in Brooks reports, it can still be considered, but it must be classified and validated.
- When proposing a refactor, mention whether it addresses:
  a. an existing Brooks finding,
  b. a newly discovered local issue,
  c. a documentation/assertion gap,
  d. a validation gap.
- Use Brooks reports especially to identify high-risk areas and do-not-touch rules.

4. Scope
The skill should cover:
- gpu-simulator/
- gpu-simulator/trace-driven/
- gpu-simulator/trace-parser/
- gpu-simulator/gpgpu-sim/
- option/config parsing code
- statistics/reporting code
- initialization and simulation control code
- helper utilities and scripts only when relevant

The skill should normally ignore:
- hw_run/
- checkpoint_files/
- example_trace/
- sim_run_*/
- generated output files
- benchmark trace data
- logs
- compiled artifacts
unless the user explicitly asks to inspect them.

5. Good first refactor targets
Define low-risk refactor patterns, including:
- extracting small helper functions from long functions without changing control flow
- consolidating duplicated string/path/config parsing logic
- isolating formatting/reporting logic from computation when output remains identical
- replacing repeated magic constants with named constants only when semantics are obvious
- adding comments that document existing behavior, ownership, initialization order, or invariants
- adding assertions only for assumptions that are already required by existing code
- improving local variable names when scope is small and meaning is clear
- splitting mechanical setup code from orchestration code while preserving order
- wrapping repeated parsing logic without changing accepted input behavior

The skill must emphasize that low-risk means behavior-preserving and easy to validate.

6. Medium-risk targets
Define medium-risk patterns that may be useful but require careful planning and validation:
- splitting very large functions such as trace instruction decoding
- extracting opcode, memory, power, latency, or cache classification helpers
- reorganizing trace parser logic
- separating statistics collection from statistics printing
- cleaning simulator initialization code
- reducing friend access or introducing narrow context objects
- replacing parallel scalar fields with structured data
- improving config validation when malformed inputs are involved

For medium-risk changes:
- Codex must propose a plan first.
- Codex must not edit immediately unless the user approves.
- Codex must explain what outputs must remain unchanged.
- Codex must recommend specific before/after comparisons.

7. High-risk areas to avoid
The skill must explicitly warn against casual changes to:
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

The skill should say:
If a requested change touches these areas, stop and produce a risk analysis and validation plan before editing.

8. Required workflow before editing
Before modifying source code, Codex must:
- identify the file/module being changed
- check relevant Brooks report if available
- inspect relevant call sites and class relationships
- summarize current responsibility of the code
- identify whether the requested change is low, medium, or high risk
- state whether it is behavior-preserving
- describe expected unchanged behavior
- produce a small patch plan
- ask for confirmation if the change is medium or high risk, broad, or touches simulator semantics

9. Required workflow while editing
When editing:
- make the smallest useful patch
- avoid unrelated formatting
- avoid mixing renaming, helper extraction, logic change, and style cleanup in one patch
- preserve public APIs unless explicitly approved
- preserve initialization order unless explicitly justified
- preserve existing output names and formats
- preserve config option names
- do not remove assertions unless replacing them with equivalent or better validation
- do not change benchmark scripts unless requested
- do not change simulator semantics to make the code look cleaner

10. Required validation after editing
After each refactor, Codex must propose or run validation appropriate to the risk level.

Minimum validation:
- build check
- run a small trace-driven benchmark if available
- compare before/after simulator completion
- compare kernel count
- compare total simulated instructions
- compare total cycles
- compare total IPC
- compare selected important stats
- confirm no new warnings/errors

For trace-driven decoder changes:
- compare representative memory, atomic, barrier, tensor/specialized-unit, FP16, and normal ALU traces if available
- verify preserved op, sp_op, memory_op, cache_op, space, latency, initiation interval, active mask, and special flags

For ownership/lifetime changes:
- recommend ASan/LSan if available
- check leaks, use-after-free, double free
- test scheduler stalls and dual-issue/decode scenarios if relevant

For config parsing changes:
- test valid config strings
- test defaults
- test malformed strings only if behavior intentionally changes
- preserve option names and compatibility

For stats/reporting changes:
- compare output labels and values
- ensure report format stays compatible with existing scripts

The skill must distinguish:
- host wall-clock runtime
- simulated cycles
- simulated IPC
- functional completion
and must not confuse host runtime changes with simulated performance changes.

11. Output format for every refactor proposal
Every proposal must include:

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

If the user asks Codex to edit directly, still include a short version of this before making changes unless the edit is very small and low-risk.

12. Output format after editing
After editing, Codex must report:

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

13. File-specific rules

Trace-driven code:
- Treat trace instruction decoding as high-value but high-risk.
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
- Good candidate for early refactor.
- Preserve option names and existing config compatibility.
- If adding validation changes behavior for malformed inputs, explicitly call this out as a behavior change.

Stats/reporting:
- Preserve stat names and output format unless the user asks otherwise.
- Separate formatting only if before/after output is identical.
- Be careful not to change when stats are sampled or accumulated.

Memory/cache/DRAM:
- Treat as high-risk simulator semantics.
- Avoid logic changes.
- Prefer comments, small helper extraction, and no-op readability cleanup only with strong validation.
- Do not change cache policy, memory space classification, DRAM timing, or interconnect behavior casually.

14. Handling additional issues not in Brooks reports
The skill must say:
Brooks reports are not exhaustive. When Codex finds additional local issues, it should:
- record them in the proposal,
- classify risk,
- explain why they are safe or unsafe to address,
- avoid expanding the patch scope without user approval,
- optionally suggest adding them to the Brooks finding index later.

15. Deliverable
Create the skill file:
.agents/skills/accel-sim-refactor/SKILL.md

If useful, also create supporting reference files under:
.agents/skills/accel-sim-refactor/references/

Suggested references:
- risk-map.md
- validation-checklist.md
- brooks-report-usage.md

But if the skill can be self-contained, create only SKILL.md.

Important:
Do not modify Accel-Sim source code.
Do not run broad refactors.
Do not edit Brooks reports except if creating references requires summarizing them.
Only create the Accel-Sim refactor skill and any necessary skill reference files.





-----------------------------------------------------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------------------------------------------------
-----------------------------------------------------------------------------------------------------------------------------------





Use Skill Creator to update the existing repo-local skill:

.agents/skills/accel-sim-refactor/SKILL.md

Goal:
Improve the skill so it is safer and more practical for behavior-preserving Accel-Sim refactoring.

Please inspect the existing skill first. Update it rather than replacing it blindly.

Add or strengthen these policies:

1. Validation commands
- The skill should include a validation section.
- It should not hard-code a single universal command.
- It should tell Codex to discover reliable build/run commands from:
  - run_simulator_command.txt
  - short-tests.sh
  - README.md
  - AI-assissted-refactor-workflow/
  - existing validation notes
- If reliable commands are known, include them as examples.
- If paths/configs are uncertain, Codex should ask the user or produce a validation plan instead of guessing.
- It must distinguish build validation, small trace validation, and full benchmark validation.

2. Git safety policy
- Before editing, inspect git status when possible.
- Do not overwrite unrelated user changes.
- After editing, summarize git diff.
- Do not git add, git commit, or git push unless the user explicitly asks.
- Never automatically git push after a refactor patch.
- If asked to push, confirm branch and remote first.

3. Behavior-preserving definition
Define behavior-preserving for Accel-Sim as:
- same completion status
- same kernel count
- same simulated instruction count
- same simulated cycles/IPC when relevant
- same stat names and output format
- same config option names and valid config behavior
- same kernel launch ordering
- same trace parser behavior
- same simulator semantics

Also explicitly distinguish:
- host wall-clock runtime
- simulated cycles
- simulated IPC
- functional correctness

4. Patch scope policy
- One patch should address one refactor goal.
- Do not mix helper extraction, renaming, formatting, assertion changes, and logic cleanup unless explicitly approved.
- Avoid broad formatting and clang-format on large legacy files unless requested.

5. Assertion policy
- Add assertions only for invariants the current code already relies on.
- Do not add assertions that reject previously valid behavior unless explicitly approved.
- For config/trace input validation, clearly mark whether stricter validation is behavior-changing.

6. Comment policy
- Add comments only for non-obvious simulator contracts:
  ownership/lifetime, initialization order, trace assumptions, opcode/category assumptions, stats timing, and config compatibility.
- Do not add comments that simply repeat obvious code.

7. Brooks report usage policy
- Before refactoring a file, check brooks_findings_index.md and corresponding per-file report if available.
- Treat Brooks reports as prior knowledge, not exhaustive truth.
- Mention whether a patch addresses a Brooks finding or a newly discovered local issue.
- Do not edit Brooks reports by default; only suggest updates unless the user asks.

8. Validation honesty
- If only build passes, say only build was validated.
- If small trace was not run, say behavior equivalence is not fully validated.
- If stats differ, stop and analyze before continuing.
- Do not claim performance improvement unless measured under identical environment, trace, config, and build.

9. Optional references
If the skill is becoming too long, create or update:
.agents/skills/accel-sim-refactor/references/validation-commands.md
.agents/skills/accel-sim-refactor/references/git-policy.md
.agents/skills/accel-sim-refactor/references/assertion-comment-policy.md

Do not modify Accel-Sim source code.
Only update the skill and optional skill reference files.