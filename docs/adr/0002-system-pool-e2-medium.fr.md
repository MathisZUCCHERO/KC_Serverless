# ADR 0002 : `e2-medium` pour le pool system

> English: [0002-system-pool-e2-medium.md](0002-system-pool-e2-medium.md)

- **Statut** : Acceptée
- **Date** : 2026-12-21

## Contexte

Le pool `system` est un node fixe toujours allumé. Il héberge les pods système GKE, ESO (controller, webhook, cert controller) et le controller et le listener ARC. Sa taille fixe le coût de base de chaque environnement.

## Options étudiées

1. **Type de machine plus petit** : moins cher. Mesuré : même avec le driver CSI Filestore désactivé (`gcp_filestore_csi_driver_config.enabled = false`), le node utilisait **72 %** de sa mémoire, ce qui laisse peu de marge avant des évictions ou des pods tués (OOM).
2. **`e2-medium`** : les mêmes workloads utilisent **42 %** de la mémoire.
3. **Deux petits nodes** : plus de coût fixe et plus de pods système.

## Décision

`machine_type = "e2-medium"` pour le pool `system`, toujours un seul node (`node_count = 1`). Requests explicites et petites sur les pods ESO et ARC.

## Conséquences

- **+** Marge mémoire : les pods système ne sont ni évincés ni tués, et il reste de la place pour les prochains composants.
- **−** Coût fixe un peu plus élevé, accepté.
- **−** Le commentaire à côté de `machine_type` dans `gke.tf` (« bump to e2-medium if pods stay Pending ») est obsolète : le pool est déjà en `e2-medium`.
