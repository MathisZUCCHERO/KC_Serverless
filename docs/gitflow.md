# GitFlow

- `main` : protégée, reflète ce qui est déployé. Aucun push direct.
- `feature/<sujet>` : une branche courte par changement.
- Pull Request obligatoire vers `main` : CI verte (fmt, validate, plan dev + prod) + 1 review.
- Commits et tags signés (GPG).
- Release = tag `vX.Y.Z` (semver) → déploiement automatique dev puis prod.
- Destroy : workflow manuel (workflow_dispatch) par environnement.
- Protection prod : les "required reviewers" d'environnement ne sont pas disponibles
  sur un repo privé en GitHub Pro → la création des tags `v*` est restreinte aux admins
  via un tag ruleset.
