# infra/foundation

> English: [README.md](README.md)

Stack Terraform de la base commune de chaque environnement : réseau (les deux envs), cluster GKE, External Secrets Operator et Actions Runner Controller (prod uniquement, `enable_cluster`). Un state par environnement. Détails : [docs/architecture.fr.md](../../docs/architecture.fr.md).

## Fichiers

| Fichier | Contenu |
|---|---|
| `version.tf` | Terraform `>= 1.9`, providers `google ~> 7.0`, `helm ~> 3.0` |
| `backend.tf` | backend `gcs` vide, complété par `backends/<env>.hcl` |
| `backends/dev.hcl`, `backends/prod.hcl` | bucket de state de l'env, préfixe `foundation` |
| `providers.tf` | provider Google (projet, région) ; provider Helm connecté au cluster de cette stack avec un token Google court (`try()` : valeurs vides quand il n'y a pas de cluster) |
| `variables.tf` | entrées (aucun secret parmi elles) |
| `dev.tfvars`, `prod.tfvars` | valeurs par env : projet, CIDR, zone, versions de charts, IDs de la GitHub App |
| `main.tf` | API Compute, VPC, subnet + plages `pods` / `services`, Cloud Router, Cloud NAT |
| `gke.tf` | API GKE, SA des nodes, cluster zonal, node pools `system` et `runners` (tout sauf l'API : `count` sur `enable_cluster`) |
| `eso.tf` | API Secret Manager, SA ESO + Workload Identity, release Helm ESO, release `arc-github-secret` (tout sauf l'API : `count` sur `enable_cluster`) |
| `arc.tf` | releases Helm du controller ARC et du scale set `kc-runners` (`count` sur `enable_cluster`) |
| `output.tf` | `cluster_name` (utilisé par les scripts), `null` si `enable_cluster = false` |
| `moved.tf` | blocs `moved` de `X` vers `X[0]` pour les 12 ressources qui ont reçu un `count` : un ancien state garde ses objets au lieu de les détruire et recréer. Supprimable une fois que chaque state a été appliqué avec |
| `outputs.tf` | `vpc_id`, `subnet_id` |
| `charts/arc-github-secret/` | chart Helm local : `ClusterSecretStore` + `ExternalSecret` pour les credentials ARC |
| `.terraform.lock.hcl` | versions de providers figées (commité volontairement) |

## Variables

| Variable | Défaut | dev | prod |
|---|---|---|---|
| `project_id` | — | `kc-serverless-cloudnative-dev` | `kc-serverless-cloudnative-prod` |
| `environment` | — (`dev` ou `prod` uniquement) | `dev` | `prod` |
| `region` | `europe-west1` | défaut | défaut |
| `zone` | — | `europe-west1-b` | `europe-west1-b` |
| `subnet_cidr` | — | `10.10.0.0/20` | `10.20.0.0/20` |
| `pods_cidr` | — | `10.11.0.0/16` | `10.21.0.0/16` |
| `services_cidr` | — | `10.12.0.0/20` | `10.22.0.0/20` |
| `eso_chart_version` | — | `3.0.0` | `3.0.0` |
| `arc_chart_version` | — | `0.15.1` | `0.15.1` |
| `github_repo_url` | — | URL du repo | URL du repo |
| `arc_github_app_id`, `arc_github_app_installation_id` | — | renseignés (IDs publics) | mêmes valeurs |
| `arc_private_key_secret_id` | `arc-github-app-private-key` | défaut | défaut |
| `enable_cluster` | — (obligatoire) | `false` | `true` |

## Utilisation

Préférer les scripts ([scripts/README.fr.md](../../scripts/README.fr.md)) : ils ajoutent les garde-fous. À la main :

```powershell
cd infra/foundation
terraform init -reconfigure -backend-config=backends/dev.hcl
terraform validate
terraform plan -var-file=dev.tfvars
```

Avec `enable_cluster = false`, le plan ne contient que les APIs et le réseau. Pour voir les ressources du cluster face au state dev : `terraform plan -var-file=dev.tfvars -var="enable_cluster=true"`.

Avant le premier apply avec `enable_cluster = true` dans un projet, le secret `arc-github-app-private-key` doit exister avec une version (voir [security.fr.md](../../docs/security.fr.md#créer-ou-faire-tourner-la-clé)).

## Stack liée : `infra/access`

`infra/access` (pool et provider WIF, SA `gha-deployer` et ses rôles de base) a la même organisation (`backends/`, `<env>.tfvars`), préfixe de state `access`. Elle est appliquée à la main par un owner du projet.
