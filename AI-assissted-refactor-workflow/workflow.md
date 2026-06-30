# Accel-Sim Refactor Full Workflow

## Goal

Run a three-stage Accel-Sim source refactor workflow using the `accel-sim-refactor` skill.

The goal is to improve readability, maintainability, and local reasoning while preserving original simulation behavior. Round 1 must perform a low-risk refactor sweep across all Accel-Sim-related source files in scope, Round 2 must perform a controlled medium-risk sweep across the same source inventory, and Round 3 performs an integrated final cleanup/refactor across the workflow scope plus final validation.

This workflow must not be executed as one huge uncontrolled refactor. It must be executed round by round, with validation gates between rounds. Within each round, use a source inventory and per-file action plan so every relevant file is considered, but each individual edit remains local, behavior-preserving, and reviewable.

## Working Directory

`/accel-sim/accel-sim-framework`

## Required Inputs

Read these before making source changes:

- `.agents/skills/accel-sim-refactor/SKILL.md`
- `.agents/skills/accel-sim-refactor/references/`
- `AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md`
- `AI-assissted-refactor-workflow/brooks-reports/per-file/`
- `AI-assissted-refactor-workflow/baseline/run_baseline.sh`
- `AI-assissted-refactor-workflow/baseline/results/`

## Source Inventory Scope

The workflow source inventory must include Accel-Sim-related source files under:

- `gpu-simulator/accel-sim.cc`
- `gpu-simulator/accel-sim.h`
- `gpu-simulator/main.cc`
- `gpu-simulator/python_wrapper/`
- `gpu-simulator/trace-driven/`
- `gpu-simulator/trace-parser/`
- `gpu-simulator/gpgpu-sim/src/`
- `gpu-simulator/gpgpu-sim/src/gpgpu-sim/`

Include C/C++/CUDA/header/build source files that affect simulator behavior, configuration, reporting, parsing, initialization, or simulator-facing helper logic. Exclude benchmark traces, generated validation results, logs, compiled artifacts, and benchmark-launch scripts unless a round explicitly plans a workflow-script-only change.

If a source tree is ignored by Git, such as `gpu-simulator/gpgpu-sim/` in some checkouts, Git status/diff is not enough. Use source audit manifests with path, size, and checksum before and after each round, and report exactly which files changed.

## Validation Output Directories

Use these directories:

- Baseline: `AI-assissted-refactor-workflow/baseline/results/`
- Round 1: `AI-assissted-refactor-workflow/round1_results/`
- Round 2: `AI-assissted-refactor-workflow/round2_results/`
- Round 3: `AI-assissted-refactor-workflow/round3_results/`

Never overwrite baseline results.

## Execution Order

1. Run `rounds/round0-preflight.md`
2. If Round 0 passes, run `rounds/round1-low-risk.md` as a scope-wide low-risk sweep.
3. If Round 1 validation passes, run `rounds/round2-medium-risk.md` as a scope-wide controlled medium-risk sweep.
4. If Round 2 validation passes, run `rounds/round3-global-validation.md` for the integrated final scope-wide refactor and validation pass.
5. Create final summary report.

## Hard Stop Conditions

Stop immediately if any of the following happens:

- Git status shows unrelated modified source files and the user has not approved touching them.
- Build fails.
- Validation output differs in key simulator stats.
- Kernel count changes.
- `gpu_sim_insn` changes.
- `gpu_sim_cycle` changes unexpectedly.
- `gpu_ipc` changes unexpectedly.
- `gpu_tot_sim_cycle` changes unexpectedly.
- New warnings, errors, or assertions appear.
- A proposed refactor requires changing simulator semantics.
- The workflow would require changing scheduler, cache, memory, DRAM, warp execution, SIMT stack, or trace instruction ownership behavior.
- A source audit manifest shows unplanned changes in ignored or untracked source files.
- A round plan omits an in-scope source file without a skip reason.

If stopped, create a report explaining:
- which round stopped,
- what changed,
- what validation failed,
- suspected cause,
- recommended rollback or next investigation step.

## Git Policy

- Run `git status --short` before editing.
- When in-scope source files are ignored/untracked, create pre-edit and post-edit source audit manifests and compare them.
- Do not overwrite unrelated user changes.
- Do not run broad formatting.
- Do not `git add`.
- Do not `git commit`.
- Do not `git push`.
- Show `git diff --stat` after each round.
- Show source audit manifest changes for ignored/untracked files after each round.
- Save summaries to markdown reports.

## Behavior-Preserving Definition

A refactor is behavior-preserving only if it keeps:

- same successful completion status,
- same kernel count,
- same `gpu_sim_insn`,
- same `gpu_sim_cycle`,
- same `gpu_ipc`,
- same `gpu_tot_sim_cycle`,
- same important L1/L2/DRAM stats where available,
- same stat names and output format,
- same command-line/config option names,
- same kernel launch ordering,
- same trace parser behavior,
- no new warnings/errors/assertions.

Do not confuse host wall-clock runtime with simulated GPU performance.

## Final Deliverables

Create or update:

- `AI-assissted-refactor-workflow/refactor_round_plan.md`
- `AI-assissted-refactor-workflow/source_inventory.md`
- `AI-assissted-refactor-workflow/source_audit_manifest_round0.txt`
- `AI-assissted-refactor-workflow/source_audit_manifest_round1_before.txt`
- `AI-assissted-refactor-workflow/source_audit_manifest_round1_after.txt`
- `AI-assissted-refactor-workflow/source_audit_manifest_round2_before.txt`
- `AI-assissted-refactor-workflow/source_audit_manifest_round2_after.txt`
- `AI-assissted-refactor-workflow/source_audit_manifest_round3_before.txt`
- `AI-assissted-refactor-workflow/source_audit_manifest_round3_after.txt`
- `AI-assissted-refactor-workflow/round1_plan.md`
- `AI-assissted-refactor-workflow/round2_plan.md`
- `AI-assissted-refactor-workflow/round1_validation_report.md`
- `AI-assissted-refactor-workflow/round2_validation_report.md`
- `AI-assissted-refactor-workflow/round3_plan.md`
- `AI-assissted-refactor-workflow/round3_validation_report.md`
- `AI-assissted-refactor-workflow/final_refactor_validation_report.md`
