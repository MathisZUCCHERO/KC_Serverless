# Runbook : runners self-hosted (ARC)

> English: [runners.md](runners.md)

Public : contributeurs. Fonctionnement des runners : [architecture.fr.md](../architecture.fr.md#7-runners-self-hosted--actions-runner-controller).

## Règle d'or : les workflows foundation restent sur `ubuntu-latest`

`Terraform CI`, `Terraform Deploy` et `Terraform Destroy` créent, modifient et détruisent le cluster qui héberge `kc-runners`. S'ils tournaient sur `kc-runners` :

- cluster éteint, ils attendraient un runner à l'infini et ne pourraient jamais le rallumer ;
- `Terraform Destroy` supprimerait le node sur lequel il tourne, en plein job.

Ces workflows utilisent donc toujours `runs-on: ubuntu-latest`. Seuls les autres workflows peuvent utiliser `kc-runners`.

## Vérifier qu'ARC est en bonne santé

Les runners vivent en prod uniquement (dev n'a pas de cluster). Le cluster prod doit être démarré (CI sur un tag, ou `.\scripts\infra-up.ps1 -Env prod`) et kubectl pointé dessus : le script fait le `get-credentials`, sinon lancer `gcloud container clusters get-credentials kc-prod-gke --zone=europe-west1-b --project=kc-serverless-cloudnative-prod`.

```powershell
# Controller + listener, sur le pool system
kubectl get pods -n arc-systems -o wide

# Le scale set et ses runners
kubectl get autoscalingrunnersets -n arc-runners
kubectl get ephemeralrunners -n arc-runners

# Credentials de la GitHub App synchronisées par ESO (le statut doit être SecretSynced)
kubectl get externalsecret -n arc-runners
kubectl get secret arc-github-app -n arc-runners

# Nodes par pool
kubectl get nodes -L pool
```

Attendu au repos : un pod controller `arc-gha-rs-controller-…` et un pod listener `kc-runners-…-listener` dans `arc-systems`, tous deux sur un node `pool=system`, aucun pod runner, aucun node `runners`.

## Lancer le smoke test

Workflow `runner-smoke-test` (manuel). Inputs : `runner` (`kc-runners` ou `ubuntu-latest`), `jobs` (nombre de jobs parallèles, 1 par défaut), `duration` (secondes par job, 60 par défaut).

```powershell
gh workflow run runner-smoke-test.yml -f runner=kc-runners -f jobs=1 -f duration=60
gh run watch
```

Un workflow `workflow_dispatch` ne peut être lancé qu'une fois son fichier sur la branche par défaut : `runner-smoke-test` est sur `main` depuis la PR #3.

Suivre le scaling dans un second terminal :

```powershell
kubectl get nodes -L pool -w
kubectl get pods -n arc-runners -o wide -w
```

Avec `jobs=5` : des pods runners apparaissent, le pool `runners` monte à 3 nodes (2 runners par node, les 5e et 6e places sur le 3e node), puis redescend à 0 une fois les jobs finis et les nodes inactifs.

## Basculer de runner avec `vars.RUNNER`

> Pas encore implémenté (tâches C4 et F4). Aucun workflow ne lit `vars.RUNNER` et la variable n'existe pas.

Ce qui est prévu : les workflows hors foundation utilisent `runs-on: ${{ inputs.runner || vars.RUNNER || 'ubuntu-latest' }}`, `infra-down.ps1` met `RUNNER=ubuntu-latest` après un destroy, et `infra-up.ps1` met `RUNNER=kc-runners` une fois le scale set prêt. D'ici là, `runner-smoke-test` choisit son runner via son input `runner`.

## Symptôme → cause → commande

| Symptôme | Cause | Commande |
|---|---|---|
| Job bloqué sur « Waiting for a runner to pick up this job » | cluster éteint, ou listener arrêté | `kubectl get pods -n arc-systems` ; si le cluster est éteint : `.\scripts\infra-up.ps1 -Env prod`, ou relancer le job sur `ubuntu-latest` |
| Pareil, avec ARC en bonne santé | `runs-on` ne correspond pas au nom du scale set | le label doit être exactement `kc-runners` (nom de la release Helm) |
| Pod listener absent ou en crash | Secret `arc-github-app` absent ou faux | `kubectl describe externalsecret arc-github-app -n arc-runners`, puis `kubectl logs -n arc-systems deploy/arc-gha-rs-controller` |
| ExternalSecret non synchronisé (`SecretSyncedError`) | ESO ne peut pas lire Secret Manager : secret absent, aucune version, ou binding IAM manquant | `gcloud secrets versions list arc-github-app-private-key --project=kc-serverless-cloudnative-<env>`, `kubectl logs -n external-secrets deploy/external-secrets` |
| Pod runner longtemps Pending | pool à son max de 3 nodes, ou pas de capacité Spot dans la zone | `kubectl describe pod <pod-runner> -n arc-runners` (Events) |
| Job qui échoue en cours, node disparu | node Spot préempté | relancer le job (compromis Spot, voir [ADR 0003](../adr/0003-spot-runners-autoscaled-from-zero.fr.md)) |
| Node `runners` qui reste après les jobs | l'autoscaler attend avant de retirer un node inactif | attendre quelques minutes ; `kubectl get pods -n arc-runners` doit être vide |
