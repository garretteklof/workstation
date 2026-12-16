# AGENTS.md

## Architecture

- Prefer native Mise functionality over custom provisioning logic.
- Use Bun and strict TypeScript for custom tooling.
- Keep configuration and related functionality colocated.
- Avoid unnecessary abstractions, dependencies, and duplication.

## Code quality

- Follow existing repository conventions.
- Use the repository's Biome configuration.
- Run `bun biome check --write` on modified supported files.
- Run `mise run check` before completing work.
- Resolve all formatting, linting, type-checking, and test failures.

## Changes

- Keep changes focused and preserve existing functionality.
- Update documentation and tests when behavior changes.
- Do not modify unrelated files or overwrite existing user changes.
- Do not apply live provisioning changes without explicit approval.
