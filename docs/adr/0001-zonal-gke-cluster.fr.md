# ADR 0001 : Cluster GKE zonal

> English: [0001-zonal-gke-cluster.md](0001-zonal-gke-cluster.md)

- **Statut** : Acceptée
- **Date** : 2026-12-21

## Contexte

Chaque environnement a besoin d'un cluster GKE pour héberger les runners self-hosted (ARC). Le projet tourne sur des crédits gratuits, et l'équipe doit montrer l'autoscaling de nodes avec des node pools explicites (tâche F2).

## Options étudiées

1. **Cluster régional** : control plane répliqué sur 3 zones. Chaque node pool est répliqué dans chaque zone : le node `system` fixe coûterait 3 fois plus.
2. **Autopilot** : pas de node pool à gérer, donc on perd le pool `runners` dédié, son taint, les nodes Spot et la démo de 0 à 3 nodes.
3. **Cluster Standard zonal** : une zone, node pools explicites.

## Décision

Cluster Standard zonal dans `var.zone` (`europe-west1-b` en dev et en prod) : `location = var.zone` dans `gke.tf`.

## Conséquences

- **+** Un node par pool au lieu d'un par zone.
- **+** Le free tier GKE couvre un cluster zonal par compte de facturation.
- **−** Le control plane n'est pas hautement disponible : pendant un upgrade ou une panne de zone, l'API Kubernetes et les runners peuvent être indisponibles. Acceptable pour de la CI et un projet d'école.
- **−** Changer de zone recrée le cluster.
