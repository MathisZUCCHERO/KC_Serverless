# ADR 0005 : Chart Helm local plutôt que `kubernetes_manifest` pour les objets ESO

> English: [0005-local-helm-chart-for-eso-objects.md](0005-local-helm-chart-for-eso-objects.md)

- **Statut** : Acceptée
- **Date** : 2026-12-21

## Contexte

Le `ClusterSecretStore` et l'`ExternalSecret` sont des custom resources dont les CRDs sont installées par le chart ESO, dans le même apply qui crée le cluster. La stack doit fonctionner depuis un environnement vide en un seul `apply` (`infra-up` / `infra-down` quotidiens).

## Options étudiées

1. **`kubernetes_manifest`** (provider Kubernetes) : exige un cluster joignable et des CRDs existantes **au moment du plan**, donc le plan échoue sur un environnement vide.
2. **Provider kubectl tiers** : fonctionne à l'apply, mais ajoute un provider hors HashiCorp.
3. **Petit chart Helm local déployé par `helm_release`** : rendu et appliqué à l'apply, après les `depends_on`.

## Décision

Chart `infra/foundation/charts/arc-github-secret` (version `0.1.0`) avec deux templates, déployé par `helm_release.arc_github_secret` après `helm_release.eso` et le binding IAM. Les valeurs viennent des tfvars (`projectId`, `appId`, `installationId`, `privateKeySecret`, `targetSecretName`).

## Conséquences

- **+** Un seul `apply` depuis zéro, avec uniquement le provider Helm.
- **+** Les objets sont du YAML versionné, lisible et vérifiable (`helm lint`).
- **−** Le plan montre les valeurs modifiées, pas un diff détaillé des manifests rendus.
- **−** Monter la `version` du chart quand ses templates changent.
