# Python Coding Standards

## Baseline
- Use Python 3.12 and uv-managed dependencies.
- Use Python only when Bash is insufficient for the task.

## Project Setup
- Define dependencies in `pyproject.toml`; commit a lockfile when dependencies are used.
- Keep virtual environments outside the repository (e.g., under `SPICEDB_TMP` or external path).
- Pin/declare minimum required tool versions where needed for reproducibility.

## Code Style
- Organize code as functions with a `main()` entrypoint for executables.
- Use `pathlib` for filesystem paths; avoid shelling out unless necessary.
- Use explicit types where they improve clarity; validate inputs at boundaries.
- Handle errors explicitly; raise/exit with actionable messages and meaningful exit codes.

## Security and Diagnostics
- Never expose secrets in arguments, logs, exceptions, or reports.
- Load sensitive values from approved secret files/paths; redact when reporting context.
- Avoid unsafe dynamic execution (`eval`, `exec`, arbitrary shell command strings).

## Quality Gates
- Run `python -m compileall` (or equivalent) for changed modules.
- Run project-selected formatter/linter/type checks when configured.
- Add/execute automated tests for changed behavior before marking work complete.
