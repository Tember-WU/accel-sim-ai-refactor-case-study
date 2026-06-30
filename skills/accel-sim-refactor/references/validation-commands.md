# Accel-Sim Validation Commands

This file documents the validation commands used by the `accel-sim-refactor` skill.

The goal of validation is to confirm that behavior-preserving refactors do not change Accel-Sim simulation behavior.

Do not confuse:

- host wall-clock runtime,
- simulated cycles,
- simulated IPC,
- functional completion.

For behavior-preserving refactors, the important comparisons are simulator outputs and key statistics, not host runtime.

---

## Working Directory

Run validation commands from:

```bash
/accel-sim/accel-sim-framework
```

Before running validation, confirm:

```bash
pwd
```

Expected output:

```text
/accel-sim/accel-sim-framework
```

---

## Build Command

Use this build command when executable C++ source code changes:

```bash
source ./gpu-simulator/setup_environment.sh
make -j -C ./gpu-simulator/
```

Before running it, verify the setup script exists:

```bash
ls -la ./gpu-simulator/setup_environment.sh
```

If only comments or markdown workflow files changed, a build may not be required. In that case, confirm with `git diff` that no executable code changed.

---

## Baseline Script

The baseline script is:

```bash
AI-assissted-refactor-workflow/baseline/run_baseline.sh
```

Baseline results are stored in:

```text
AI-assissted-refactor-workflow/baseline/results/
```

The baseline script is for baseline generation and historical reference.

Do **not** use the baseline script directly for Round 1/2/3 validation if it writes to a hard-coded `results/` directory. It may overwrite existing results depending on the current working directory.

---

## Round Validation Wrapper

Use this wrapper for Round 1/2/3 validation. Invoke it with `bash` so validation does not depend on the executable bit:

```bash
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh <output-dir>
```

Examples:

```bash
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/round1_results
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/round2_results
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/round3_results
```

The wrapper must:

- source `gpu-simulator/setup_environment.sh release` before running `accel-sim.out`,
- temporarily disable `set -u` while sourcing the setup script if the wrapper uses `set -euo pipefail`,
- use the same Accel-Sim binary as the baseline,
- use the same GPGPU-Sim config as the baseline,
- use the same trace config as the baseline,
- run the same benchmark trace list as the baseline,
- produce the same output filenames as the baseline,
- refuse to write into `AI-assissted-refactor-workflow/baseline/results/`,
- refuse to overwrite a non-empty output directory,
- create the output directory if it does not exist.

### Shader.cc Focused Validation Outputs

For focused `shader.cc` refactoring, do not reuse Round 1/2/3 output directories unless the user explicitly asks. Use a shader-specific validation directory, for example:

```bash
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/shader_cc_results_batch1
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/shader_cc_results_final
```

The output directory must be new or empty according to the wrapper's overwrite policy. If a directory already contains results, choose a new batch directory or ask the user before overwriting.

For aggressive multi-batch work, run build validation after each executable batch. Run simulation validation:

- after any batch touching `shader_core_ctx::cycle`, fetch, issue, execute, scheduler, operand collector, `ldst_unit`, scoreboard-adjacent logic, or stats timing-adjacent code;
- at the final batch even if intermediate batches passed.

---

## Expected Validation Outputs

Each validation round should produce:

```text
nn.txt
bfs65536.txt
hotspot1024.txt
backprop.txt
pathfinder.txt
```

under the round-specific output directory.

For example:

```text
AI-assissted-refactor-workflow/round1_results/nn.txt
AI-assissted-refactor-workflow/round1_results/bfs65536.txt
AI-assissted-refactor-workflow/round1_results/hotspot1024.txt
AI-assissted-refactor-workflow/round1_results/backprop.txt
AI-assissted-refactor-workflow/round1_results/pathfinder.txt
```

---

## Result Comparison

Compare each round's results against:

```text
AI-assissted-refactor-workflow/baseline/results/
```

Primary comparisons:

```bash
diff -ru AI-assissted-refactor-workflow/baseline/results AI-assissted-refactor-workflow/round1_results || true
diff -ru AI-assissted-refactor-workflow/baseline/results AI-assissted-refactor-workflow/round2_results || true
diff -ru AI-assissted-refactor-workflow/baseline/results AI-assissted-refactor-workflow/round3_results || true
```

Exact text diffs may include non-semantic metadata such as build timestamp, output path, or run directory. These should be reported separately.

Do not ignore stat differences.

---

## Key Statistics to Compare

Extract and compare the following statistics where available:

```text
gpu_sim_insn
gpu_sim_cycle
gpu_ipc
gpu_tot_sim_cycle
gpu_tot_issued_cta
```

Useful grep commands:

```bash
grep -E "gpu_sim_insn|gpu_sim_cycle|gpu_ipc|gpu_tot_sim_cycle|gpu_tot_issued_cta" AI-assissted-refactor-workflow/baseline/results/*.txt || true
grep -E "gpu_sim_insn|gpu_sim_cycle|gpu_ipc|gpu_tot_sim_cycle|gpu_tot_issued_cta" AI-assissted-refactor-workflow/round1_results/*.txt || true
grep -E "gpu_sim_insn|gpu_sim_cycle|gpu_ipc|gpu_tot_sim_cycle|gpu_tot_issued_cta" AI-assissted-refactor-workflow/round2_results/*.txt || true
grep -E "gpu_sim_insn|gpu_sim_cycle|gpu_ipc|gpu_tot_sim_cycle|gpu_tot_issued_cta" AI-assissted-refactor-workflow/round3_results/*.txt || true
```

Also compare selected L1/L2/DRAM stats if they are present in the output files.

---

## Warning/Error Checks

Check for warnings, errors, assertions, crashes, and abnormal termination.

Example:

```bash
grep -Ei "error|warning|assert|segmentation|fault|abort|failed|timeout" AI-assissted-refactor-workflow/baseline/results/*.txt || true
grep -Ei "error|warning|assert|segmentation|fault|abort|failed|timeout" AI-assissted-refactor-workflow/round1_results/*.txt || true
grep -Ei "error|warning|assert|segmentation|fault|abort|failed|timeout" AI-assissted-refactor-workflow/round2_results/*.txt || true
grep -Ei "error|warning|assert|segmentation|fault|abort|failed|timeout" AI-assissted-refactor-workflow/round3_results/*.txt || true
```

New warnings/errors/assertions after refactor are a validation failure unless clearly proven unrelated and non-semantic.

---

## Git Checks Before and After Validation

Before validation:

```bash
git status --short
git diff --stat
git diff --check
```

For full workflow rounds that include ignored or untracked in-scope source files, also create and compare the round's source audit manifests before and after editing. Git diff alone is not sufficient for ignored source trees.

After validation:

```bash
git status --short
```

Do not run:

```bash
git add
git commit
git push
git clean
git reset
git restore
git checkout -- <file>
rm
rm -r
rm -rf
find ... -delete
```

unless the user explicitly asks.

---

## Behavior-Preserving Pass Criteria

A validation round passes only if:

- validation command completes successfully,
- all expected output files are generated,
- completion status matches baseline,
- kernel count matches baseline where available,
- `gpu_sim_insn` matches baseline,
- `gpu_sim_cycle` matches baseline,
- `gpu_ipc` matches baseline,
- `gpu_tot_sim_cycle` matches baseline,
- important selected L1/L2/DRAM stats match baseline where available,
- stat names and output format remain compatible,
- no new warnings/errors/assertions appear.

If key stats differ, stop and analyze before continuing to the next round.

---

## Notes for Comments-Only Patches

For standalone comments-only patches outside the full three-round source refactor workflow:

- build validation is optional,
- simulation validation is optional,
- semantic equivalence can be checked by confirming the diff contains no executable code changes.

Inside the full workflow, Round 1, Round 2, and Round 3 are expected to include executable source refactors, so build and simulation validation are required for those rounds.

Use:

```bash
git diff -- <changed-files>
git diff --check
```

The report should explicitly state that no executable code changed.

---

## Notes for Executable Code Patches

For executable source changes:

1. run build validation,
2. run round validation using `run_validation_round.sh`,
3. compare results against baseline,
4. create the required round validation report.

Do not claim behavior equivalence if only build validation was performed.
