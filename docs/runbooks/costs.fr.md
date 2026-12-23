# Runbook : coûts

> English: [costs.md](costs.md)

Public : toute l'équipe. Le projet tourne sur des crédits gratuits : le but est de ne payer que pendant qu'on travaille.

## Ce qui coûte

| Ressource | Quand ça coûte | Notes |
|---|---|---|
| Frais de gestion du cluster GKE | tant que le cluster existe | Google offre un free tier pour un cluster zonal par compte de facturation, voir [tarifs GKE](https://cloud.google.com/kubernetes-engine/pricing). Seule la prod a un cluster (`enable_cluster`) |
| Node `system` : 1 x `e2-medium` + 30 GB `pd-standard` | tant que le cluster existe | fixe, toujours allumé |
| Nodes `runners` : `e2-standard-2` **Spot** + 50 GB `pd-standard` | uniquement pendant des jobs CI sur `kc-runners` | 0 node au repos, 3 max |
| Cloud NAT | tant que le NAT existe, plus le trafic traité | logs limités aux erreurs |
| Google Managed Prometheus | par échantillon de métrique ingéré | activé sur le cluster |
| Cloud Logging | au-delà de la part gratuite | |
| Bucket de state (GCS), Secret Manager | toujours | quasi nul |

Les lignes GKE (cluster, nodes, Managed Prometheus) ne concernent que la prod. Dev ne contient que le réseau : Cloud NAT est son coût principal.

Les prix changent : utiliser le [Google Cloud pricing calculator](https://cloud.google.com/products/calculator) plutôt que des chiffres figés dans cette page.

## Budgets

Créés à la main dans le compte de facturation (pas encore dans Terraform, prévu dans la tâche C1) :

| Budget | Portée | Montant | Crédits | Alertes |
|---|---|---|---|---|
| `kc-dev-budget` | projet dev | 30 EUR | **exclus** | 50 %, 90 %, 100 % de la dépense réelle, 100 % de la prévision |
| `kc-prod-budget` | projet prod | 30 EUR | **exclus** | 50 %, 90 %, 100 % de la dépense réelle, 100 % de la prévision |

Les crédits sont exclus volontairement : en les incluant, la dépense reste à 0 et les alertes ne se déclenchent jamais. Ces budgets montrent donc la **consommation réelle**, même quand les crédits la paient.

Un budget ne fait qu'alerter : il n'arrête jamais de ressource. Arrêter, c'est notre travail.

## Quand détruire

- **Chaque soir / fin de session de travail** : `.\scripts\infra-down.ps1` (dev). Il vérifie qu'il ne reste ni cluster ni VM.
- **Prod** : dès qu'elle n'est plus utile (après une démo ou un test), avec le workflow `Terraform Destroy` (`env = prod`, `confirm = destroy`) ou `.\scripts\infra-down.ps1 -Env prod -Force`.
- **À la réception d'une alerte budget** : vérifier ce qui tourne (ci-dessous), puis détruire ce qui n'est pas utile.

## Vérifier ce qui tourne

```powershell
gcloud container clusters list --project=kc-serverless-cloudnative-dev
gcloud compute instances list --project=kc-serverless-cloudnative-dev
gcloud compute routers list --project=kc-serverless-cloudnative-dev
```

Mêmes commandes avec `kc-serverless-cloudnative-prod`. Tout est vide = seul le bucket de state est facturé.

## Symptôme → cause → commande

| Symptôme | Cause | Commande |
|---|---|---|
| Alerte budget à 50 % en début de mois | environnement laissé allumé la nuit | `.\scripts\infra-down.ps1 -Env <env>` (prod : ajouter `-Force`) |
| Nodes `runners` toujours présents | un pod runner est bloqué, ou les jobs s'enchaînent | `kubectl get pods -n arc-runners`, annuler les runs avec `gh run cancel <run-id>` |
| VMs restantes après `infra-down` | destroy pas terminé | relancer `.\scripts\infra-down.ps1`, lire la section `Verification` de sa sortie |
