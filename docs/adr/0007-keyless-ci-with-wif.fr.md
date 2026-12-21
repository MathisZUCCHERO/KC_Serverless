# ADR 0007 : CI sans clé avec Workload Identity Federation

> English: [0007-keyless-ci-with-wif.md](0007-keyless-ci-with-wif.md)

- **Statut** : Acceptée
- **Date** : 2026-12-11

## Contexte

GitHub Actions doit lancer Terraform sur GCP pour dev et prod. Une clé JSON de service account stockée dans GitHub n'expire jamais et peut fuiter.

## Options étudiées

1. **Clé JSON de SA dans un secret GitHub** : simple, mais un credential longue durée à protéger et à faire tourner.
2. **Workload Identity Federation** : le token OIDC de GitHub est échangé contre un token court du SA de déploiement.

## Décision

Dans `infra/access`, par projet : pool `github`, provider OIDC `github-oidc` avec `attribute_condition` sur le repo, SA `gha-deployer`, et `roles/iam.workloadIdentityUser` donné uniquement à `attribute.environment/<env>`. Les workflows utilisent `google-github-actions/auth@v2` avec les variables d'environnement `WIF_PROVIDER` et `DEPLOYER_SA`.

## Conséquences

- **+** Aucune clé à stocker, à fuiter ou à faire tourner ; aucun secret de repo n'existe.
- **+** Un job ne peut agir que sur l'environnement qu'il déclare (`environment: <env>`), et seulement depuis ce repo.
- **−** Chaque job qui a besoin de GCP doit déclarer `environment:`.
- **−** La stack `access` est appliquée à la main, et une partie des rôles du deployer est encore donnée hors Terraform.
