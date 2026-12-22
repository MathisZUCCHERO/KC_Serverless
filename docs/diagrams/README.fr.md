# docs/diagrams

> English: [README.md](README.md)

Public : l'équipe, pour la soutenance. Source de vérité : [architecture.fr.md](../architecture.fr.md). Les diagrammes Mermaid de cette page sont ceux que GitHub affiche ; ce dossier contient la version draw.io montrée à la soutenance.

| Fichier | Pages | Correspond à |
|---|---|---|
| `architecture.drawio` | `1. Overview` : GitHub, projet prod (VPC, GKE `kc-prod-gke`, pools `system` et `runners`, NAT, Secret Manager, WIF, bucket de state), projet dev (réseau uniquement) | [architecture.fr.md](../architecture.fr.md) sections 1, 2, 5, 6 et 7 |
| | `2. CI/CD flow` : PR, checks, auto-merge, tag, deploy dev puis prod, destroy manuel | [architecture.fr.md](../architecture.fr.md) section 8 |

Les libellés du schéma sont en anglais, comme les termes techniques.

## Modifier

- Dans VS Code : extension « Draw.io Integration » (`hediet.vscode-drawio`), puis ouvrir `architecture.drawio`.
- Ou dans le navigateur : [app.diagrams.net](https://app.diagrams.net), *File > Open from > Device*, puis *File > Save* vers ce fichier.

Règles :

- Modifier le schéma dans la même PR que le code et `architecture.fr.md` (voir [CONTRIBUTING.fr.md](../../CONTRIBUTING.fr.md)).
- Utiliser les vrais noms de ressources du code (`kc-<env>-<nom>`), comme dans `architecture.fr.md`.
- Garder les couleurs : bleu = projet GCP, vert = VPC, violet = pool `system`, jaune = pool `runners` Spot et notes, rouge = secrets et actions destructrices, gris pointillé = dev.
