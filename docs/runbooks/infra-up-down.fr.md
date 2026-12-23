# Runbook : démarrer et arrêter un environnement

> English: [infra-up-down.md](infra-up-down.md)

Public : toute l'équipe. Scripts : `scripts/infra-up.ps1`, `scripts/infra-down.ps1` (helpers partagés dans `scripts/infra-common.ps1`). Ils ne travaillent que sur la stack `infra/foundation`. En dev elle ne contient que le réseau ; le cluster n'existe qu'en prod (`enable_cluster`).

**Règle : on démarre le matin, on arrête en partant.** Après `infra-down`, seul le bucket de state reste.

## Avant le premier lancement

```powershell
gcloud auth login
gcloud auth application-default login          # credentials utilisées par Terraform
gcloud components install gke-gcloud-auth-plugin
```

Requis dans le `PATH` : `terraform`, `gcloud`, et `kubectl` (pour `infra-up`).
Si une configuration gcloud nommée `dev` ou `prod` existe, les scripts l'activent. Dans tous les cas, ils règlent le projet et le quota project des ADC depuis `<env>.tfvars`.

## infra-up.ps1

```powershell
.\scripts\infra-up.ps1                    # dev, demande confirmation
.\scripts\infra-up.ps1 -AutoApprove       # dev, sans question (les remplacements restent bloqués)
.\scripts\infra-up.ps1 -Env prod          # prod (normalement fait par la CI)
```

| Option | Défaut | Effet |
|---|---|---|
| `-Env` / `-Environment` | `dev` | `dev` ou `prod` |
| `-AutoApprove` | off | pas de confirmation |
| `-AllowReplace` | off | accepte un plan qui remplace ou supprime des ressources |
| `-MaxRetries` | `3` | tentatives (1 à 10) |
| `-NodeReadyTimeoutSec` | `300` | temps d'attente des nodes Ready |

Ce qu'il fait :

1. Vérifie les outils et les Application Default Credentials, cible le projet de l'env.
2. `terraform init -reconfigure -backend-config=backends/<env>.hcl` (réessayé sur erreur transitoire), puis `terraform validate`.
3. `terraform plan -detailed-exitcode -out=tfplan` :
   - aucun changement : passe directement aux health checks ;
   - un **remplacement ou une suppression** : s'arrête, sauf `-AllowReplace` ;
   - sinon demande confirmation et applique **exactement ce plan**.
4. En cas d'échec : réessaie les erreurs transitoires (429, 5xx, timeouts, opération GKE en cours), répare un provider crashé, propose de libérer un lock orphelin **seulement s'il est à toi**. Chaque tentative refait un plan.
5. Si l'env a un cluster (prod) : `gcloud container clusters get-credentials`, attend que tous les nodes soient `Ready`, affiche `kubectl get nodes -L pool`, liste les pods Pending. En dev, `cluster_name` vaut `null` : le script affiche `No cluster_name output: skipping cluster checks.` et s'arrête là.

## infra-down.ps1

```powershell
.\scripts\infra-down.ps1                  # dev, demande confirmation
.\scripts\infra-down.ps1 -AutoApprove     # dev, sans question
.\scripts\infra-down.ps1 -Env prod -Force # prod : demande aussi de taper 'prod'
```

| Option | Défaut | Effet |
|---|---|---|
| `-Env` / `-Environment` | `dev` | `dev` ou `prod` |
| `-AutoApprove` | off | pas de question (ignoré pour la prod) |
| `-Force` | off | obligatoire pour la prod |
| `-MaxRetries` | `4` | tentatives (1 à 10) |

Ce qu'il fait :

1. Même preflight et même init.
2. `terraform plan -destroy`, liste ce qui sera détruit, demande une seule fois.
3. Détruit, avec retries : ressource encore utilisée (subnet en attente du nettoyage GKE) → attend 90 s ; erreurs transitoires → attend 60 s x tentative ; crash et lock gérés comme ci-dessus.
4. Vérifie : state Terraform vide, `gcloud container clusters list` vide, `gcloud compute instances list` vide, supprime le contexte kubectl mort.

Le bucket de state et les APIs activées restent (tous deux gratuits).

## Logs

Chaque lancement écrit un transcript dans `logs/infra-up-<env>-<horodatage>.log` ou `logs/infra-down-<env>-<horodatage>.log` (`logs/` est gitignoré). Le chemin est affiché au début.

## Symptôme → cause → commande

| Symptôme | Cause | Commande |
|---|---|---|
| `'kubectl' not found in PATH` | outil absent, ou terminal ouvert avant l'installation | l'installer, relancer le terminal |
| `No Application Default Credentials` | ADC jamais créées ou expirées | `gcloud auth application-default login` |
| `The plan destroys or replaces resources. Stopping` | le plan contient un replace/delete | lire le plan ; si c'est voulu : `.\scripts\infra-up.ps1 -AllowReplace`. Voir [dépannage Terraform](terraform-troubleshooting.fr.md#le-plan-veut-recréer-le-cluster) |
| `get-credentials failed` | `gke-gcloud-auth-plugin` absent | `gcloud components install gke-gcloud-auth-plugin` |
| `Pending pod(s): the system pool may be too small` | des pods ne tiennent pas sur le node system | `kubectl get pods -A --field-selector=status.phase=Pending`, puis `kubectl describe pod <nom> -n <ns>` |
| `The lock belongs to someone else` | un coéquipier ou la CI fait tourner Terraform sur cet env | attendre, ou lui demander. Jamais de force-unlock |
| `GKE cluster(s) still present` / `VM(s) still present` après down | le destroy n'est pas allé au bout | relancer `.\scripts\infra-down.ps1`, puis vérifier la console |
| `terraform apply failed ... Partial changes may exist` | erreur non réessayable pendant l'apply | corriger la cause, relancer : Terraform reprend depuis le state |
