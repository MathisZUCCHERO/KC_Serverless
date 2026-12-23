# KC_Serverless

> English: [README.md](README.md)

KC_Serverless est le projet d'équipe du module Epitech « Cloud Native: DevOps, IaC & Serverless », sur Google Cloud Platform.
Ce repo contient l'**infrastructure as code** (Terraform + Helm), la **CI/CD** (GitHub Actions, authentification GCP sans clé) et les **scripts** pour démarrer et arrêter un environnement.
L'application serverless elle-même n'est pas encore dans le repo.

## Statut (2026-12-22)

| Composant | Code | Déployé |
|---|---|---|
| State distant (un bucket GCS par env) | créé hors Terraform | dev, prod |
| VPC, subnet, Cloud Router, Cloud NAT | `infra/foundation/main.tf` (sur `main`) | dev |
| CI sans clé (WIF) + checks de PR, deploy par tag, destroy manuel | `infra/access/`, `.github/workflows/` (sur `main`) | dev, prod (WIF) |
| Cluster GKE, pools `system` + `runners` | `infra/foundation/gke.tf` (sur `main`, PR #3), prod uniquement depuis F3 (`enable_cluster`) | dev avant F3, détruit depuis |
| External Secrets Operator + Secret Manager | `infra/foundation/eso.tf` (sur `main`, PR #3), prod uniquement depuis F3 | dev avant F3, détruit depuis |
| Actions Runner Controller (`kc-runners`) | `infra/foundation/arc.tf` (sur `main`, PR #3), prod uniquement depuis F3 | dev avant F3, détruit depuis |
| App serverless (functions, Pub/Sub, Firestore, frontend) | pas commencée | — |

La prod ne contient aujourd'hui aucune ressource de la fondation. Le cluster, ESO et ARC ne sont créés qu'en prod (`enable_cluster = true` dans `prod.tfvars`) ; dev garde le réseau et les APIs. Le premier déploiement prod de la fondation passera par la CI (tag `vX.Y.Z`). Voir l'[ADR 0009](docs/adr/0009-cluster-in-prod-only.fr.md).

## Architecture (fondation)

```mermaid
flowchart LR
  GH["GitHub Actions"] -- "token OIDC" --> WIF["Workload Identity Federation"]
  WIF -- "impersonation" --> DEP["SA gha-deployer"]
  DEP -- "terraform apply" --> VPC

  subgraph GCP["Projet GCP par env - europe-west1"]
    subgraph VPC["VPC kc-ENV-vpc"]
      subgraph GKE["GKE kc-prod-gke - prod uniquement - zonal europe-west1-b - nodes privés"]
        SYS["pool system - e2-medium x1 - ESO, controller + listener ARC"]
        RUN["pool runners - e2-standard-2 Spot - 0 à 3 nodes - pods runners"]
      end
    end
    NAT["Cloud Router + Cloud NAT"]
    SM["Secret Manager - arc-github-app-private-key"]
    GCS["Bucket GCS du state"]
  end

  SYS -- "Workload Identity" --> SM
  GKE -- "egress" --> NAT
  NAT --> INTERNET["GitHub, registries d'images"]
  SYS -- "le listener interroge les jobs" --> INTERNET
  DEP --> GCS
```

Détails : [docs/architecture.fr.md](docs/architecture.fr.md).

## Prérequis

| Outil | Version trouvée dans le repo |
|---|---|
| Terraform | `>= 1.9` exigé (`version.tf`), la CI utilise `1.17.3` |
| Provider Google | `~> 7.0` (lock file : `7.46.2`) |
| Provider Helm | `~> 3.0` (lock file : `3.3.0`) |
| Google Cloud SDK (`gcloud`) + `gke-gcloud-auth-plugin` | non figé |
| `kubectl` | non figé (requis par `infra-up.ps1`) |
| PowerShell | Windows PowerShell 5.1 ou PowerShell 7 (scripts en ASCII pour la 5.1) |
| GPG | requis pour signer les commits, voir [CONTRIBUTING.fr.md](CONTRIBUTING.fr.md) |

Il faut aussi un accès IAM aux projets `kc-serverless-cloudnative-dev` et/ou `kc-serverless-cloudnative-prod`.

## Quickstart

```powershell
# 1. Connexion à GCP (compte utilisateur + Application Default Credentials utilisées par Terraform)
gcloud auth login
gcloud auth application-default login
gcloud components install gke-gcloud-auth-plugin   # une seule fois

# 2. Démarrer dev (plan, confirmation, apply). Dev n'a pas de cluster : réseau uniquement
.\scripts\infra-up.ps1

# 3. Vérifier les runners (prod uniquement, le cluster y vit)
gcloud container clusters get-credentials kc-prod-gke --zone=europe-west1-b --project=kc-serverless-cloudnative-prod
kubectl get nodes -L pool
kubectl get pods -n arc-systems
kubectl get pods -n arc-runners

# 4. Arrêter dev en fin de journée (plus rien de facturé sauf le bucket de state)
.\scripts\infra-down.ps1
```

Options et dépannage : [docs/runbooks/infra-up-down.fr.md](docs/runbooks/infra-up-down.fr.md).

## Carte du repo

```text
.
├── .github/workflows/       CI/CD : checks de PR, deploy par tag, destroy manuel, auto-merge, smoke test runners
├── docs/
│   ├── architecture.md      composants, réseau, flux
│   ├── security.md          identités, WIF, Workload Identity, secrets
│   ├── gitflow.md           renvoi vers CONTRIBUTING.md
│   ├── adr/                 architecture decision records
│   ├── diagrams/            schéma de soutenance draw.io (architecture.drawio)
│   └── runbooks/            fiches symptôme -> cause -> commande
├── infra/
│   ├── access/              pool/provider WIF + SA de déploiement (un state par env)
│   └── foundation/          VPC, NAT (les deux envs), GKE, ESO, ARC (prod uniquement), un state par env
│       └── charts/arc-github-secret/   chart Helm local (ClusterSecretStore + ExternalSecret)
└── scripts/                 infra-up.ps1 / infra-down.ps1 (+ helpers partagés)
```

Chaque doc existe en anglais (`X.md`) et en français (`X.fr.md`).

## Documentation

- [CONTRIBUTING.fr.md](CONTRIBUTING.fr.md) : GitFlow, commits signés, CI, Definition of Done
- [docs/architecture.fr.md](docs/architecture.fr.md) : architecture détaillée
- [docs/security.fr.md](docs/security.fr.md) : modèle de sécurité
- [docs/adr/](docs/adr/README.fr.md) : décisions d'architecture
- [docs/diagrams/](docs/diagrams/README.fr.md) : schéma de soutenance draw.io
- Runbooks : [infra up/down](docs/runbooks/infra-up-down.fr.md), [dépannage Terraform](docs/runbooks/terraform-troubleshooting.fr.md), [runners](docs/runbooks/runners.fr.md), [coûts](docs/runbooks/costs.fr.md)
- Guides de dossier : [infra/foundation](infra/foundation/README.fr.md), [scripts](scripts/README.fr.md), [.github/workflows](.github/workflows/README.fr.md)
