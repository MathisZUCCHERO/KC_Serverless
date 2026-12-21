# ADR 0008: Release by tag, prod gated by a tag ruleset

> Français : [0008-release-by-tag.fr.md](0008-release-by-tag.fr.md)

- **Status**: Accepted
- **Date**: 2026-12-11

## Context

Merging to `main` must not deploy prod by itself. GitHub environment "required reviewers" were believed unavailable (private repo on GitHub Pro).

## Options considered

1. **Deploy on every merge to `main`**: fast, but every merge reaches prod.
2. **Tag + environment required reviewers**: a human approves prod.
3. **Tag `v*` reserved to admins by a ruleset**: who can tag decides who can deploy.

## Decision

Workflow `Terraform Deploy` on `push` of `v*` tags: `Apply dev`, then `Apply prod` if dev succeeded. Ruleset `Protect Release` restricts creating and deleting `v*` tags to repository admins.

## Consequences

- **+** Prod changes only on an explicit, versioned release.
- **+** Dev is always applied first: a broken change stops before prod.
- **−** Once the tag is pushed, prod is applied without another approval.
- **−** The repository is now **public**, so environment required reviewers are available: this decision can be revisited (see security.md).
