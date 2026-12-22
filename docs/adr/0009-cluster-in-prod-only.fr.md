# ADR 0009 : GKE, ESO et ARC en prod uniquement

> English: [0009-cluster-in-prod-only.md](0009-cluster-in-prod-only.md)

- **Statut** : Acceptée
- **Date** : 2026-12-22

## Contexte

Le cluster existe pour héberger les runners self-hosted (ARC), qui servent tout le repository : `github_repo_url` et les IDs de la GitHub App sont les mêmes dans `dev.tfvars` et `prod.tfvars`. Avec un cluster par environnement, les deux enregistreraient un scale set nommé `kc-runners` sur le même repository. Chaque cluster garde aussi un node `system` fixe, et le free tier GKE couvre un cluster zonal par compte de facturation (voir [coûts](../runbooks/costs.fr.md)).

## Options étudiées

1. **Un cluster par environnement** (code avant F3) : deux flottes de runners pour un seul repository, deux fois le coût fixe.
2. **Un cluster en prod uniquement**, derrière un booléen dans la même stack.

## Décision

Variable `enable_cluster` (bool, sans valeur par défaut : chaque `<env>.tfvars` la donne), `false` en dev et `true` en prod. Les 12 ressources de `gke.tf`, `eso.tf` et `arc.tf` qui forment le cluster et ce qui tourne dedans ont `count = var.enable_cluster ? 1 : 0`. Les APIs et le réseau restent dans les deux environnements. Le provider Helm utilise `try()` et l'output `cluster_name` utilise `one()`, pour que les deux fonctionnent sans cluster. `moved.tf` relie `X` à `X[0]` pour qu'un state existant ne soit pas recréé.

## Conséquences

- **+** Un seul cluster et une seule flotte de runners ; dev ne paie que le réseau.
- **+** Dev applique toujours en premier les changements de réseau et d'APIs, et `Plan (dev)` tourne toujours sur chaque PR.
- **−** Les changements du cluster, d'ESO et d'ARC sont appliqués en prod sans passage en dev. `Plan (dev)` ne les montre plus : lire `Plan (prod)`, ou lancer `terraform plan -var-file=dev.tfvars -var="enable_cluster=true"`.
- **−** Tester les runners demande que la prod soit allumée.
- Remplace la partie « chaque environnement a besoin d'un cluster GKE » de l'[ADR 0001](0001-zonal-gke-cluster.fr.md) ; le choix zonal reste valable.
