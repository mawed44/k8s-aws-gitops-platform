# Sauvegarde et restauration d'etcd (CronJob)

Le sujet demande un **CronJob qui répond à un vrai besoin opérationnel**. Ici,
il sauvegarde **etcd**.

## Pourquoi etcd ?

etcd est la base de données de Kubernetes. Elle contient **tout l'état du
cluster** : Deployments, Secrets, ConfigMaps, RBAC, certificats, état des
applications Argo CD…

| Situation | Sans sauvegarde | Avec sauvegarde |
|---|---|---|
| Mauvaise manipulation (suppression d'un namespace, d'un CRD…) | Il faut tout reconstruire depuis Git. Ce qui n'est **pas** dans Git est perdu : comptes Keycloak créés à la main, historique… | On revient à l'état d'il y a quelques heures |
| Corruption du disque de kube-1 | Cluster perdu | Restauration en quelques minutes |

GitOps permet déjà de redéployer la plateforme. La sauvegarde d'etcd couvre
**ce que Git ne contient pas**, et restaure plus vite qu'une reconstruction
complète.

---

## Fonctionnement

```
CronJob etcd-backup (12h30 et 20h30, heure de Paris) ─► Pod sur kube-1
   1. snapshot  etcdctl snapshot save   ← etcd (127.0.0.1:2379, certificat client)
   2. verify    etcdutl snapshot status  ← le fichier est-il lisible et cohérent ?
   3. store     gzip + horodatage + suppression des fichiers de plus de 7 jours
                     │
                     ▼
         PVC etcd-backups (EFS, StorageClass efs-retain)
         = /mnt/efs/etcd-backup-etcd-backups-<pv>/ sur chaque nœud
```

| Choix | Raison |
|---|---|
| **2 fois par jour, 12h30 et 20h30** | Les nœuds s'arrêtent à 21h : la sauvegarde de 20h30 capture la journée de travail |
| **`startingDeadlineSeconds: 3600`** | Un créneau manqué (cluster éteint) est rattrapé s'il date de moins d'une heure |
| **Snapshot vérifié** avant d'être conservé | Une sauvegarde illisible est pire que pas de sauvegarde : on croit être protégé |
| **Stockage sur l'EFS, `efs-retain`** | Hors des nœuds : survit à la perte de kube-1 et même à la suppression du cluster |
| **Conservation 7 jours** (`RETENTION_DAYS`) | Une sauvegarde fait environ 9 Mo compressée (41 Mo brute) : 14 fichiers ≈ 125 Mo, négligeable face au quota de 20 Go |
| **Image etcd officielle `3.6.8-0`** | Même version que le cluster (kubeadm 1.36), déjà présente sur kube-1 |
| **Alerte `EtcdBackupTooOld`** | Message Discord si aucune sauvegarde n'a réussi depuis 36 h |

### Sécurité : pourquoi ce Pod a des privilèges

- etcd n'écoute qu'en **local** sur kube-1 : le Pod utilise `hostNetwork`.
- etcd exige un **certificat client**, lisible par root uniquement : le Pod
  monte `/etc/kubernetes/pki/etcd` en lecture seule et tourne en root.

Ces privilèges sont limités au namespace `etcd-backup` (Pod Security
`privileged`). Chaque conteneur supprime toutes les capabilities Linux et
garde un système de fichiers en lecture seule.

Le namespace est aussi en mode `warn: baseline` : chaque création de pod
affiche `Warning: would violate PodSecurity "baseline"`. C'est **voulu** : les
privilèges restent visibles au lieu d'être accordés en silence.

### Test du 30/11/2026

```
Snapshot saved at /work/snapshot.db
|   HASH   | REVISION | TOTAL KEYS | TOTAL SIZE | VERSION |
| 5e634d26 |    26032 |       1159 |      41 MB |   3.6.0 |
Sauvegarde : /backup/etcd-snapshot-20261130-153414.db.gz (8.8M)
```

---

## Utilisation

```bash
# Lancer une sauvegarde tout de suite (démonstration)
kubectl -n etcd-backup create job --from=cronjob/etcd-backup manuel-$(date +%H%M)
kubectl -n etcd-backup logs -f job/manuel-<HHMM> --all-containers

# Historique des exécutions
kubectl -n etcd-backup get cronjob,jobs

# Fichiers sur l'EFS (depuis un nœud, via SSM)
ls -lh /mnt/efs/etcd-backup-etcd-backups-*/
```

---

## Restauration (sur kube-1, en root via SSM)

> À faire uniquement en cas de besoin réel. Le cluster revient à l'état de la
> sauvegarde : tout ce qui a changé depuis est perdu, puis Argo CD
> resynchronise ce qui est dans Git.
>
> **Procédure non encore testée sur ce cluster** : la répéter une fois avant
> la soutenance, par exemple juste avant une reconstruction prévue.

```bash
# 1. Choisir une sauvegarde et la décompresser
ls -lh /mnt/efs/etcd-backup-etcd-backups-*/
gunzip -c /mnt/efs/etcd-backup-etcd-backups-*/etcd-snapshot-AAAAMMJJ-HHMMSS.db.gz > /root/snapshot.db

# 2. Arrêter l'API server et etcd (pods statiques : il suffit de déplacer les manifestes)
mkdir -p /root/manifests-stop
mv /etc/kubernetes/manifests/*.yaml /root/manifests-stop/
sleep 30   # attendre l'arrêt des conteneurs (crictl ps)

# 3. Restaurer dans un nouveau dossier, avec l'outil de l'image etcd
ctr -n k8s.io run --rm \
  --mount type=bind,src=/root,dst=/root,options=rbind:rw \
  --mount type=bind,src=/var/lib,dst=/var/lib,options=rbind:rw \
  registry.k8s.io/etcd:3.6.8-0 etcd-restore \
  etcdutl snapshot restore /root/snapshot.db --data-dir /var/lib/etcd-restore

# 4. Remplacer les données d'etcd (en gardant l'ancien dossier)
mv /var/lib/etcd /var/lib/etcd-avant-restauration
mv /var/lib/etcd-restore /var/lib/etcd

# 5. Redémarrer le control plane
mv /root/manifests-stop/*.yaml /etc/kubernetes/manifests/
# 1 à 2 minutes plus tard :
kubectl get nodes && kubectl get pods -A
```

Si l'image n'est pas encore sur le nœud, `ctr -n k8s.io images pull
registry.k8s.io/etcd:3.6.8-0` la télécharge.

---

## Fichiers concernés

| Fichier | Contenu |
|---|---|
| `gitops/components/etcd-backup/base/cronjob.yaml` | Le CronJob (3 étapes) |
| `gitops/components/etcd-backup/base/storage.yaml` | Namespace `etcd-backup` + PVC sur l'EFS |
| `gitops/envs/lab/etcd-backup/` | Overlay lab : horaire et conservation à adapter ici |
| `gitops/apps/35-etcd-backup.yaml` | Application Argo CD |
| `gitops/components/monitoring-config/base/alerting-rules.yaml` | Alerte `EtcdBackupTooOld` |
