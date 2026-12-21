# Runbook : dépannage Terraform

> English: [terraform-troubleshooting.md](terraform-troubleshooting.md)

Public : contributeurs. Commandes à lancer depuis `infra/foundation` sauf mention contraire.

## State lock

**Symptôme** : `Error acquiring the state lock`, avec `ID`, `Who`, `Operation`.

**Cause** : un autre run Terraform tient le lock du state GCS (coéquipier, CI, ou un de tes runs qui a crashé ou a été interrompu).

**Commande** :

1. Lire `Who`. Si c'est un coéquipier ou la CI (`runner@…`), **attendre**. Les jobs CI utilisent `-lock-timeout=5m`.
2. Seulement si le lock est à toi et qu'aucun de tes processus Terraform ne tourne encore :
   ```powershell
   Get-Process terraform* -ErrorAction SilentlyContinue   # ne doit rien renvoyer
   terraform force-unlock <LOCK_ID>
   ```
`infra-up.ps1` / `infra-down.ps1` font cette vérification pour toi : ils ne proposent `force-unlock` que si `Who` contient le nom de ton ordinateur, et demandent toujours avant.

## Crash du provider

**Symptôme** : `TERRAFORM CRASH`, `panic:` ou `Plugin did not respond`.

**Cause** : le processus du provider est mort (souvent après un run interrompu), ou un téléchargement de provider est corrompu.

**Commande** (ce que les scripts font automatiquement) :

```powershell
Get-Process 'terraform-provider-*' -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-Item -Recurse -Force .terraform\providers
terraform init -input=false -backend-config=backends/dev.hcl
```

Puis vérifier le lock (ci-dessus) : un crash peut en laisser un.

## `-reconfigure` contre `-migrate-state`

**Symptôme** : `Backend configuration changed` après être passé de `backends/dev.hcl` à `backends/prod.hcl`.

**Cause** : `.terraform/` garde en mémoire le dernier backend utilisé.

**Commande** : toujours

```powershell
terraform init -reconfigure -backend-config=backends/prod.hcl
```

`-reconfigure` oublie l'ancien backend et lit le state du nouveau. **Ne jamais répondre « yes » à une copie de state et ne jamais utiliser `-migrate-state` pour changer d'env** : cela copierait le state de dev dans le bucket de prod, et le prochain apply en prod agirait sur les ressources de dev.

Après le changement, toujours utiliser le `-var-file=<env>.tfvars` correspondant.

## Le plan veut recréer le cluster

**Symptôme** : `google_container_cluster.main must be replaced`, souvent avec `# forces replacement` sur un attribut de `node_config`.

**Cause** : sur le cluster, `node_config` ne décrit que le pool par défaut temporaire, supprimé juste après la création. Sans précaution, GKE renvoie une valeur différente et Terraform veut recréer tout le cluster.

**Correctif en place** : `lifecycle { ignore_changes = [node_config] }` dans `gke.tf`. Voir [ADR 0006](../adr/0006-deletion-protection-off.fr.md).

**Si ça arrive quand même** :

1. Trouver l'attribut marqué `# forces replacement` dans le plan.
2. Si c'est un vrai changement (zone, réseau, paramètres du cluster privé…), la recréation est normale : la planifier, lancer `.\scripts\infra-up.ps1 -AllowReplace` d'abord sur dev.
3. Si c'est du bruit de GKE, ajouter cet attribut à `ignore_changes` dans une PR et expliquer pourquoi.

`infra-up.ps1` s'arrête sur tout replace/delete : cela n'arrive donc jamais par surprise via le script.

## `fmt` échoue en CI

**Symptôme** : le job `Format check` échoue sur `terraform fmt -check -recursive infra`.

**Commande** (depuis la racine du repo) :

```powershell
terraform fmt -recursive infra
git add infra
git commit -S -m "style(foundation): terraform fmt"
git push
```

Utiliser la même version majeure de Terraform que la CI (`1.17.3`), pour que les deux formatent pareil.

## Le destroy échoue : ressource utilisée

**Symptôme** : `resourceInUseByAnotherResource` / `is already being used by` sur le subnet ou le VPC.

**Cause** : GKE nettoie encore ses propres ressources après la suppression du cluster.

**Commande** : attendre quelques minutes et relancer `.\scripts\infra-down.ps1` (le script attend déjà 90 s et réessaie).

## Le plan CI échoue avec permission denied

**Symptôme** : `Error 403` / `Permission ... denied` dans `Plan (<env>)` ou `Apply <env>`.

**Cause** : le code utilise un type de ressource pour lequel la SA `gha-deployer` n'a aucun rôle. Plusieurs de ses rôles ont été donnés à la main (voir [security.fr.md](../security.fr.md#identités)).

**Commande** (lecture seule, pour voir ce que le deployer possède) :

```powershell
gcloud projects get-iam-policy kc-serverless-cloudnative-dev --flatten="bindings[].members" --filter="bindings.members:gha-deployer@" --format="table(bindings.role,bindings.condition.title)"
```

Ajouter un rôle est un changement de sécurité : en discuter dans la PR et le noter dans `docs/security.md`.
