# scripts

> English: [README.md](README.md)

Scripts PowerShell pour démarrer et arrêter un environnement en sécurité, afin que l'équipe ne paie que pendant qu'elle travaille.

| Fichier | Rôle |
|---|---|
| `infra-up.ps1` | init, validate, plan, apply protégé de `infra/foundation`, puis credentials kubectl et health checks du cluster (prod uniquement : dev n'a pas de cluster) |
| `infra-down.ps1` | plan -destroy, destroy confirmé avec retries, puis vérifie qu'il ne reste rien de facturable |
| `infra-common.ps1` | helpers partagés, dot-sourcés par les deux scripts (pas fait pour être lancé seul) |

## Utilisation

```powershell
.\scripts\infra-up.ps1                      # dev
.\scripts\infra-up.ps1 -AutoApprove         # dev, sans question
.\scripts\infra-down.ps1                    # dev
.\scripts\infra-down.ps1 -Env prod -Force   # prod
```

Toutes les options, ce que vérifie chaque étape et les erreurs courantes : [docs/runbooks/infra-up-down.fr.md](../docs/runbooks/infra-up-down.fr.md).

## Notes pour les contributeurs

- Garder les fichiers **en ASCII uniquement** : Windows PowerShell 5.1 lit les fichiers sans BOM en ANSI.
- Les commandes natives passent par `Invoke-Native`, qui affiche la sortie et la renvoie, pour que les erreurs soient classées par `Get-TfErrorKind` (`Crash`, `Lock`, `InUse`, `Transient`, `Fatal`).
- Chaque lancement écrit un transcript dans `logs/` (gitignoré).
