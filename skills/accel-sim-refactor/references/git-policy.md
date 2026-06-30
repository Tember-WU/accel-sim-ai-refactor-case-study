# Git Policy

Use this reference before editing and again before reporting results.

## Before Editing

- Run `git status --short` when possible.
- Treat untracked or modified files as user work unless clearly created by the current task.
- Do not overwrite unrelated user changes.
- If a required edit overlaps user changes, read the file carefully and work with the existing content. Ask only when the overlap makes the task ambiguous or risky.
- If the requested scope includes ignored or untracked simulator source trees, `git status` is not sufficient. Create a source audit manifest before editing that records path, file size, and checksum for every in-scope source file.
- Record whether each in-scope file is tracked by Git, ignored by Git, or untracked but not ignored. Stop if this classification is ambiguous.

## Source Audit Manifests

Use a manifest/checksum audit whenever full workflow mode covers files that Git does not track, especially `gpu-simulator/gpgpu-sim/` when it is ignored by `gpu-simulator/.gitignore`.

The manifest should include only source files in the workflow scope, normally extensions such as `.c`, `.cc`, `.cpp`, `.h`, `.hpp`, `.cuh`, `.cu`, `.mk`, and simulator-facing config/build source when explicitly planned. Exclude validation outputs, benchmark traces, logs, generated artifacts, and compiled objects.

For each round:

- write a pre-edit manifest under `AI-assissted-refactor-workflow/`, for example `source_audit_manifest_round1_before.txt`;
- write a post-edit manifest after the patch, for example `source_audit_manifest_round1_after.txt`;
- compare the manifests and list exactly which source files changed;
- confirm every changed file appears in the round plan;
- stop if any ignored/untracked source file changes outside the planned file list.

Do not delete, reset, restore, or clean ignored files to reconcile a manifest. If cleanup or rollback is needed, ask the user first.

## Shader.cc Focused Scope Checks

When the user asks for focused `shader.cc` refactoring:

- treat `gpu-simulator/gpgpu-sim/src/gpgpu-sim/shader.cc` as the only editable simulator source file;
- before editing, record `git status --short` and whether `shader.cc` is tracked, ignored, or untracked;
- record a pre-edit checksum or file size/timestamp for `shader.cc`;
- after each batch, confirm no file outside `shader.cc` changed unless the user explicitly expanded scope;
- if reading related headers or source reveals a needed cross-file change, document it as deferred or ask the user before editing;
- include the single-file scope confirmation in the final report.

## During Editing

- Keep edits scoped to the requested refactor and skill/source boundary.
- Do not run destructive commands such as `git reset --hard`, `git checkout -- <path>`, or file deletion unless explicitly requested and confirmed.
- Do not use broad formatting commands on large legacy files unless the user requested formatting.

## After Editing

- Summarize `git diff` in the final report.
- For ignored/untracked source files, summarize the source audit manifest comparison in addition to `git diff`.
- Mention files changed and whether changes are limited to the requested scope.
- Do not `git add`, `git commit`, or `git push` unless the user explicitly asks.
- Never automatically push after a refactor patch.
- If asked to push, confirm branch and remote first, then proceed only after the user approves.
