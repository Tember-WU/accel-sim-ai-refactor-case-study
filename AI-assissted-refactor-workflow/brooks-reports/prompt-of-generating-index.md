Read all markdown reports under:
AI-assissted-refactor-workflow/brooks-reports/per-file/

Create:
AI-assissted-refactor-workflow/brooks-reports/brooks_findings_index.md

Do not modify source code.

For each report, extract the major findings into a table with:
- ID
- file/module
- issue pattern
- risk level
- refactor suitability
- evidence function/class
- suggested remedy
- validation required
- link to original report

Then create a second section that groups recurring issue patterns across files:
- config parsing fragility
- monolithic functions
- raw pointer ownership
- hidden ordering dependency
- duplicated domain knowledge
- statistics/reporting coupling
- simulator construction coupling
- test/validation gaps