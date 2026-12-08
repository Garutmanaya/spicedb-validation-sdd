# Shell Coding Standards

## Baseline
- Follow the Google Shell Style Guide.
- Use Bash for operational scripts; use 2-space indentation.
- Start executable scripts with `#!/usr/bin/env bash` and `set -euo pipefail` (or documented equivalent).

## Structure
- Document file purpose and each function (inputs, outputs, exit behavior).
- Keep operational logic inside functions; use `main()` as the only top-level entrypoint.
- Place reusable helpers in `scripts/lib/`; source them explicitly and verify presence.
- Keep scripts small and single-purpose; name files by action.

## Safety and Validation
- Validate required arguments, env vars, and paths before mutation; fail with clear errors.
- Quote variable expansions; avoid unquoted globs and word splitting.
- Never execute arbitrary shell expressions from configuration or input.
- Do not print secrets; redact sensitive values in logs/output.

## Errors and Exit Codes
- Use meaningful, consistent exit codes; document non-zero codes for reusable scripts.
- Check command results explicitly when failure handling matters.
- Emit actionable stderr messages including context (operation/path) without secrets.

## Quality Gates
- Run `bash -n` on changed scripts.
- Run ShellCheck and resolve findings (or document narrowly scoped suppressions).
- Run `shfmt -i 2 -ci -sr` (or project-equivalent) and keep formatting clean.
