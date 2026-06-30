# Brooks Report Usage

## Source Reports

Use these reports as the first stop before touching related code:

- `AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md`
- `AI-assissted-refactor-workflow/brooks-reports/per-file/gpu-simulator_trace-driven.md`
- `AI-assissted-refactor-workflow/brooks-reports/per-file/gpgpu-sim_shader.md`
- `AI-assissted-refactor-workflow/brooks-reports/per-file/gpgpu-sim_gpu-sim.md`
- `AI-assissted-refactor-workflow/brooks-reports/per-file/option_parser.md`
- `AI-assissted-refactor-workflow/brooks-reports/per-file/gpu-simulator_trace-parser.md`
- Other per-file reports under `AI-assissted-refactor-workflow/brooks-reports/per-file/` when the target module has one.

## How to Apply Findings

1. Find matching report(s) by path/module.
2. Read the responsibility summary, cross-file dependencies, recommended actions, and do-not-touch notes.
3. Verify the current source still matches the report before relying on a finding.
4. Use report IDs from the index when helpful, but avoid treating the index as exhaustive.
5. If source inspection reveals a new local issue, classify it independently and keep it scoped.

## Recurring Issue Patterns

Common Brooks themes:

- config parsing fragility
- monolithic functions
- raw pointer ownership
- hidden ordering dependency
- duplicated domain knowledge
- statistics/reporting coupling
- simulator construction coupling
- validation gaps

Each theme is a warning to preserve observable behavior. It is not automatic permission to rewrite.

## Proposal Labels

In every proposal, label the motivation as one or more:

- existing Brooks finding
- newly discovered local issue
- documentation/assertion gap
- validation gap

When a Brooks report says "do not touch" or "avoid initially", stop and produce risk analysis before editing.
