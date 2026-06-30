# Round 1: Scope-Wide Low-Risk Refactor Sweep

## Purpose

Round 1 is the first source-code refactor stage of the Accel-Sim workflow.

The goal is to make conservative, low-risk, behavior-preserving readability and maintainability improvements across all Accel-Sim-related source files in the workflow scope.

Round 1 must not be comments-only. Every eligible in-scope source file must receive a low-risk executable refactor, such as a tiny helper extraction, local duplication cleanup, narrow variable-scope cleanup, or obvious local constant extraction. If a file has no safe executable low-risk change, the Round 1 plan and report must document the skip reason.

Round 1 must not attempt architectural rewrites, simulator model changes, or high-risk cleanup. The goal is to prove that the refactor workflow can safely make a broad set of small local source changes and validate them against the existing baseline.

Round 1 may begin only if Round 0 reports `PASS`.

---

## Working Directory

Expected working directory:

```text
/accel-sim/accel-sim-framework
```

Confirm before starting:

```bash
pwd
```

If the working directory is not `/accel-sim/accel-sim-framework`, stop.

---

## Required Inputs

Read these before planning or editing:

```text
.agents/skills/accel-sim-refactor/SKILL.md
.agents/skills/accel-sim-refactor/references/

AI-assissted-refactor-workflow/refactor_round_plan.md
AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md
AI-assissted-refactor-workflow/brooks-reports/per-file/
AI-assissted-refactor-workflow/baseline/results/
AI-assissted-refactor-workflow/baseline/run_baseline.sh
AI-assissted-refactor-workflow/source_inventory.md
AI-assissted-refactor-workflow/source_audit_manifest_round0.txt
```

If Round 0 created a validation wrapper, also read:

```text
AI-assissted-refactor-workflow/validation/run_validation_round.sh
```

If the validation wrapper does not exist, determine a safe way to run the same baseline benchmark set into:

```text
AI-assissted-refactor-workflow/round1_results/
```

Do not overwrite baseline results.

---

## Git Safety Check

Before planning edits, run:

```bash
git status --short
```

Also create a pre-edit source audit manifest for all in-scope source files:

```text
AI-assissted-refactor-workflow/source_audit_manifest_round1_before.txt
```

Classify all changes into:

1. expected untracked workflow/skill/report files,
2. previously modified source files,
3. generated validation outputs,
4. unrelated user changes.

### Stop if:

- there are unrelated modified source files,
- the repo state is ambiguous,
- there are previous failed refactor changes,
- source files already have unreviewed modifications from another task.
- the source inventory is missing or omits in-scope Accel-Sim-related files,
- ignored/untracked source files cannot be audited by manifest.

Do not run:

```bash
git add
git commit
git push
```

Do not reset, checkout, or delete files without user approval.

---

## Round 1 Allowed Changes

Round 1 may only include low-risk behavior-preserving changes. Apply them file by file across the source inventory.

Allowed changes include:

1. **Tiny mechanical helper extraction**
   - extracting repeated code into a local helper when behavior is mechanically identical,
   - keeping call order identical,
   - keeping default values identical,
   - keeping accepted valid input behavior identical,
   - keeping output fields identical.

2. **Duplicated parsing/string/path cleanup**
   - only if the old and new behavior are exactly equivalent,
   - no stricter validation unless explicitly approved,
   - no option name changes,
   - no config compatibility changes.

3. **Local readability cleanup**
   - small variable renaming only when scope is tiny and meaning is obvious,
   - splitting tiny setup blocks,
   - adding named constants only for obvious local magic values,
   - no broad formatting.

4. **Comments/assertions with strict limits**
   - comments are allowed when they clarify hidden simulator contracts or explain the source refactor,
   - assertions are allowed only for invariants the existing code already requires,
   - do not add assertions that reject previously valid behavior.

5. **Per-file no-op-safe documentation when executable change is unsafe**
   - allowed only as a skip-supported action for files where every executable edit would touch forbidden semantics,
   - must document the specific high-risk boundary or missing characterization,
   - does not count as an executable refactor for that file unless paired with source cleanup elsewhere in that file.

---

## Round 1 Forbidden Changes

Do not change:

- simulator modeling semantics,
- shader pipeline behavior,
- fetch/decode/issue/execute/writeback ordering,
- scheduler behavior,
- warp execution semantics,
- SIMT stack behavior,
- active mask semantics,
- cache/memory/DRAM/interconnect behavior,
- trace instruction allocation/deletion ownership behavior,
- trace parser ownership of kernel trace data,
- opcode classification semantics,
- memory/cache/barrier/LDGSTS/LDGDEPBAR/DEPBAR behavior,
- latency or initiation interval semantics,
- kernel launch ordering,
- statistics timing,
- stat names,
- stat output format,
- command-line option names,
- config option names,
- benchmark methodology,
- validation scripts in a way that changes benchmark inputs.

Do not run broad formatting tools such as:

```bash
clang-format
```

unless the user explicitly asks.

---

## Planning Phase

Before editing, create:

```text
AI-assissted-refactor-workflow/round1_plan.md
```

The plan must include a per-file low-risk action table for every source file in `AI-assissted-refactor-workflow/source_inventory.md`.

For each file entry, include:

```markdown
## File R1-<N>: <path>

- Target functions/classes:
- Brooks finding addressed:
- Newly discovered local issue, if any:
- Proposed change:
- Why this is low-risk:
- Behavior that must be preserved:
- Validation required:
- Estimated patch size:
- Recommended order:
- Round action: refactored / supporting-comment-only / skipped-no-safe-change / skipped-high-risk / skipped-not-source
- If skipped, skip reason:
```

File action selection should prioritize:

1. small helper extraction in config/parsing/reporting code,
2. local cleanup in non-core simulator semantics,
3. changes that address Brooks findings marked low-risk or good first target,
4. comments that support the selected executable refactor.

At least one executable low-risk refactor is required for every eligible in-scope source file. Documentation-only work may support the sweep but is not sufficient for files where safe executable cleanup exists.

Avoid bundling unrelated modules into one conceptual patch. A scope-wide sweep may touch many files, but each file's edit must be small, local, and independently explainable.

---

## Patch Selection

After creating the Round 1 plan, select the full low-risk sweep batch.

A Round 1 batch must include low-risk executable refactors across the source inventory. It should normally include, per eligible file:

- 1 small helper extraction, or
- 1 to 3 closely related executable local cleanups, or
- 1 executable cleanup with supporting comments.

Do not choose a comments-only batch for Round 1 unless the user explicitly asks to pause source refactoring.

Do not combine:

- helper extraction,
- broad renaming,
- formatting,
- validation script changes,
- behavior changes,

in the same per-file patch unless the plan explicitly explains why they are mechanically related.

---

## Editing Rules

When editing source code:

1. Keep each per-file patch small.
2. Touch only the files listed in the Round 1 plan.
3. Preserve public APIs unless explicitly justified.
4. Preserve initialization order.
5. Preserve output format.
6. Preserve option names.
7. Preserve all existing simulator state updates.
8. Do not reorder logic unless the reordering is purely textual and provably equivalent.
9. Do not remove assertions unless replacing them with an equivalent or stronger existing-invariant check.
10. Do not edit generated results or baseline files as part of the source patch.
11. If a planned file turns out to have no safe low-risk executable edit, update the plan/report with a skip reason instead of forcing a risky edit.

---

## After-Edit Checks

After editing, run:

```bash
git diff --stat
git diff --check
```

Create a post-edit source audit manifest:

```text
AI-assissted-refactor-workflow/source_audit_manifest_round1_after.txt
```

Also inspect the actual diff for target source files:

```bash
git diff -- <changed-files>
```

Confirm whether the patch contains:

- comments only,
- helper extraction only,
- source-code behavior changes,
- formatting-only changes,
- unexpected unrelated changes.

If unexpected unrelated changes appear, stop.

For ignored/untracked source files, compare `source_audit_manifest_round1_before.txt` and `source_audit_manifest_round1_after.txt`. Confirm that every changed source file appears in `round1_plan.md`.

---

## Build Validation

Round 1 is expected to change executable source code, so run the documented build command.

Use the build command from the skill references or the existing project workflow.

If the expected build command is:

```bash
source ./gpu-simulator/setup_environment.sh
make -j -C ./gpu-simulator/
```

verify the paths exist before running.

If build fails, stop and create the Round 1 validation report with failure details.

Do not skip build merely because comments were also added; Round 1 should not be comments-only.

---

## Simulation Validation

Run the same benchmark set as the baseline and save outputs to:

```text
AI-assissted-refactor-workflow/round1_results/
```

Do not overwrite:

```text
AI-assissted-refactor-workflow/baseline/results/
```

Use the safe validation strategy determined in Round 0.

If a wrapper exists, use:

```bash
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/round1_results
```

If no wrapper exists, create a safe command plan or ask for approval before modifying scripts.

---

## Comparison Against Baseline

Compare:

```text
AI-assissted-refactor-workflow/baseline/results/
AI-assissted-refactor-workflow/round1_results/
```

Use exact text diff where useful, but also extract key simulator stats.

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

If exact text differs only due to known non-semantic metadata such as build timestamp, output path, or run directory, report that separately. Do not ignore stat differences.

---

## Round 1 Validation Report

Create:

```text
AI-assissted-refactor-workflow/round1_validation_report.md
```

The report must include:

```markdown
# Round 1 Validation Report

## Round 1 Result
PASS or FAIL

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

## Baseline vs Round 1 Comparison
| Benchmark/output | Completion | Kernel count | gpu_sim_insn | gpu_sim_cycle | gpu_ipc | gpu_tot_sim_cycle | Warnings/errors | Result |
|---|---|---|---|---|---|---|---|---|

## Exact Diff Notes
- ...

## Source Audit Manifest Notes
- ...

## Validation Gaps
- ...

## Remaining Risks
- ...

## Decision
- Round 2 allowed: yes/no
```

---

## Pass Criteria

Round 1 passes only if:

- git diff and source audit manifests contain only intended changes,
- every in-scope source file is listed in `round1_plan.md` with a refactor action or skip reason,
- every eligible in-scope source file receives a low-risk executable refactor unless skipped with a documented safety reason,
- no forbidden semantic area was modified,
- build passes,
- simulation validation passes,
- key stats match baseline,
- no new warnings/errors/assertions appear,
- `round1_validation_report.md` is created,
- source changes are clearly summarized per file or module,
- no git add/commit/push was performed.

A comments-only Round 1 sweep is a workflow failure unless the user explicitly changed the Round 1 goal to documentation-only before editing.

---

## Stop Conditions

Stop immediately if:

- build fails,
- validation command fails unexpectedly,
- key simulator stats differ,
- kernel count differs,
- output format changes unexpectedly,
- new warnings/errors/assertions appear,
- the patch touched forbidden simulator semantics,
- unrelated files were modified,
- source audit manifests show unplanned ignored/untracked source changes,
- the plan omits in-scope files without skip reasons,
- baseline results were overwritten.

If stopped, create `round1_validation_report.md` with:

```markdown
## Round 1 Result
FAIL

## Failure Point
- ...

## Suspected Cause
- ...

## Recommended Next Action
- rollback / inspect / rerun / ask user
```

Do not proceed to Round 2 unless Round 1 reports `PASS`.
