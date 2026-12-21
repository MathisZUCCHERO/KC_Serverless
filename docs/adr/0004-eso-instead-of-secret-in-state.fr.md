# ADR 0004 : External Secrets Operator plutôt qu'un secret dans le state Terraform

> English: [0004-eso-instead-of-secret-in-state.md](0004-eso-instead-of-secret-in-state.md)

- **Statut** : Acceptée
- **Date** : 2026-12-21

## Contexte

ARC a besoin de la clé privée de la GitHub App dans le cluster, sous forme de Secret Kubernetes. Tout ce que Terraform lit ou crée est écrit en clair dans le state (bucket GCS).

## Options étudiées

1. **Terraform lit la clé** (data source Secret Manager ou variable venant d'un secret GitHub) **et crée le Secret Kubernetes** : simple, mais la clé finit dans le state, et peut-être dans les logs ou variables de la CI.
2. **Créer le Secret Kubernetes à la main avec kubectl** : rien dans le state, mais perdu à chaque destroy et non reproductible.
3. **External Secrets Operator + Secret Manager + Workload Identity** : la clé reste dans Secret Manager ; un pod avec sa propre identité GCP la copie dans le cluster.

## Décision

ESO, installé par Terraform (`helm_release.eso`), avec la SA GCP `kc-<env>-eso` liée par Workload Identity et autorisée à lire **uniquement** `arc-github-app-private-key`. Le secret lui-même est créé à la main dans Secret Manager ; Terraform ne connaît que son nom.

## Conséquences

- **+** La clé n'est jamais dans Git, dans le state ou dans GitHub.
- **+** Rotation sans déploiement : `refreshInterval: 1h`.
- **+** Même modèle réutilisable pour les secrets de l'application.
- **−** Un composant de plus sur le pool system (3 petits pods).
- **−** Une étape manuelle par projet : créer le secret et sa première version avant le premier apply.
- **−** Le deployer a besoin d'un rôle sur le secret pour donner l'accès à ESO (donné à la main, voir security.fr.md).
