# ADR 0003 : Pool runners Spot, autoscalé depuis 0

> English: [0003-spot-runners-autoscaled-from-zero.md](0003-spot-runners-autoscaled-from-zero.md)

- **Statut** : Acceptée
- **Date** : 2026-12-21

## Contexte

La charge CI arrive par vagues et est nulle la plupart du temps. Les nodes runners ne doivent rien coûter quand aucun job ne tourne, et une vague ne doit pas brûler les crédits.

## Options étudiées

1. **Runners GitHub uniquement** : aucune infra, mais le sujet demande des runners self-hosted.
2. **Pool on-demand fixe** : toujours prêt, payé 24 h/24.
3. **Pool on-demand autoscalé 0..N** : aucun coût au repos, plein tarif à l'usage.
4. **Pool Spot autoscalé 0..N** : aucun coût au repos, bien moins cher à l'usage, nodes préemptibles.

## Décision

Pool `runners` : `e2-standard-2`, `spot = true`, autoscaling `min_node_count = 0`, `max_node_count = 3`, taint `workload=runners:NoSchedule`. Scale set : `minRunners = 0`, `maxRunners = 6`, requests des runners `800m` CPU / `2Gi`, donc 2 runners par node, et un 3e runner Pending déclenche un nouveau node. Profil de cluster `OPTIMIZE_UTILIZATION` pour retirer plus vite les nodes inactifs.

## Conséquences

- **+** Coût runners nul quand aucun job ne tourne.
- **+** Plafond dur : au plus 3 nodes et 6 jobs parallèles, ce qui protège les crédits.
- **−** Le premier job après une période calme attend la création d'un node.
- **−** Un node Spot peut être préempté pendant un job : il faut relancer le job.
- **−** Au-delà de 6 jobs parallèles, les jobs attendent dans la file.
