# ADR 0006 : `deletion_protection = false` et `ignore_changes = [node_config]` sur le cluster

> English: [0006-deletion-protection-off.md](0006-deletion-protection-off.md)

- **Statut** : Acceptée
- **Date** : 2026-12-21

## Contexte

L'équipe détruit et recrée les environnements chaque jour pour économiser les crédits (`infra-down` / `infra-up`, `Terraform Destroy`). Le provider Google met `deletion_protection = true` par défaut sur les clusters. Par ailleurs, le `node_config` du cluster ne décrit que le pool par défaut temporaire, supprimé juste après la création (`remove_default_node_pool = true`).

## Options étudiées

1. **Garder `deletion_protection = true`** et le désactiver avant chaque destroy : un apply de plus, facile à oublier.
2. **`deletion_protection = false`** et compter sur nos propres garde-fous.
3. Pour `node_config` : le laisser tel quel (des plans qui veulent recréer le cluster) ou ignorer sa dérive.

## Décision

`deletion_protection = false` et `lifecycle { ignore_changes = [node_config] }` dans `gke.tf`.

## Conséquences

- **+** `terraform destroy` fonctionne en une étape.
- **+** Aucun plan ne recrée le cluster à cause du pool temporaire.
- **−** Terraform peut supprimer le cluster sans verrou supplémentaire. Garde-fous : `infra-up.ps1` s'arrête sur tout replace/delete sauf `-AllowReplace` ; `infra-down.ps1` exige `-Force` et de taper `prod` pour la prod ; `Terraform Destroy` exige de taper `destroy` ; la prod n'est appliquée que depuis un tag d'admin.
- **−** Un vrai changement du `node_config` du cluster est ignoré : les réglages des nodes vont dans les ressources `google_container_node_pool`.
