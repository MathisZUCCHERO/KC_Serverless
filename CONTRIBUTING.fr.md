# Contribuer

> English: [CONTRIBUTING.md](CONTRIBUTING.md)

Public : toute personne qui pousse du code sur ce repo.

## 1. GitFlow

- `main` est protégée et reflète ce qui est déployé. Aucun push direct possible.
- On travaille sur une branche courte, une par changement : `feature/<sujet>` (exemples existants : `feature/c02-vpc-subnet-backend`, `feature/c03-cicd`, `feature/c04-kube`) ou `docs/<sujet>`.
- Tout changement arrive sur `main` par une pull request.
- Une release est un tag `vX.Y.Z` (semver) sur `main`. Il déploie dev, puis prod.

### Ce que GitHub impose

Ruleset **Protect Main** (branche par défaut) :

- pas de suppression, pas de force-push ;
- pull request avec **1 review approuvée** ;
- **commits signés** obligatoires ;
- status checks requis : `Format check`, `Plan (dev)`, `Plan (prod)`.

Ruleset **Protect Release** (tags `refs/tags/v*`) : créer ou supprimer un tag `v*` est réservé aux admins du repo.
Raison donnée à la mise en place : sur un repo privé en GitHub Pro, les « required reviewers » d'environnement ne sont pas disponibles, donc la prod est protégée en limitant qui peut tagger. Le repo est aujourd'hui **public**, ce qui rend les reviewers d'environnement disponibles : voir [security.fr.md](docs/security.fr.md#points-ouverts-pour-léquipe).

### Auto-merge

Le workflow `Enable auto-merge` active l'**auto-merge en squash** (et la suppression de la branche) sur chaque PR non-draft dès son ouverture.
La PR se merge toute seule dès qu'elle est approuvée et que les checks sont verts.
**Si ta PR n'est pas prête, ouvre-la en draft** (`gh pr create --draft`).

## 2. Commits

### Conventional Commits

`<type>(<scope>): <résumé>`, par exemple (tirés de l'historique) :

```text
feat(foundation): add VPC, subnet and GCS remote backend
feat(arc): add ARC controller and runner scale set configurations with smoke test workflow
style(foundation): terraform fmt
chore: bootstrap repository
docs(readme): add root README
```

Types courants : `feat`, `fix`, `docs`, `style`, `refactor`, `chore`, `ci`.
Les commentaires dans le code sont en anglais.

### Commits signés (GPG) sous Windows

1. Installer GnuPG (par exemple Gpg4win) ou utiliser celui fourni avec Git for Windows.
2. Créer une clé, avec l'e-mail de ton compte GitHub :
   ```powershell
   gpg --full-generate-key
   ```
3. Trouver l'ID de la clé (la partie après `rsa4096/` ou `ed25519/` sur la ligne `sec`) :
   ```powershell
   gpg --list-secret-keys --keyid-format=long
   ```
4. Ajouter la clé publique sur GitHub (Settings > SSH and GPG keys > New GPG key) :
   ```powershell
   gpg --armor --export <KEY_ID>
   ```
5. Configurer Git :
   ```powershell
   git config --global user.signingkey <KEY_ID>
   git config --global commit.gpgsign true
   git config --global tag.gpgsign true
   # Seulement si Git ne trouve pas gpg : lui donner le gpg.exe installé
   where.exe gpg
   git config --global gpg.program "<chemin complet affiché par where.exe>"
   ```
6. Vérifier : `git log --show-signature -1` doit afficher `Good signature`, et GitHub doit afficher **Verified**.

Ne jamais commiter la clé privée exportée : `*.gpg` et `*.asc` sont déjà dans le `.gitignore`.

## 3. Avant de pousser

Depuis la racine du repo :

```powershell
# Formatage (la CI lance : terraform fmt -check -recursive infra)
terraform fmt -recursive infra

# Validate + plan de la stack foundation sur le bon environnement
cd infra/foundation
terraform init -reconfigure -backend-config=backends/dev.hcl
terraform validate
terraform plan -var-file=dev.tfvars

# Si tu as modifié le chart local
helm lint charts/arc-github-secret
```

- Toujours associer `backends/<env>.hcl` et `<env>.tfvars`. Utiliser `-reconfigure` (jamais `-migrate-state`) pour changer d'environnement : voir [dépannage Terraform](docs/runbooks/terraform-troubleshooting.fr.md).
- Lire le plan. Toute ligne `must be replaced` / `destroy` doit être expliquée dans la PR.
- La prod est normalement appliquée par la CI sur un tag. `.\scripts\infra-up.ps1 -Env prod` existe, mais seulement pour les exceptions.

La stack `infra/access` n'a pas de workflow. Elle est appliquée à la main par un owner du projet (`terraform init -backend-config=backends/<env>.hcl`, puis `terraform plan/apply -var-file=<env>.tfvars`).

## 4. Ce que fait la CI sur une PR

Workflow `Terraform CI` (`.github/workflows/terraform-ci.yml`), sur chaque PR vers `main` :

| Check | Ce qu'il lance | S'il échoue |
|---|---|---|
| `Format check` | `terraform fmt -check -recursive infra` | lancer `terraform fmt -recursive infra` et pousser |
| `Plan (dev)` / `Plan (prod)` | auth WIF en tant que `gha-deployer` de l'env, puis dans `infra/foundation` : `init -backend-config=backends/<env>.hcl`, `validate`, `plan -lock-timeout=5m -var-file=<env>.tfvars` | ouvrir le log du job ; l'erreur est dans l'étape en échec |

- Les deux plans tournent en parallèle (`fail-fast: false`) : l'échec d'un env ne masque pas l'autre.
- Le plan n'est visible que dans le log du job (onglet Checks > `Plan (<env>)` > étape `terraform plan`). Il n'est pas encore posté en commentaire de PR.
- Seule `infra/foundation` est planifiée. Les changements de `infra/access` ne sont pas vérifiés par la CI.
- `Plan (<env>)` attend jusqu'à 5 min le lock du state. Si quelqu'un applique le même env, le job peut échouer sur le lock : le relancer plus tard.

Voir [.github/workflows/README.fr.md](.github/workflows/README.fr.md) pour tous les workflows.

## 5. Release

```powershell
git switch main
git pull
git tag -s v0.2.0 -m "v0.2.0"
git push origin v0.2.0
```

Réservé aux admins (ruleset Protect Release). Le workflow `Terraform Deploy` applique dev, puis prod si dev a réussi. Deux déploiements ne tournent jamais en même temps (`concurrency: terraform-deploy`).

## 6. Definition of Done

Un changement est terminé quand :

- [ ] il est sur une branche, avec des Conventional Commits signés ;
- [ ] `terraform fmt -recursive infra` ne change rien et `terraform validate` passe ;
- [ ] le plan a été lu sur dev **et** prod, et chaque replace/destroy est expliqué dans la PR ;
- [ ] la CI est verte (`Format check`, `Plan (dev)`, `Plan (prod)`) et un coéquipier a approuvé ;
- [ ] les docs qui décrivent le code modifié sont à jour (README, architecture, security, runbooks, ADR si une décision a été prise), en `.md` et en `.fr.md` ;
- [ ] aucun secret, aucune clé ni aucun fichier de state n'est commité ;
- [ ] si tu as démarré un environnement pour tester, tu l'as arrêté (`.\scripts\infra-down.ps1`).
