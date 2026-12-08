# Project Structure Standards

## Repository Layout
- `AGENTS.md` - global agent instructions.
- `README.md` - project overview and operator entrypoints (when created).
- `issues.md` - known limitations/unsupported security mechanisms.
- `.env.example` - configuration contract only; no secrets.
- `compose.yaml` - service topology (when created).
- `docs/standards/` - global engineering conventions (this directory).
- `openspec/` - OpenSpec config, specs, and changes.
- `config/` - non-secret configuration templates/definitions.
- `scripts/` - executable operational scripts; `scripts/lib/` shared shell helpers.
- `scripts/validation/` - validation entrypoints.
- `schemas/` - SpiceDB schema definitions.
- `relationships/` - synthetic relationship fixtures/data.
- `tests/fixtures/` - synthetic identities and test inputs.

## Creation Rules
- Create implementation directories/files only when required by an approved task.
- Do not add placeholder code or speculative scaffolding.
- Keep generated runtime artifacts outside the repository under `SPICEDB_HOME`.

## Placement Rules
- Global conventions: `docs/standards/`. Capability behavior: `openspec/specs/`.
- Reusable shell logic: `scripts/lib/`; script-specific logic stays in the calling script.
- Secrets never stored in repo paths; only references to external secret files/paths.

## Naming
- Use lowercase, hyphenated names for docs/scripts where practical.
- Use descriptive, stable names for schemas, fixtures, and reports (include scope and timestamp for reports).
