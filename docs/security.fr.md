# Modèle de sécurité

> English: [security.md](security.md)

Public : contributeurs et évaluateur. Cette page décrit la sécurité **telle qu'implémentée** (code + les quelques réglages manuels, lus avec des commandes `gcloud` / `gh` en lecture seule le 2026-12-21).

## Principes

- **Aucune clé longue durée** : la CI utilise Workload Identity Federation, les pods utilisent Workload Identity.
- **Une identité par usage**, avec le plus petit rôle et la plus petite portée qui fonctionnent.
- **Les secrets restent hors de Git et hors du state Terraform** : le seul secret (clé privée de la GitHub App) vit dans Secret Manager et est synchronisé dans le cluster par ESO.
- **Dev et prod sont isolés** : projets, buckets de state, pools WIF et service accounts séparés.

## Identités

Chaque identité ci-dessous existe une fois par environnement (`<env>` = `dev` ou `prod`, `<project>` = `kc-serverless-cloudnative-<env>`), sauf `kc-<env>-gke-nodes`, `kc-<env>-eso` et le binding Workload Identity : ils ne sont créés qu'avec le cluster, donc en prod uniquement (`enable_cluster`).

| Identité | Utilisée par | Rôle | Portée | Pourquoi | Défini dans |
|---|---|---|---|---|---|
| `gha-deployer@<project>` | GitHub Actions (Terraform) | `roles/compute.networkAdmin` | projet | VPC, subnet, router, NAT | `infra/access` |
| | | `roles/serviceusage.serviceUsageAdmin` | projet | activer les APIs utilisées par les stacks | `infra/access` |
| | | `roles/storage.objectAdmin` | bucket de state uniquement | lire/écrire le state et son lock | `infra/access` |
| | | `roles/container.admin` | projet | créer le cluster et les node pools ; installs Helm via l'API Kubernetes | manuel |
| | | `roles/iam.serviceAccountAdmin` | projet | créer `kc-<env>-gke-nodes` / `kc-<env>-eso` et poser leur IAM (binding Workload Identity) | manuel |
| | | `roles/iam.serviceAccountUser` | projet | attacher la SA des nodes aux node pools | manuel |
| | | `roles/resourcemanager.projectIamAdmin` **avec condition** `only-grant-node-sa-role` | projet | donner `container.defaultNodeServiceAccount` à la SA des nodes, et rien d'autre | manuel |
| | | `roles/secretmanager.admin` | secret `arc-github-app-private-key` uniquement | poser la policy IAM de ce secret (accès ESO) | manuel |
| `kc-<env>-gke-nodes@<project>` | nodes GKE (les deux pools) | `roles/container.defaultNodeServiceAccount` | projet | écrire logs et métriques, tirer les images. Remplace la SA compute par défaut, qui est Editor du projet | `infra/foundation/gke.tf` |
| `kc-<env>-eso@<project>` | pods ESO (KSA `external-secrets/external-secrets`) | `roles/secretmanager.secretAccessor` | secret `arc-github-app-private-key` uniquement | lire la clé privée ARC, aucun autre secret | `infra/foundation/eso.tf` |
| KSA `external-secrets` (namespace `external-secrets`) | ESO | `roles/iam.workloadIdentityUser` sur `kc-<env>-eso` | cette SA uniquement | lien Workload Identity | `infra/foundation/eso.tf` |
| GitHub App (ARC) | listener et runners ARC | permissions de la GitHub App | ce repo (installation) | enregistrer les runners, recevoir les jobs | GitHub (manuel) |

« Manuel » signifie donné avec `gcloud`, pas encore dans Terraform (prévu dans la stack `infra/access`, tâche C1).

### La condition sur `projectIamAdmin`

`projectIamAdmin` seul permettrait au deployer de se donner `roles/owner`. Le binding porte cette condition IAM :

```text
title:      only-grant-node-sa-role
expression: api.getAttribute('iam.googleapis.com/modifiedGrantsByRole', []).hasOnly(['roles/container.defaultNodeServiceAccount'])
```

Le deployer ne peut ajouter ou retirer que des bindings de `roles/container.defaultNodeServiceAccount` : exactement ce dont `google_project_iam_member.gke_nodes_default` a besoin.

## Workload Identity Federation (CI vers GCP)

Défini dans `infra/access/main.tf` :

1. Pool `github` et provider OIDC `github-oidc`, issuer `https://token.actions.githubusercontent.com`.
2. Attribute mapping : `google.subject = assertion.sub`, `attribute.repository`, `attribute.environment`.
3. **Attribute condition** : `assertion.repository == "MathisZUCCHERO/KC_Serverless"`. Un token venant d'un autre repo est rejeté.
4. `gha-deployer` donne `roles/iam.workloadIdentityUser` uniquement à `principalSet://…/attribute.environment/<env>`. **Un job ne peut prendre l'identité du deployer d'un environnement que s'il déclare `environment: <env>`.**
5. Les workflows utilisent `google-github-actions/auth@v2` avec les variables d'environnement GitHub `WIF_PROVIDER` et `DEPLOYER_SA`. Aucune clé GCP n'est stockée dans GitHub (aucun secret de repo).

Les pools dev et prod sont dans des projets différents : un token accepté en dev ne donne rien en prod.

## Workload Identity (pods vers GCP)

- Le cluster a `workload_pool = <project>.svc.id.goog`, et les deux node pools utilisent `GKE_METADATA` : les pods ne peuvent pas lire les credentials de la SA du node via le metadata server.
- Seul ESO l'utilise aujourd'hui : la KSA `external-secrets/external-secrets` est annotée `iam.gke.io/gcp-service-account = kc-<env>-eso@…`.
- Les pods runners n'ont aucune identité GCP. Un workflow sur `kc-runners` qui a besoin de GCP doit s'authentifier par WIF, comme sur `ubuntu-latest`.

## Secrets : Secret Manager + ESO

- Un secret par projet : `arc-github-app-private-key` (réplication automatique), créé à la main. Une clé privée de la GitHub App par environnement.
- La clé ne passe jamais par Terraform : Terraform ne connaît que le **nom** du secret (`arc_private_key_secret_id`). Voir [ADR 0004](adr/0004-eso-instead-of-secret-in-state.fr.md).
- ESO construit le Secret Kubernetes `arc-github-app` (namespace `arc-runners`) et le rafraîchit toutes les heures : une clé tournée est prise en compte sans déploiement.
- L'App ID et l'installation ID de la GitHub App sont des identifiants publics, donc dans `<env>.tfvars`.

### Créer ou faire tourner la clé

1. GitHub > réglages de l'App > Private keys > Generate a private key (un `.pem` est téléchargé).
2. La stocker comme nouvelle version (créer le secret seulement la première fois) :
   ```powershell
   gcloud secrets create arc-github-app-private-key --replication-policy=automatic --project=kc-serverless-cloudnative-<env>
   gcloud secrets versions add arc-github-app-private-key --data-file=<chemin-du.pem> --project=kc-serverless-cloudnative-<env>
   ```
3. Supprimer le `.pem` local (`*.pem` est gitignoré, mais ne pas le garder), puis révoquer l'ancienne clé dans les réglages de l'App une fois qu'ESO a synchronisé (sous 1 h).

## Git et GitHub

- Commits signés obligatoires sur `main`, 1 review approuvée, checks requis (ruleset Protect Main).
- Les tags `v*` ne peuvent être créés ou supprimés que par les admins (ruleset Protect Release). Un tag déploie la prod : c'est la barrière de la prod.
- Les environnements GitHub `dev` et `prod` n'ont aucune règle de protection.
- Le `.gitignore` exclut states, plans, `*.tfvars` à secrets (`*.secret.tfvars`, `*.auto.tfvars`), clés (`*.pem`, `*.key`, `*-key.json`, `credentials*.json`…), kubeconfigs et fichiers `.env`.

## Public ou privé

| Élément | Exposition |
|---|---|
| Repo GitHub | **public** |
| Nodes GKE | privés (pas d'IP publique) ; sortie uniquement via Cloud NAT |
| Endpoint du control plane GKE | endpoint public, accès protégé par IAM Google + RBAC Kubernetes |
| IP du Cloud NAT | publiques, en sortie uniquement |
| Buckets de state | privés : uniform bucket-level access, public access prevention enforced, versionnés |
| Secret Manager | privé, IAM par secret |
| ARC | sortant uniquement : le listener interroge GitHub, rien n'écoute en entrée |

## Points ouverts pour l'équipe

- `docs/gitflow.md` disait le repo privé (GitHub Pro), mais il est **public**. Sur un repo public, les required reviewers d'environnement sont disponibles : la prod pourrait avoir un reviewer obligatoire en plus du ruleset de tags.
- **Runners self-hosted sur un repo public** : une PR depuis un fork peut ajouter un workflow avec `runs-on: kc-runners`. La politique d'approbation des PR de forks est `first_time_contributors` : seuls les nouveaux contributeurs doivent être approuvés. Options : approbation pour tous les collaborateurs extérieurs, ou repo privé.
- `roles/secretmanager.admin` sur le secret permet aussi au deployer de lire la clé. Seul `setIamPolicy` est nécessaire : un rôle custom serait plus étroit.
- La variable d'environnement GitHub `PROJECT_ID` existe mais aucun workflow ne l'utilise.
- Le réseau par défaut des deux projets (`default`, avec ses règles de firewall par défaut) n'est pas utilisé et n'est pas géré par Terraform.
