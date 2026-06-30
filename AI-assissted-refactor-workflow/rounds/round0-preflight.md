# Round 0: Preflight and Baseline Confirmation

## Purpose

Round 0 is the safety and setup stage for the full Accel-Sim refactor workflow.

Do **not** modify Accel-Sim source code in this round.

The goal is to confirm:

1. the repository state is safe for automated refactoring,
2. the baseline validation script exists and is understood,
3. baseline results already exist and will not be overwritten,
4. round-specific validation output directories can be created safely,
5. the workflow has enough information to compare future refactor results against the baseline.
6. the source inventory and audit strategy can cover all Accel-Sim-related files, including ignored source trees.

Round 0 must complete successfully before Round 1 is allowed to begin.

---

## Working Directory

The expected working directory is:

```text
/accel-sim/accel-sim-framework
```

Before doing anything else, confirm the current directory:

```bash
pwd
```

If the current directory is not `/accel-sim/accel-sim-framework`, stop and report the mismatch.

---

## Required Inputs

The following files or directories are expected to exist:

```text
.agents/skills/accel-sim-refactor/SKILL.md
.agents/skills/accel-sim-refactor/references/

AI-assissted-refactor-workflow/baseline/run_baseline.sh
AI-assissted-refactor-workflow/baseline/results/

AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md
AI-assissted-refactor-workflow/brooks-reports/per-file/
```

Check their existence before proceeding.

Use commands such as:

```bash
ls -la .agents/skills/accel-sim-refactor/SKILL.md
ls -la .agents/skills/accel-sim-refactor/references/
ls -la AI-assissted-refactor-workflow/baseline/run_baseline.sh
ls -la AI-assissted-refactor-workflow/baseline/results/
ls -la AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md
ls -la AI-assissted-refactor-workflow/brooks-reports/per-file/
```

If any required input is missing, stop and create a preflight failure report.

---

## Git Safety Check

Run:

```bash
git status --short
```

Classify the output into:

1. existing modified source files,
2. untracked workflow/skill/report files,
3. generated result/output files,
4. unrelated user changes.

### Important Rules

- Do not overwrite unrelated user changes.
- Do not edit source code in Round 0.
- Do not run `git add`.
- Do not run `git commit`.
- Do not run `git push`.
- Do not run broad formatting tools.
- Do not delete files.
- Do not reset or checkout files unless explicitly approved by the user.

If there are modified source files unrelated to the workflow, stop and report them.

Untracked files under these directories are expected and may be acceptable:

```text
.agents/
AI-assissted-refactor-workflow/
```

But still list them in the Round 0 report.

If the workflow scope includes source files that are ignored by Git, Git status is not sufficient. Round 0 must identify those ignored source trees and select a source audit manifest strategy for later rounds.

---

## Source Inventory and Audit Strategy

Create a source inventory for the full workflow scope. Include Accel-Sim-related source files under:

```text
gpu-simulator/accel-sim.cc
gpu-simulator/accel-sim.h
gpu-simulator/main.cc
gpu-simulator/python_wrapper/
gpu-simulator/trace-driven/
gpu-simulator/trace-parser/
gpu-simulator/gpgpu-sim/src/
gpu-simulator/gpgpu-sim/src/gpgpu-sim/
```

Use source extensions such as:

```text
*.c
*.cc
*.cpp
*.h
*.hpp
*.cu
*.cuh
*.mk
```

Do not include validation outputs, benchmark traces, compiled artifacts, logs, generated files, or result files.

For every inventory file, record:

- path,
- whether Git tracks it,
- whether Git ignores it,
- whether a Brooks per-file report exists or which module report applies,
- initial file size,
- initial checksum.

Round 0 must create or update:

```text
AI-assissted-refactor-workflow/source_inventory.md
AI-assissted-refactor-workflow/source_audit_manifest_round0.txt
```

For later rounds, use:

```text
AI-assissted-refactor-workflow/source_audit_manifest_round1_before.txt
AI-assissted-refactor-workflow/source_audit_manifest_round1_after.txt
AI-assissted-refactor-workflow/source_audit_manifest_round2_before.txt
AI-assissted-refactor-workflow/source_audit_manifest_round2_after.txt
AI-assissted-refactor-workflow/source_audit_manifest_round3_before.txt
AI-assissted-refactor-workflow/source_audit_manifest_round3_after.txt
```

If source inventory creation is ambiguous or cannot account for ignored source files, stop and report a preflight failure.

---

## Baseline Script Inspection

Inspect this file:

```text
AI-assissted-refactor-workflow/baseline/run_baseline.sh
```

Do not modify it during Round 0 unless explicitly requested.

Summarize the following information from the script:

- Accel-Sim binary path
- GPGPU-Sim config path
- trace config path
- output directory used by the script
- trace benchmark paths
- output filenames
- whether the script uses a hard-coded output directory
- whether the script may overwrite existing results

Expected fields may include:

```text
ACCEL_SIM
GPGPUSIM_CONFIG
TRACE_CONFIG
OUTDIR
run_trace
```

If `OUTDIR` is hard-coded, note this clearly.

---

## Baseline Results Confirmation

Confirm that baseline results exist under:

```text
AI-assissted-refactor-workflow/baseline/results/
```

List the baseline result files.

Use:

```bash
find AI-assissted-refactor-workflow/baseline/results -maxdepth 1 -type f -print
```

If no baseline results exist, stop and report that Round 0 cannot pass.

Do not overwrite baseline results.

---

## Baseline Output Summary

For each baseline output file, collect basic metadata:

```bash
wc -l <file>
du -h <file>
```

Also inspect whether the output contains key simulator statistics.

Search for common Accel-Sim/GPGPU-Sim statistics such as:

```text
gpu_sim_insn
gpu_sim_cycle
gpu_ipc
gpu_tot_sim_cycle
gpu_tot_issued_cta
L1
L2
dram
```

Use commands such as:

```bash
grep -E "gpu_sim_insn|gpu_sim_cycle|gpu_ipc|gpu_tot_sim_cycle|gpu_tot_issued_cta" AI-assissted-refactor-workflow/baseline/results/*.txt || true
```

Do not assume every output file has every statistic. Report what is available.

---

## Round Output Directory Policy

The following round-specific output directories must be used later:

```text
AI-assissted-refactor-workflow/round1_results/
AI-assissted-refactor-workflow/round2_results/
AI-assissted-refactor-workflow/round3_results/
```

Round 0 may create these directories if they do not exist:

```bash
mkdir -p AI-assissted-refactor-workflow/round1_results
mkdir -p AI-assissted-refactor-workflow/round2_results
mkdir -p AI-assissted-refactor-workflow/round3_results
```

However, Round 0 must not populate them with simulation results.

If any of these directories already contain files, report this clearly. Do not delete or overwrite existing files without user approval.

---

## Validation Runner Strategy

The baseline script may be hard-coded to write to:

```text
results/
```

If so, do not reuse it in a way that overwrites baseline results.

Round 0 should determine a safe strategy for later validation rounds.

Acceptable strategies:

### Strategy A: Wrapper Script

Create or recommend a separate wrapper script:

```text
AI-assissted-refactor-workflow/run_validation_round.sh
```

This wrapper should:

- accept one argument: output directory,
- use the same Accel-Sim binary, config files, trace paths, and output filenames as the baseline script,
- write results to the requested output directory,
- never overwrite `AI-assissted-refactor-workflow/baseline/results/` unless explicitly requested.

### Strategy B: Copied Round-Specific Script

Create or recommend copied scripts such as:

```text
AI-assissted-refactor-workflow/run_round1_validation.sh
AI-assissted-refactor-workflow/run_round2_validation.sh
AI-assissted-refactor-workflow/run_round3_validation.sh
```

Each script must write to its corresponding round directory.

### Strategy C: Manual Command Plan

If script modification is risky or ambiguous, create a documented command plan instead of editing scripts.

---

## Source Code Modification Policy

Round 0 must not modify files under:

```text
gpu-simulator/
util/
```

Round 0 may create or update workflow documentation files under:

```text
AI-assissted-refactor-workflow/
```

Round 0 may create helper workflow scripts under:

```text
AI-assissted-refactor-workflow/
```

only if needed for safe round-specific validation.

If creating such a helper script, the script must not change simulator behavior or source code.

---

## Brooks Report Availability Check

Confirm that Brooks reports are available:

```bash
ls -la AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md
find AI-assissted-refactor-workflow/brooks-reports/per-file -maxdepth 1 -type f -name "*.md" -print
```

Summarize:

- number of per-file reports,
- key modules covered,
- whether reports exist for high-risk files such as trace-driven, shader, gpu-sim, option_parser, trace-parser, cache/memory/DRAM modules if available.

Do not re-run Brooks Review in Round 0 unless explicitly requested.

---

## Preflight Report

Create or update:

```text
AI-assissted-refactor-workflow/refactor_round_plan.md
```

The report must include:

```markdown
# Accel-Sim Refactor Round Plan

## Round 0 Preflight Summary

### Working Directory
- ...

### Git Status Summary
- ...

### Baseline Script
- path:
- Accel-Sim binary:
- GPGPU-Sim config:
- trace config:
- output directory:
- benchmarks:
- output files:

### Baseline Results
- baseline directory:
- files found:
- key stats available:

### Validation Output Strategy
- selected strategy:
- how Round 1 results will be saved:
- how Round 2 results will be saved:
- how Round 3 results will be saved:
- how baseline overwrite will be avoided:

### Source Inventory and Audit
- inventory path:
- manifest path:
- in-scope source file count:
- tracked source file count:
- ignored source file count:
- untracked non-ignored source file count:
- ignored source trees:
- audit strategy for ignored source:

### Brooks Report Availability
- index file:
- number of per-file reports:
- key covered modules:

### Planned Round 1 Scope
- planned coverage: every in-scope source file must be refactored with low-risk behavior-preserving changes, or documented with a skip reason.
- allowed low-risk refactor types:
- excluded high-risk areas:

### Planned Round 2 Scope
- planned coverage: every in-scope source file must be considered for controlled medium-risk refactoring, or documented with a skip reason.
- allowed medium-risk refactor types:
- excluded high-risk areas:

### Planned Round 3 Scope
- integrated final source cleanup/refactor across the workflow scope:
- final validation and reporting:

### Preflight Result
- PASS or FAIL

### Blocking Issues
- list any issues that must be fixed before Round 1
```

---

## Pass Criteria

Round 0 passes only if all of the following are true:

- Current working directory is correct.
- Git status has no unapproved unrelated modified source files.
- Baseline script exists.
- Baseline results exist.
- Baseline result files are listed.
- The validation output strategy prevents overwriting baseline results.
- Brooks reports exist.
- Source inventory and audit manifest exist.
- Ignored or untracked in-scope source files have an audit strategy.
- `refactor_round_plan.md` is created or updated.
- No Accel-Sim source code is modified.

---

## Stop Conditions

Stop immediately and do not proceed to Round 1 if:

- the working directory is wrong,
- the baseline script is missing,
- baseline results are missing,
- the validation script would overwrite baseline results,
- there are unrelated modified source files,
- required Brooks reports are missing,
- source inventory or ignored-source audit is ambiguous,
- command paths are ambiguous,
- Round 0 would require modifying Accel-Sim source code.

If stopped, create or update:

```text
AI-assissted-refactor-workflow/refactor_round_plan.md
```

with:

```markdown
## Preflight Result
FAIL

## Blocking Issues
- ...

## Recommended User Action
- ...
```

---

## Output Required at End of Round 0

At the end of Round 0, report:

1. whether preflight passed,
2. whether source code was untouched,
3. baseline script summary,
4. baseline result files found,
5. validation output strategy,
6. whether Round 1 is allowed to begin.

Do not proceed to Round 1 unless Round 0 passes.
