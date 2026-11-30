# Reconstruire le cluster de zéro

Le sujet demande de **provisionner un cluster neuf avec Ansible pendant la
soutenance**. Cette page explique comment le faire, et ce qui est fait
automatiquement.

Les machines EC2, l'IP publique (EIP) et le disque EFS ne bougent pas : ils sont
gérés par Terraform. Seul **Kubernetes** est détruit puis recréé.

---

## Le problème à résoudre

Tous les mots de passe de la plateforme sont dans Git sous forme
**chiffrée** (Sealed Secrets). Seule la **clé privée** du cluster peut les
déchiffrer.

Un cluster neuf génère une **nouvelle** clé : sans précaution, il ne pourrait
plus lire aucun secret du dépôt. Keycloak, dex, Grafana, Headlamp et le SSO
d'Argo CD tomberaient en panne.

**Solution :** la clé est sauvegardée hors de Git, sur le poste de
l'administrateur. Ansible la **réinjecte dans le nouveau cluster avant**
qu'Argo CD ne déploie quoi que ce soit.

Les certificats HTTPS sont sauvegardés et restaurés de la même manière.
Let's Encrypt n'accepte que **5 certificats identiques par semaine** : sans
cette sauvegarde, plusieurs reconstructions dans la semaine (tests,
répétition, soutenance) finiraient par être refusées.

```
 Ancien cluster                    Poste admin (WSL)                 Nouveau cluster
 ──────────────                    ─────────────────                 ───────────────
 clé Sealed Secrets ──backup──►  ~/kube-secrets-backup/  ──Ansible──► clé restaurée
 certificats TLS    ──script──►  (hors Git, chmod 600)   (rôle      ► certificats restaurés
                                                         platform_      │
                                                         restore)       ▼
                                                                 Argo CD déploie Git :
                                                                 les SealedSecrets
                                                                 sont déchiffrés ✔
```

---

## Procédure

### 1. Sauvegarder (sur le cluster actuel)

```bash
./scripts/k8s-tunnel.sh                  # terminal 1
./scripts/backup-sealed-secrets-key.sh   # terminal 2
```

Le script crée deux fichiers dans `~/kube-secrets-backup/` :

- `sealed-secrets-master-<date>.yaml` : la clé, **indispensable** ;
- `tls-certificates-<date>.yaml` : les certificats HTTPS, **recommandé**.

### 2. Détruire le cluster

```bash
cd ansible
ansible-playbook playbooks/00-reset-cluster.yml   # taper RESET pour confirmer
```

Pour chaque nœud, le playbook :

1. lance `kubeadm reset` ;
2. supprime les restes : réseau des pods (CNI), données etcd, kubeconfig ;
3. **redémarre** le nœud, pour remettre à zéro les règles réseau et Cilium.

Il refuse de s'exécuter si aucune sauvegarde de la clé n'existe.

### 3. Reconstruire (une seule commande)

```bash
ansible-playbook playbooks/site.yml
```

| Étape | Playbook | Ce qui se passe |
|---|---|---|
| 1 | `01-prepare-nodes.yml` | Système, containerd, kubeadm/kubelet/kubectl sur les 3 nœuds |
| 2 | `02-create-cluster.yml` | `kubeadm init` sur kube-1 (OIDC de l'API inclus), `join` des workers, Cilium |
| 3 | `04-bootstrap-argocd.yml` | **Restauration de la clé et des certificats**, installation d'Argo CD, puis attente que les 14 applications soient *Synced/Healthy* |
| 4 | `03-fetch-kubeconfig.yml` | Kubeconfig admin copié sur le poste, contexte OIDC `kube-lab-oidc` recréé |

Durée mesurée le 30/11/2026 : **10 min 47 s** (`time ansible-playbook
playbooks/site.yml`), avec les images déjà en cache sur les nœuds. Prévoir
environ 15 minutes en démonstration.

Le reset seul prend environ 5 minutes : `kubeadm reset`, puis redémarrage des
nœuds.

> **Session AWS :** Ansible passe par SSM et utilise la session AWS de **WSL**
> (distincte de celle de PowerShell). Si Ansible affiche « session has expired »,
> lance `aws login --profile kube --region eu-west-2 --remote` dans WSL.

### 4. Vérifier

Le kubeconfig a changé (nouveau certificat du cluster) : relance le tunnel.

```bash
./scripts/k8s-tunnel.sh       # terminal 1 (relancer)
./scripts/self-check.sh       # terminal 2 → « Tout est OK. »
```

---

## Ce qui est perdu, ce qui est conservé

| Élément | Après reconstruction |
|---|---|
| Composants de la plateforme | Redéployés depuis Git par Argo CD |
| Mots de passe (SealedSecrets) | Conservés grâce à la clé restaurée |
| Certificats HTTPS | Restaurés s'ils sont encore valides, sinon redemandés |
| Comptes du realm Keycloak versionné (`kube-admin`, `dev`, `viewer`) | Réimportés depuis `realm-kube.json` |
| Comptes créés **à la main** dans la console Keycloak | **Perdus** : il faut les recréer |
| Métriques Prometheus, logs Loki | Perdus (nouveaux volumes) |
| Mot de passe admin local d'Argo CD | Nouveau (on utilise le SSO) |

---

## Cas particuliers

- **Tout premier cluster (aucune sauvegarde) :**
  ```bash
  ansible-playbook playbooks/site.yml -e sealed_keys_required=false
  ```
  Il faut ensuite rechiffrer les secrets (`scripts/seal-*.sh`), les commiter,
  puis faire une sauvegarde.
- **Ne pas attendre la fin du déploiement Argo CD :** ajouter
  `-e argocd_wait_platform=false`.
- **Cluster existant :** `site.yml` est idempotent. Le relancer ne recrée
  rien : il ne fait que corriger les écarts.

## Fichiers concernés

| Fichier | Rôle |
|---|---|
| `ansible/playbooks/00-reset-cluster.yml` | Destruction du cluster (avec confirmation) |
| `ansible/playbooks/site.yml` | Reconstruction complète |
| `ansible/roles/platform_restore/` | Restauration de la clé et des certificats avant Argo CD |
| `scripts/backup-sealed-secrets-key.sh` | Sauvegarde de la clé et des certificats |
