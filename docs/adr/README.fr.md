# Architecture Decision Records

> English: [README.md](README.md)

Public : contributeurs et évaluateur. Un ADR par décision déjà visible dans le code.
Format : contexte, options, décision, conséquences. Une nouvelle décision prend le numéro suivant ; une décision qui change donne un nouvel ADR qui remplace l'ancien.

| ADR | Décision | Date |
|---|---|---|
| [0001](0001-zonal-gke-cluster.fr.md) | Cluster GKE zonal | 2026-12-21 |
| [0002](0002-system-pool-e2-medium.fr.md) | `e2-medium` pour le pool system | 2026-12-21 |
| [0003](0003-spot-runners-autoscaled-from-zero.fr.md) | Pool runners Spot, autoscalé depuis 0 | 2026-12-21 |
| [0004](0004-eso-instead-of-secret-in-state.fr.md) | External Secrets Operator plutôt qu'un secret dans le state Terraform | 2026-12-21 |
| [0005](0005-local-helm-chart-for-eso-objects.fr.md) | Chart Helm local plutôt que `kubernetes_manifest` pour les objets ESO | 2026-12-21 |
| [0006](0006-deletion-protection-off.fr.md) | `deletion_protection = false` et `ignore_changes = [node_config]` sur le cluster | 2026-12-21 |
| [0007](0007-keyless-ci-with-wif.fr.md) | CI sans clé avec Workload Identity Federation | 2026-12-11 |
| [0008](0008-release-by-tag.fr.md) | Release par tag, prod protégée par un ruleset de tags | 2026-12-11 |
| [0009](0009-cluster-in-prod-only.fr.md) | GKE, ESO et ARC en prod uniquement (`enable_cluster`) | 2026-12-22 |
