# Architecture

> English: [architecture.md](architecture.md)

Public : nouveaux arrivants et évaluateur.

> **Le schéma de soutenance [`diagrams/architecture.drawio`](diagrams/architecture.drawio) doit rester aligné sur cette page.** Quand un composant change ici, mettre le schéma à jour dans la même PR. Comment le modifier : [diagrams/README.fr.md](diagrams/README.fr.md).

Cette page décrit ce que crée le code Terraform de `infra/`. Statut de chaque partie (mergé, déployé) : voir le [README](../README.fr.md#statut-2026-12-22).

## 1. Vue d'ensemble

```mermaid
flowchart TB
  subgraph GitHub
    REPO["Repo KC_Serverless"]
    GHA["GitHub Actions - ubuntu-latest"]
    APP["GitHub App pour ARC"]
  end

  subgraph PROJ["Projet GCP kc-serverless-cloudnative-ENV"]
    WIF["Pool WIF github / provider github-oidc"]
    DEP["SA gha-deployer"]
    GCS["Bucket GCS kc-serverless-cloudnative-ENV-tfstate"]
    SM["Secret Manager arc-github-app-private-key"]
    subgraph VPC["VPC kc-ENV-vpc - subnet kc-ENV-vpc-subnet - europe-west1"]
      subgraph GKE["GKE kc-prod-gke - prod uniquement - europe-west1-b"]
        subgraph SYS["pool system - 1 x e2-medium"]
          ESO["external-secrets"]
          CTRL["controller ARC - arc-systems"]
          LIS["listener ARC"]
        end
        subgraph RUN["pool runners - 0..3 x e2-standard-2 Spot - taint workload=runners"]
          POD["pods runners - kc-runners"]
        end
      end
    end
    NAT["Router kc-ENV-router + NAT kc-ENV-nat"]
  end

  GHA -- "OIDC" --> WIF --> DEP
  DEP -- "plan / apply" --> GKE
  DEP -- "state + lock" --> GCS
  ESO -- "Workload Identity, lit 1 secret" --> SM
  ESO -- "Secret K8s arc-github-app" --> LIS
  LIS -- "via NAT, long poll" --> APP
  POD -- "via NAT" --> REPO
  GKE --> NAT
```

## 2. Environnements

Deux environnements, chacun dans son propre projet GCP, avec son bucket de state et son pool WIF :

| | dev | prod |
|---|---|---|
| Projet GCP | `kc-serverless-cloudnative-dev` | `kc-serverless-cloudnative-prod` |
| Bucket de state | `kc-serverless-cloudnative-dev-tfstate` | `kc-serverless-cloudnative-prod-tfstate` |
| Préfixes de state | `foundation`, `access` | `foundation`, `access` |
| Environnement GitHub | `dev` | `prod` |
| Région / zone | `europe-west1` / `europe-west1-b` | `europe-west1` / `europe-west1-b` |
| GKE, ESO, ARC (`enable_cluster`) | non (`false`) | oui (`true`) |

Les ressources sont nommées `kc-<env>-<nom>` (`environment` ne peut valoir que `dev` ou `prod`, imposé par un bloc `validation`).

Les buckets de state sont versionnés, en `EUROPE-WEST1`, avec uniform bucket-level access et public access prevention en mode enforced. Ils sont créés hors Terraform.

## 3. Stacks Terraform

| Stack | Contenu | Appliquée par |
|---|---|---|
| `infra/access` | APIs (IAM, IAM Credentials, STS, Resource Manager), pool WIF + provider OIDC, SA `gha-deployer`, ses rôles projet, son accès au bucket de state | un owner du projet, à la main |
| `infra/foundation` | réseau dans les deux envs ; GKE, ESO, ARC en prod uniquement (`enable_cluster`) | la CI (`Terraform Deploy` sur un tag), ou `scripts/infra-up.ps1` |

Chaque stack utilise un backend `gcs` choisi avec `-backend-config=backends/<env>.hcl` et les valeurs de `<env>.tfvars`.

Dans `infra/foundation`, le provider Helm se connecte au cluster créé dans la même stack : endpoint et CA viennent de `google_container_cluster.main[0]`, et l'authentification est le token court de l'identité Google courante (`data.google_client_config.default`). Aucun fichier kubeconfig n'est nécessaire. En dev il n'y a pas de cluster : `try()` renvoie des valeurs vides, sans conséquence puisqu'aucune release Helm n'y existe.

Le cluster et tout ce qui tourne dedans (12 ressources dans `gke.tf`, `eso.tf`, `arc.tf`) ont `count = var.enable_cluster ? 1 : 0`. `enable_cluster` n'a pas de valeur par défaut, donc chaque `<env>.tfvars` la donne : `false` en dev, `true` en prod. Les APIs et le réseau n'ont pas de `count` et existent dans les deux environnements. L'output `cluster_name` vaut `null` quand il n'y a pas de cluster. `moved.tf` relie les anciennes adresses (`X`) aux nouvelles (`X[0]`), pour qu'un state créé avant ce changement ne soit ni détruit ni recréé. Voir l'[ADR 0009](adr/0009-cluster-in-prod-only.fr.md).

## 4. Réseau

| Plage | dev | prod | Usage |
|---|---|---|---|
| Primaire du subnet | `10.10.0.0/20` | `10.20.0.0/20` | nodes |
| Secondaire `pods` | `10.11.0.0/16` | `10.21.0.0/16` | IP des pods (VPC-native) |
| Secondaire `services` | `10.12.0.0/20` | `10.22.0.0/20` | services ClusterIP |

Les plages ne se chevauchent pas entre environnements : un peering ou un VPN futur reste possible.

- **VPC** `kc-<env>-vpc` : mode custom (`auto_create_subnetworks = false`), routage régional.
- **Subnet** `kc-<env>-vpc-subnet` en `europe-west1`, avec `private_ip_google_access = true` pour que les nodes privés atteignent les APIs Google sans IP publique.
- **Cloud Router** `kc-<env>-router` + **Cloud NAT** `kc-<env>-nat` : sortie internet des nodes et pods privés (GitHub, registries d'images). Les IP publiques sont allouées par Google (`AUTO_ONLY`), toutes les plages de tous les subnets sont traduites, et seules les erreurs de traduction sont loggées.
- Aucun chemin entrant depuis internet vers les nodes.

## 5. GKE

Cluster `kc-<env>-gke`, créé uniquement si `enable_cluster = true` (prod) :

| Paramètre | Valeur | Pourquoi |
|---|---|---|
| Localisation | zone `europe-west1-b` (zonal) | moins cher, voir [ADR 0001](adr/0001-zonal-gke-cluster.fr.md) |
| Node pool par défaut | supprimé à la création, pools gérés à part | on change les pools sans toucher au cluster |
| Réseau | `VPC_NATIVE`, plages secondaires `pods` / `services` | |
| Nodes privés | `enable_private_nodes = true`, `enable_private_endpoint = false` | pas d'IP publique sur les nodes ; l'endpoint du control plane reste joignable, protégé par IAM + RBAC |
| Workload Identity | pool `<project_id>.svc.id.goog` | les pods utilisent des SA GCP sans clé |
| Release channel | `REGULAR` | upgrades automatiques |
| Profil d'autoscaling | `OPTIMIZE_UTILIZATION` | les nodes inactifs sont retirés plus vite |
| Monitoring | Google Managed Prometheus activé | |
| Driver CSI Filestore | désactivé | libère de la mémoire sur le node system |
| `deletion_protection` | `false` | `terraform destroy` doit fonctionner, voir [ADR 0006](adr/0006-deletion-protection-off.fr.md) |
| `lifecycle.ignore_changes` | `[node_config]` | évite un plan qui recrée le cluster |

Node pools (tous deux avec la SA `kc-<env>-gke-nodes`, disques `pd-standard`, `GKE_METADATA` pour Workload Identity, auto-repair et auto-upgrade) :

| Pool | Machine | Taille | Disque | Label | Taint | Héberge |
|---|---|---|---|---|---|---|
| `system` | `e2-medium` | fixe, 1 node | 30 GB | `pool=system` | aucun | pods système GKE, ESO, controller et listener ARC |
| `runners` | `e2-standard-2`, **Spot** | autoscalé 0..3 | 50 GB | `pool=runners` | `workload=runners:NoSchedule` | uniquement les pods runners |

Voir [ADR 0002](adr/0002-system-pool-e2-medium.fr.md) et [ADR 0003](adr/0003-spot-runners-autoscaled-from-zero.fr.md).

## 6. Secrets : External Secrets Operator

```mermaid
sequenceDiagram
  participant TF as Terraform
  participant ESO as Pod ESO - KSA external-secrets
  participant GSA as SA GCP kc-ENV-eso
  participant SM as Secret Manager
  participant K8S as Secret K8s arc-github-app
  TF->>ESO: helm_release eso + chart arc-github-secret
  ESO->>GSA: Workload Identity - iam.workloadIdentityUser
  GSA->>SM: secretAccessor sur arc-github-app-private-key uniquement
  SM-->>ESO: clé privée
  ESO->>K8S: github_app_private_key + app id + installation id
  Note over ESO,K8S: refreshInterval 1h récupère une clé tournée
```

- ESO (chart `external-secrets`, version `eso_chart_version`, `3.0.0`) tourne dans le namespace `external-secrets` avec la KSA `external-secrets`, annotée avec la SA GCP `kc-<env>-eso`.
- Le chart local `infra/foundation/charts/arc-github-secret` crée :
  - le `ClusterSecretStore` `gcp-secret-manager` (provider `gcpsm`, le projet de l'env, aucun credential : identité du pod) ;
  - l'`ExternalSecret` `arc-github-app` dans `arc-runners`, qui construit le Secret `arc-github-app` avec 3 clés : `github_app_id`, `github_app_installation_id` (valeurs statiques des tfvars) et `github_app_private_key` (depuis Secret Manager).
- Le secret Secret Manager `arc-github-app-private-key` est créé hors Terraform : la clé n'entre jamais dans le state Terraform. Voir [ADR 0004](adr/0004-eso-instead-of-secret-in-state.fr.md) et [security.fr.md](security.fr.md).

## 7. Runners self-hosted : Actions Runner Controller

```mermaid
sequenceDiagram
  participant GH as GitHub
  participant LIS as Listener ARC - pool system
  participant CTRL as Controller ARC - pool system
  participant CA as Cluster Autoscaler
  participant RUN as Pool runners
  GH->>LIS: job en attente avec runs-on kc-runners
  LIS->>CTRL: agrandir le scale set
  CTRL->>RUN: crée un pod runner - 800m CPU, 2Gi
  Note over RUN: pas de node libre, le pod reste Pending
  CA->>RUN: ajoute un node Spot e2-standard-2, jusqu'à 3
  RUN->>GH: le runner s'enregistre et exécute le job
  Note over CA,RUN: après le job, le node inactif est retiré, retour à 0
```

- Controller : release `arc` (chart `gha-runner-scale-set-controller`, version `arc_chart_version`, `0.15.1`) dans `arc-systems`. Sans toleration, il atterrit sur le pool `system`.
- Scale set : release `kc-runners` (chart `gha-runner-scale-set`, même version) dans `arc-runners`. **Le nom de la release est le label utilisé dans `runs-on: kc-runners`.**
  - `githubConfigUrl` = l'URL du repo ; `githubConfigSecret` = `arc-github-app` (synchronisé par ESO).
  - `minRunners = 0`, `maxRunners = 6` (3 nodes x 2 runners par node).
  - Pods runners : `nodeSelector pool=runners` + toleration pour `workload=runners`, image `ghcr.io/actions/actions-runner:latest`, requests `800m` CPU / `2Gi` de mémoire. Avec ces requests, 2 runners tiennent sur un `e2-standard-2` ; un troisième reste Pending et déclenche un nouveau node.
- Ordre Terraform : controller et secret d'abord, puis le scale set (`depends_on`).

Vérifier et tester : [runbooks/runners.fr.md](runbooks/runners.fr.md).

## 8. Flux CI/CD

```mermaid
flowchart LR
  PR["Pull request vers main"] --> CI["Terraform CI - fmt, validate, plan dev + prod"]
  CI --> REV["1 approbation + commits signés"]
  REV --> MERGE["auto-merge en squash"]
  MERGE --> TAG["un admin pousse le tag vX.Y.Z"]
  TAG --> DEV["Terraform Deploy - apply dev"]
  DEV --> PRD["apply prod si dev a réussi"]
  MANUAL["workflow_dispatch + destroy tapé"] --> DESTROY["Terraform Destroy - un env"]
```

Tous les workflows Terraform tournent sur `ubuntu-latest` et s'authentifient par WIF en tant que `gha-deployer` de l'environnement GitHub. Détails : [.github/workflows/README.fr.md](../.github/workflows/README.fr.md).

## 9. Écarts connus

- La stack `access` ne code pas tous les rôles de `gha-deployer` : plusieurs ont été donnés à la main. Voir [security.fr.md](security.fr.md#identités).
- Les budgets et la clé privée de la GitHub App sont créés hors Terraform.
- Les changements du cluster, d'ESO et d'ARC ne peuvent pas être appliqués en dev avant la prod : dev n'a pas de cluster.
- Les deux projets ont encore le réseau `default` créé automatiquement, non géré par Terraform.
- L'image des runners utilise le tag `latest` ; les deux charts sont figés.
