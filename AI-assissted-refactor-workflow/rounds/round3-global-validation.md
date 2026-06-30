# Round 3: Scope-Wide Integrated Final Refactor, Global Validation, and Final Report

## Purpose

Round 3 is the integrated final refactor, validation, and reporting stage.

Round 3 may begin only if both Round 1 and Round 2 report `PASS`.

Round 3 should make an integrated behavior-preserving source cleanup across the workflow scope that integrates lessons from Rounds 1 and 2, then run global validation against the original baseline and produce the final report. The Round 3 refactor must remain smaller than a broad architectural rewrite and must not change simulator semantics.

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

Read these before running final validation:

```text
.agents/skills/accel-sim-refactor/SKILL.md
.agents/skills/accel-sim-refactor/references/

AI-assissted-refactor-workflow/refactor_round_plan.md
AI-assissted-refactor-workflow/round1_plan.md
AI-assissted-refactor-workflow/round1_validation_report.md
AI-assissted-refactor-workflow/round1_results/

AI-assissted-refactor-workflow/round2_plan.md
AI-assissted-refactor-workflow/round2_validation_report.md
AI-assissted-refactor-workflow/round2_results/

AI-assissted-refactor-workflow/baseline/results/
AI-assissted-refactor-workflow/baseline/run_baseline.sh
AI-assissted-refactor-workflow/source_inventory.md
AI-assissted-refactor-workflow/source_audit_manifest_round2_after.txt
```

If Round 1 or Round 2 did not pass, stop.

---

## Source Code Change Policy

Round 3 may modify source code, but only as one final behavior-preserving cleanup/refactor sweep across the source inventory.

Allowed Round 3 source changes:

- small integrated cleanup that follows from Round 1 and Round 2 findings,
- low-risk or tightly controlled medium-risk helper extraction across files already inventoried,
- small consistency cleanup across files already touched or explicitly listed in the Round 3 plan,
- supporting comments for the final source change.

Forbidden Round 3 source changes:

- broad architecture rewrites,
- simulator semantic changes,
- scheduler/cache/memory/DRAM/shader pipeline behavior changes,
- ownership/lifetime rewrites,
- benchmark methodology changes,
- broad formatting.

If validation reveals a problem that requires an additional source-code fix after the Round 3 patch, stop and ask the user before editing again.

---

## Git Safety Check

Run:

```bash
git status --short
git diff --stat
git diff --check
```

Also create a pre-edit source audit manifest for all in-scope source files:

```text
AI-assissted-refactor-workflow/source_audit_manifest_round3_before.txt
```

Summarize:

- source files changed across the workflow,
- workflow/report files changed,
- result directories created,
- unrelated files, if any.

Do not run:

```bash
git add
git commit
git push
```

Do not reset, checkout, or delete files without user approval.

---

## Round 3 Planning and Patch

Before editing, create:

```text
AI-assissted-refactor-workflow/round3_plan.md
```

The plan must include a per-file or per-module action table for every source file in `AI-assissted-refactor-workflow/source_inventory.md`:

```markdown
# Round 3 Integrated Refactor Plan

## File/Patch R3-<N>: <path or tightly related file group>
- Target files:
- Relationship to Round 1 and Round 2:
- Proposed change:
- Risk level:
- Behavior that must be preserved:
- Validation required:
- Rollback strategy:
- Round action: refactored / supporting-comment-only / skipped-no-safe-change / skipped-high-risk / skipped-not-source
- If skipped, skip reason:
```

Select one integrated final sweep batch, with each per-file edit kept small and behavior-preserving. After editing, run:

```bash
git diff --stat
git diff --check
git diff -- <changed-files>
```

Create a post-edit source audit manifest:

```text
AI-assissted-refactor-workflow/source_audit_manifest_round3_after.txt
```

Confirm the patch is behavior-preserving, limited to the Round 3 plan, and has no unplanned source-audit changes.

---

## Build Validation

Because Round 3 is expected to change executable source code, build validation is required before simulation validation.

Use the documented build command from the skill references or project workflow.

If the expected command is:

```bash
source ./gpu-simulator/setup_environment.sh
make -j -C ./gpu-simulator/
```

verify paths before running. If the build fails, stop and create `round3_validation_report.md` plus the final report.

---

## Final Validation Run

Run the same benchmark set as baseline and save outputs to:

```text
AI-assissted-refactor-workflow/round3_results/
```

Do not overwrite:

```text
AI-assissted-refactor-workflow/baseline/results/
AI-assissted-refactor-workflow/round1_results/
AI-assissted-refactor-workflow/round2_results/
```

If a validation wrapper exists, use:

```bash
bash AI-assissted-refactor-workflow/validation/run_validation_round.sh AI-assissted-refactor-workflow/round3_results
```

Otherwise use the safe validation strategy established in Round 0.

If validation cannot be run, stop and create a final report that clearly states the validation gap.

---

## Output Sets to Compare

Compare these directories:

```text
AI-assissted-refactor-workflow/baseline/results/
AI-assissted-refactor-workflow/round1_results/
AI-assissted-refactor-workflow/round2_results/
AI-assissted-refactor-workflow/round3_results/
```

The primary comparison is:

```text
baseline/results vs round3_results
```

Also summarize:

```text
baseline/results vs round1_results
baseline/results vs round2_results
```

---

## Required Comparison Metrics

For each benchmark/output file, compare where available:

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

Also check whether exact text diff shows only non-semantic metadata changes such as:

- build timestamp,
- output path,
- result directory,
- run timestamp,
- harmless ordering of log-only messages.

Do not ignore stat differences.

If any key stat differs, mark final validation as `FAIL`.

---

## Recommended Comparison Commands

Use exact diff when useful:

```bash
diff -ru AI-assissted-refactor-workflow/baseline/results AI-assissted-refactor-workflow/round3_results || true
```

Use grep-based extraction for key stats:

```bash
grep -E "gpu_sim_insn|gpu_sim_cycle|gpu_ipc|gpu_tot_sim_cycle|gpu_tot_issued_cta" AI-assissted-refactor-workflow/baseline/results/*.txt || true
grep -E "gpu_sim_insn|gpu_sim_cycle|gpu_ipc|gpu_tot_sim_cycle|gpu_tot_issued_cta" AI-assissted-refactor-workflow/round3_results/*.txt || true
```

If available, use or create a comparison summary script under:

```text
AI-assissted-refactor-workflow/
```

The script must not modify source code.

---

## Final Report

Create:

```text
AI-assissted-refactor-workflow/final_refactor_validation_report.md
```

The report must include:

```markdown
# Final Accel-Sim Refactor Validation Report

## Final Result
PASS or FAIL

## Workflow Summary
- Round 0:
- Round 1:
- Round 2:
- Round 3:

## Git Status Summary
- ...

## Files Changed
| File | Round | Change Type | Risk Level | Notes |
|---|---|---|---|---|

## Source Inventory Coverage
| File | Round 1 Action | Round 2 Action | Round 3 Action | Final Status |
|---|---|---|---|---|

## Round 1 Summary
- plan:
- changes:
- validation result:
- report path:

## Round 2 Summary
- plan:
- changes:
- validation result:
- report path:

## Round 3 Summary
- plan:
- changes:
- validation result:
- report path:

## Round 3 Validation Command
- command:
- output directory:
- result:

## Baseline vs Round 1 Summary
| Benchmark/output | Key stats match | Warnings/errors match | Result |
|---|---|---|---|

## Baseline vs Round 2 Summary
| Benchmark/output | Key stats match | Warnings/errors match | Result |
|---|---|---|---|

## Baseline vs Round 3 Summary
| Benchmark/output | Completion | Kernel count | gpu_sim_insn | gpu_sim_cycle | gpu_ipc | gpu_tot_sim_cycle | Warnings/errors | Result |
|---|---|---|---|---|---|---|---|---|

## Exact Diff Notes
- ...

## Source Audit Manifest Notes
- ...

## Non-Semantic Differences
- ...

## Validation Gaps
- ...

## Remaining Risks
- ...

## Behavior-Preservation Assessment
- completion:
- instruction counts:
- cycles:
- IPC:
- stats:
- output format:
- warnings/errors:

## Suggested Next Steps
- ...

## Git Policy Reminder
- No git add/commit/push was performed.
```

---

## Pass Criteria

Round 3 passes only if:

- Round 1 passed,
- Round 2 passed,
- final validation command completed successfully,
- baseline and Round 3 key stats match,
- no new warnings/errors/assertions appear,
- output format is unchanged except for explicitly documented non-semantic metadata,
- `round3_validation_report.md` is created,
- `final_refactor_validation_report.md` is created,
- Round 3 source changes, if any, match `round3_plan.md`,
- source audit manifests contain only planned changes,
- every in-scope source file is represented in the final source inventory coverage table,
- no git add/commit/push was performed.

---

## Stop Conditions

Stop immediately if:

- Round 1 or Round 2 did not pass,
- final validation command fails,
- key simulator stats differ from baseline,
- kernel count differs,
- output format changes unexpectedly,
- new warnings/errors/assertions appear,
- round result directories are missing,
- baseline results are missing,
- Round 3 would require unplanned additional source-code changes after the planned final sweep.
- source audit manifests show unplanned ignored/untracked source changes.

If stopped, still create or update:

```text
AI-assissted-refactor-workflow/final_refactor_validation_report.md
```

with:

```markdown
## Final Result
FAIL

## Failure Point
- ...

## Suspected Cause
- ...

## Recommended Next Action
- rollback / inspect / rerun / ask user
```

---

## Final Output Required

At the end of Round 3, report:

1. final PASS or FAIL,
2. source code changed in Round 1 and Round 2,
3. validation commands used,
4. result directories created,
5. whether baseline and final stats match,
6. whether any validation gaps remain,
7. that no git add/commit/push was performed.

Do not proceed beyond Round 3 automatically.
