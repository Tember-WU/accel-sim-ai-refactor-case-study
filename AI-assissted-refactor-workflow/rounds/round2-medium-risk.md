# Round 2: Scope-Wide Controlled Medium-Risk Refactor Sweep

## Purpose

Round 2 is the controlled medium-risk refactor stage.

Round 2 may begin only if Round 1 reports `PASS`.

The goal is to make behavior-preserving executable source improvements across all Accel-Sim-related source files in the workflow scope. These changes should be more substantive than Round 1 but still carefully scoped, validated, and reversible. Round 2 must include genuine controlled medium-risk refactors across eligible files; do not fill Round 2 with leftover low-risk comments or documentation-only changes.

Round 2 must not become a broad architectural rewrite. If a file cannot receive a medium-risk change without touching forbidden semantics, skip it and document the safety reason.

---

## Working Directory

Expected working directory:

```text
/accel-sim/accel-sim-framework
```

Confirm:

```bash
pwd
```

Stop if the working directory is wrong.

---

## Required Inputs

Read these before planning or editing:

```text
.agents/skills/accel-sim-refactor/SKILL.md
.agents/skills/accel-sim-refactor/references/

AI-assissted-refactor-workflow/refactor_round_plan.md
AI-assissted-refactor-workflow/round1_plan.md
AI-assissted-refactor-workflow/round1_validation_report.md
AI-assissted-refactor-workflow/round1_results/

AI-assissted-refactor-workflow/baseline/results/
AI-assissted-refactor-workflow/baseline/run_baseline.sh
AI-assissted-refactor-workflow/source_inventory.md
AI-assissted-refactor-workflow/source_audit_manifest_round1_after.txt

AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md
AI-assissted-refactor-workflow/brooks-reports/per-file/
```

If Round 1 validation did not pass, stop.

---

## Git Safety Check

Before planning edits, run:

```bash
git status --short
```

Also create a pre-edit source audit manifest for all in-scope source files:

```text
AI-assissted-refactor-workflow/source_audit_manifest_round2_before.txt
```

Review whether Round 1 changes are still present and whether there are unrelated changes.

### Important Rules

- Do not overwrite user changes.
- Do not edit files outside the Round 2 plan.
- Do not run `git add`.
- Do not run `git commit`.
- Do not run `git push`.
- Do not run broad formatting.
- Do not reset or checkout files without approval.

If git status is ambiguous, stop and report.

If the source inventory is missing, omits in-scope files, or ignored/untracked source files cannot be audited by manifest, stop and report.

---

## Round 2 Allowed Changes

Round 2 may include medium-risk but controlled changes such as the following. Apply them file by file across the source inventory when safe:

1. **Large function helper extraction**
   - extracting a clearly bounded subregion into a helper,
   - preserving call order,
   - preserving control flow,
   - preserving all output fields and side effects.

2. **Config parsing helper extraction**
   - preserving option names,
   - preserving accepted valid config behavior,
   - preserving default behavior,
   - preserving malformed-input behavior unless explicitly approved.

3. **Stats helper extraction**
   - preserving stat names,
   - preserving stat values,
   - preserving output format,
   - preserving timing of stat accumulation and printing.

4. **Trace parser readability cleanup**
   - no trace-format behavior change,
   - no ownership/lifetime behavior change,
   - no kernel trace data ownership change.

5. **Narrow context/helper extraction**
   - only if ownership and lifetime remain unchanged,
   - only if call sites stay clear,
   - only if behavior can be validated.

6. **Small class/interface cleanup**
   - only if public API compatibility is preserved,
   - only if downstream call sites are inspected.

---

## Round 2 Forbidden Changes

Do not change:

- scheduler policy,
- shader pipeline semantics,
- fetch/decode/issue/execute/writeback ordering,
- cache/memory/DRAM behavior,
- interconnect behavior,
- warp execution semantics,
- SIMT stack behavior,
- active mask semantics,
- trace instruction ownership/deletion behavior,
- opcode classification semantics,
- memory/cache/barrier semantics,
- LDGSTS/LDGDEPBAR/DEPBAR handling,
- latency or initiation interval semantics,
- kernel launch semantics,
- stat timing,
- stat names,
- command-line option names,
- config option names,
- benchmark methodology.

Do not introduce RAII/smart-pointer ownership refactors in simulator pipeline code during Round 2 unless explicitly approved by the user after a separate risk analysis.

---

## Planning Phase

Create:

```text
AI-assissted-refactor-workflow/round2_plan.md
```

The plan must include a per-file action table for every source file in `AI-assissted-refactor-workflow/source_inventory.md`. A file may be skipped only with an explicit reason.

For each file entry or grouped mechanical patch, include:

```markdown
## File/Patch R2-<N>: <path or tightly related file group>

- Target files:
- Target functions/classes:
- Brooks finding addressed:
- Newly discovered local issue, if any:
- Exact target region:
- Proposed change:
- Current behavior to preserve:
- Why this is medium-risk:
- Why it is still controlled:
- Expected benefit:
- Validation required:
- Estimated patch size:
- Rollback strategy:
- Round action: refactored / supporting-comment-only / skipped-no-safe-change / skipped-high-risk / skipped-not-source
- If skipped, skip reason:
```

Prefer candidates that:

- are already identified by Brooks reports,
- are isolated enough to review,
- can be validated against baseline,
- do not touch high-risk simulator semantics,
- build on Round 1 findings or comments.

Do not artificially limit Round 2 to 1 to 3 files. The sweep should cover every in-scope source file, but each per-file patch must remain bounded and reviewable. Group files only when the change is mechanically identical and the plan explains the coupling.

---

## Patch Selection

Select the full controlled medium-risk sweep batch containing medium-risk executable refactors for eligible files.

A good Round 2 per-file patch usually contains:

- one helper extraction from a well-bounded function, or
- one config parsing cleanup, or
- one stats/reporting helper cleanup.

Avoid combining multiple modules unless the changes are mechanically identical, very small, and explicitly listed in the plan.

---

## Editing Rules

When editing:

1. Keep each per-file patch small and reviewable.
2. Touch only files listed in `round2_plan.md`.
3. Preserve all public APIs unless explicitly justified.
4. Preserve initialization order.
5. Preserve control flow.
6. Preserve default values.
7. Preserve option names.
8. Preserve output labels and formatting.
9. Preserve ownership and lifetime.
10. Do not change simulator semantics.
11. Do not reformat unrelated code.
12. Do not alter benchmark scripts as part of source refactor.
13. If a planned file turns out to be unsafe for medium-risk executable cleanup, update the plan/report with a skip reason instead of forcing a risky edit.

If a proposed edit requires changing behavior, stop and report that it is not valid for Round 2.

---

## After-Edit Checks

After editing, run:

```bash
git diff --stat
git diff --check
```

Create a post-edit source audit manifest:

```text
AI-assissted-refactor-workflow/source_audit_manifest_round2_after.txt
```

Inspect the source diff:

```bash
git diff -- <changed-files>
```

Confirm:

- intended files only,
- no broad formatting,
- no unrelated rename,
- no forbidden semantic area touched,
- all helper extraction is mechanically equivalent,
- no output names or option names changed.

For ignored/untracked source files, compare `source_audit_manifest_round2_before.txt` and `source_audit_manifest_round2_after.txt`. Confirm that every changed source file appears in `round2_plan.md`.

---

## Build Validation

Because Round 2 changes executable source code, build validation is required.

Use the documented build command from the skill references or project workflow.

If the expected command is:

```bash
source ./gpu-simulator/setup_environment.sh
make -j -C ./gpu-simulator/
```

verify paths before running.

If the build fails, stop and create `round2_validation_report.md`.

---

## Simulation Validation

Run the same benchmark set as baseline and save outputs to:

```text
AI-assissted-refactor-workflow/round2_results/
```

Do not overwrite:

```text
AI-assissted-refactor-workflow/baseline/results/
AI-assissted-refactor-workflow/round1_results/
```

If a wrapper exists, use:

```bash
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/round2_results
```

Otherwise use the safe validation strategy established in Round 0.

---

## Comparison Against Baseline and Round 1

Compare Round 2 results against:

```text
AI-assissted-refactor-workflow/baseline/results/
```

Also compare against Round 1 results if useful:

```text
AI-assissted-refactor-workflow/round1_results/
```

Compare, where available:

- completion status,
- kernel count,
- `gpu_sim_insn`,
- `gpu_sim_cycle`,
- `gpu_ipc`,
- `gpu_tot_sim_cycle`,
- `gpu_tot_issued_cta`,
- selected L1 stats,
- selected L2 stats,
- selected DRAM stats,
- warnings,
- errors,
- assertions,
- stat labels,
- output format.

If exact output differs only due to known non-semantic metadata such as build timestamp, output path, or run directory, report that separately. Do not ignore stat differences.

---

## Round 2 Validation Report

Create:

```text
AI-assissted-refactor-workflow/round2_validation_report.md
```

The report must include:

```markdown
# Round 2 Validation Report

## Round 2 Result
PASS or FAIL

## Round 1 Prerequisite
- Round 1 passed: yes/no
- Round 1 report path:

## Git Status Before Editing
- ...

## Files Changed
- ...

## Source Inventory Coverage
| File | Brooks report | Git/audit status | Round action | Result |
|---|---|---|---|---|

## Patch Summary
- ...

## Risk Classification
- ...

## Behavior Expected to Be Preserved
- ...

## Build Validation
- command:
- result:
- notes:

## Simulation Validation
- command:
- output directory:
- result:
- notes:

## Baseline vs Round 2 Comparison
| Benchmark/output | Completion | Kernel count | gpu_sim_insn | gpu_sim_cycle | gpu_ipc | gpu_tot_sim_cycle | Warnings/errors | Result |
|---|---|---|---|---|---|---|---|---|

## Round 1 vs Round 2 Notes
- ...

## Exact Diff Notes
- ...

## Source Audit Manifest Notes
- ...

## Validation Gaps
- ...

## Remaining Risks
- ...

## Decision
- Round 3 allowed: yes/no
```

---

## Pass Criteria

Round 2 passes only if:

- Round 1 previously passed,
- git diff and source audit manifests contain only intended Round 2 changes,
- every in-scope source file is listed in `round2_plan.md` with a refactor action or skip reason,
- every eligible in-scope source file receives a controlled medium-risk executable refactor unless skipped with a documented safety reason,
- build passes,
- simulation validation passes,
- key stats match baseline,
- no new warnings/errors/assertions appear,
- output format is unchanged,
- no forbidden simulator semantic area was modified,
- `round2_validation_report.md` is created,
- no git add/commit/push was performed.

---

## Stop Conditions

Stop immediately if:

- Round 1 did not pass,
- build fails,
- key stats differ from baseline,
- kernel count differs,
- output format changes unexpectedly,
- new warnings/errors/assertions appear,
- source diff touches forbidden areas,
- unrelated files were modified,
- source audit manifests show unplanned ignored/untracked source changes,
- the plan omits in-scope files without skip reasons,
- baseline or Round 1 results were overwritten.

If stopped, create `round2_validation_report.md` with:

```markdown
## Round 2 Result
FAIL

## Failure Point
- ...

## Suspected Cause
- ...

## Recommended Next Action
- rollback / inspect / rerun / ask user
```

Do not proceed to Round 3 unless Round 2 reports `PASS`.
