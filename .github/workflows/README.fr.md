# .github/workflows

> English: [README.md](README.md)

Workflows GitHub Actions. Les workflows Terraform travaillent sur `infra/foundation`, tournent sur `ubuntu-latest` et s'authentifient à GCP par WIF, avec les variables d'environnement GitHub `WIF_PROVIDER` et `DEPLOYER_SA`. Version de Terraform : `1.17.3` (`TF_VERSION`).

| Workflow | Fichier | Déclencheur | Ce qu'il fait |
|---|---|---|---|
| Terraform CI | `terraform-ci.yml` | pull request vers `main` | job `Format check` : `terraform fmt -check -recursive infra` ; puis jobs `Plan (dev)` et `Plan (prod)` en parallèle : `init`, `validate`, `plan -lock-timeout=5m` |
| Terraform Deploy | `terraform-deploy.yml` | push d'un tag `v*` | `Apply dev`, puis `Apply prod` seulement si dev a réussi (`apply -auto-approve`) |
| Terraform Destroy | `terraform-destroy.yml` | manuel (`workflow_dispatch`) | détruit l'env choisi (`dev` ou `prod`) seulement si l'input `confirm` vaut exactement `destroy` |
| Enable auto-merge | `auto-merge.yml` | PR ouverte, rouverte ou passée en ready for review | active l'auto-merge en squash + suppression de la branche, sauf sur les drafts |
| runner-smoke-test | `runner-smoke-test.yml` | manuel (`workflow_dispatch`) | lance N jobs parallèles (`sleep`) sur `kc-runners` ou `ubuntu-latest` pour tester ARC et l'autoscaling des nodes |

`Terraform Deploy` et `Terraform Destroy` partagent le groupe de concurrence `terraform-deploy` (`cancel-in-progress: false`) : ils ne tournent jamais en même temps, et un run en cours n'est jamais annulé.

## Utilisation

```powershell
gh workflow list
gh run list --limit 10
gh run view <run-id> --log-failed

# Détruire un environnement (prod : réfléchir deux fois)
gh workflow run terraform-destroy.yml -f env=dev -f confirm=destroy

# Test des runners, 3 jobs parallèles de 2 minutes
gh workflow run runner-smoke-test.yml -f runner=kc-runners -f jobs=3 -f duration=120
```

## Règles

- Les workflows qui gèrent la fondation (`terraform-*`) restent sur `ubuntu-latest` : voir [docs/runbooks/runners.fr.md](../../docs/runbooks/runners.fr.md).
- Un job qui a besoin de GCP doit déclarer `environment: dev` ou `environment: prod` : le binding WIF n'accepte que les tokens portant ce claim ([docs/security.fr.md](../../docs/security.fr.md#workload-identity-federation-ci-vers-gcp)).
- Lire les résultats de la CI sur une PR : [CONTRIBUTING.fr.md](../../CONTRIBUTING.fr.md#4-ce-que-fait-la-ci-sur-une-pr).
