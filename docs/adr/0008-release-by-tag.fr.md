# ADR 0008 : Release par tag, prod protégée par un ruleset de tags

> English: [0008-release-by-tag.md](0008-release-by-tag.md)

- **Statut** : Acceptée
- **Date** : 2026-12-11

## Contexte

Un merge sur `main` ne doit pas déployer la prod tout seul. On pensait les « required reviewers » d'environnement GitHub indisponibles (repo privé en GitHub Pro).

## Options étudiées

1. **Déployer à chaque merge sur `main`** : rapide, mais chaque merge arrive en prod.
2. **Tag + required reviewers d'environnement** : un humain approuve la prod.
3. **Tag `v*` réservé aux admins par un ruleset** : qui peut tagger décide qui peut déployer.

## Décision

Workflow `Terraform Deploy` sur `push` de tags `v*` : `Apply dev`, puis `Apply prod` si dev a réussi. Le ruleset `Protect Release` réserve la création et la suppression des tags `v*` aux admins du repo.

## Conséquences

- **+** La prod ne change que sur une release explicite et versionnée.
- **+** Dev est toujours appliqué d'abord : un changement cassé s'arrête avant la prod.
- **−** Une fois le tag poussé, la prod est appliquée sans autre approbation.
- **−** Le repo est maintenant **public**, donc les required reviewers d'environnement sont disponibles : cette décision peut être revue (voir security.fr.md).
