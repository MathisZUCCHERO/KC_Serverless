# docs/diagrams

> Français : [README.fr.md](README.fr.md)

Audience: the team, for the defense. Source of truth: [architecture.md](../architecture.md). The Mermaid diagrams there are what GitHub renders; this folder holds the draw.io version shown at the defense.

| File | Pages | Matches |
|---|---|---|
| `architecture.drawio` | `1. Overview`: GitHub, prod project (VPC, GKE `kc-prod-gke`, `system` and `runners` pools, NAT, Secret Manager, WIF, state bucket), dev project (network only) | [architecture.md](../architecture.md) sections 1, 2, 5, 6 and 7 |
| | `2. CI/CD flow`: PR, checks, auto-merge, tag, deploy dev then prod, manual destroy | [architecture.md](../architecture.md) section 8 |

## Edit

- In VS Code: extension "Draw.io Integration" (`hediet.vscode-drawio`), then open `architecture.drawio`.
- Or in the browser: [app.diagrams.net](https://app.diagrams.net), *File > Open from > Device*, then *File > Save* back to this file.

Rules:

- Change the diagram in the same PR as the code and `architecture.md` (see [CONTRIBUTING.md](../../CONTRIBUTING.md)).
- Use the real resource names from the code (`kc-<env>-<name>`), as in `architecture.md`.
- Keep the colors: blue = GCP project, green = VPC, purple = `system` pool, yellow = Spot `runners` pool and notes, red = secrets and destructive actions, grey dashed = dev.
