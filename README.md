# k8s-aws-gitops-platform

Dépôt **infrastructure** du projet Kube : un cluster Kubernetes complet sur AWS,
construit de zéro et entièrement décrit par du code.

- **Terraform** crée les machines et le réseau sur AWS.
- **Ansible** installe Kubernetes sur ces machines.
- **Argo CD** déploie ensuite tout le reste depuis ce dépôt Git (GitOps).

> L'application (Laravel) vit dans des dépôts séparés : son code et sa CI dans
> `k8s-aws-sample-app`, ses manifestes de déploiement dans `k8s-aws-gitops-app`.

Les raisons de chaque choix (outil, version, alternative écartée) sont détaillées
dans [docs/choix-techniques.md](docs/choix-techniques.md).

---

## Architecture en un coup d'œil

```
                         Internet
                            │  HTTPS (80/443 uniquement)
                            ▼
                ┌────────────────────────┐
                │  EIP 18.168.180.31     │   *.18-168-180-31.sslip.io
                └───────────┬────────────┘
   AWS eu-west-2            │                                  ┌──────────────┐
 ┌──────────────────────────┼───────────────────────────────┐  │  EFS (NFS)   │
 │ VPC 10.0.0.0/16          ▼                               │  │  volumes     │
 │  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐    │◄─┤  persistants │
 │  │ kube-1       │  │ kube-2       │  │ kube-3       │    │  └──────────────┘
 │  │ control plane│  │ worker       │  │ worker       │    │
 │  │ + worker     │  │              │  │              │    │  Accès admin :
 │  └──────────────┘  └──────────────┘  └──────────────┘    │  AWS SSM (aucun
 │   3 × m7i-flex.large (2 vCPU / 8 Go), Amazon Linux 2023  │  port SSH ouvert)
 └──────────────────────────────────────────────────────────┘
```

| Service | URL |
|---|---|
| **Application Laravel** (dépôt [kube-sample-app](https://github.com/valentinCHEEL/kube-sample-app)) | https://laravel.18-168-180-31.sslip.io |
| Argo CD (GitOps) | https://argocd.18-168-180-31.sslip.io |
| Keycloak (comptes) | https://keycloak.18-168-180-31.sslip.io |
| Grafana (monitoring, logs) | https://grafana.18-168-180-31.sslip.io |
| Headlamp (dashboard) | https://headlamp.18-168-180-31.sslip.io |

Toutes les interfaces d'administration utilisent la **même connexion** : un
compte Keycloak. L'application Laravel est publique (voir
[docs/application-laravel.md](docs/application-laravel.md)).

---

## À quoi sert chaque outil ?

### Construire l'infrastructure

| Outil | À quoi il sert, simplement |
|---|---|
| **Terraform** | Décrit les ressources AWS (réseau, machines, disque partagé...) dans des fichiers. Une commande les crée, les modifie ou les détruit à l'identique. |
| **Ansible** | Se connecte aux machines et y installe Kubernetes, toujours de la même façon. |
| **AWS SSM** | Permet d'administrer les machines sans ouvrir de port SSH sur Internet. |
| **kubeadm** | Outil officiel qui assemble les machines en un cluster Kubernetes. |
| **containerd** | Fait tourner les conteneurs sur chaque machine. |
| **Cilium** | Relie les pods entre eux sur le réseau et applique les règles de filtrage (NetworkPolicies). |

### Déployer et exposer

| Outil | À quoi il sert, simplement |
|---|---|
| **Argo CD** | Surveille ce dépôt Git et applique automatiquement son contenu au cluster. Git devient la seule source de vérité. |
| **Helm** | Installe des logiciels prêts à l'emploi (des « charts ») en ne fournissant que leurs réglages. |
| **Traefik** | Porte d'entrée unique : reçoit le trafic web et l'envoie au bon service selon le nom de domaine. |
| **cert-manager** | Obtient et renouvelle tout seul les certificats HTTPS (Let's Encrypt). |
| **sslip.io** | DNS gratuit : `xxx.18-168-180-31.sslip.io` pointe vers `18.168.180.31`, sans acheter de domaine. |
| **csi-driver-nfs + EFS** | Donne aux applications des disques persistants, partagés entre les 3 machines. |
| **metrics-server** | Mesure le CPU et la mémoire des pods (`kubectl top`, autoscaling). |

### Sécuriser

| Outil | À quoi il sert, simplement |
|---|---|
| **Keycloak** | Gère les comptes et les groupes (`platform-admins`, `developers`, `viewers`). |
| **dex** | Fait le lien entre Keycloak et tous les outils : un seul login partout (SSO). |
| **kubelogin** | Permet à `kubectl` de se connecter avec son compte Keycloak via le navigateur. |
| **RBAC** | Donne des droits selon le groupe : admin, édition ou lecture seule. |
| **Sealed Secrets** | Chiffre les mots de passe pour pouvoir les stocker dans Git sans risque. |
| **ValidatingAdmissionPolicy** | Règles qui refusent les déploiements non conformes (pas de limites mémoire, image `:latest`...). |
| **Pod Security Admission** | Interdit les conteneurs dangereux (root, privilèges) dans les namespaces sensibles. |
| **NetworkPolicies** | Pare-feu entre pods : par exemple, seule Keycloak peut joindre sa base de données. |

### Observer

| Outil | À quoi il sert, simplement |
|---|---|
| **Prometheus** | Collecte les métriques (CPU, mémoire, requêtes...) de tout le cluster. |
| **Alertmanager** | Envoie des alertes quand une métrique dépasse un seuil. |
| **Grafana** | Affiche métriques et logs sous forme de tableaux de bord. |
| **Loki** | Stocke les logs de tous les conteneurs. |
| **Alloy** | Agent présent sur chaque machine, qui lit les logs et les envoie à Loki. |
| **Headlamp** | Interface web pour explorer le cluster (pods, nœuds, événements). |

---

## Structure du dépôt

| Dossier | Rôle |
|---|---|
| `bootstrap/` | Bucket S3 qui stocke l'état Terraform (créé une seule fois) |
| `terraform/modules/` | Modules réutilisables : `network`, `security`, `efs`, `compute`, `scheduler` |
| `terraform/envs/lab/` | Environnement « lab » qui assemble les modules |
| `ansible/` | Installation et configuration du cluster kubeadm |
| `gitops/apps/` | Une Application Argo CD par composant (« app-of-apps ») |
| `gitops/components/` | Composants **réutilisables** : bases kustomize et valeurs Helm génériques |
| `gitops/envs/lab/` | Ce qui est propre au lab : overlays kustomize, domaine, IP, secrets chiffrés ([détails](gitops/README.md)) |
| `scripts/` | Tunnel d'accès, génération des secrets, auto-vérification |
| `docs/` | État d'avancement, choix techniques, reconstruction du cluster |

---

## Mise en route (de zéro)

**Prérequis :** AWS CLI v2 avec le plugin Session Manager, Terraform ≥ 1.10, Ansible
(sous WSL), kubectl, Helm, kubeseal, jq, et un profil AWS `kube` connecté
(`aws login --profile kube --region eu-west-2`).

```bash
# 1. État Terraform (une seule fois)
cd bootstrap && terraform init && terraform apply

# 2. Infrastructure AWS
cd ../terraform/envs/lab && terraform init && terraform apply

# 3. Cluster Kubernetes + plateforme complète (WSL), en une commande
cd ../../../ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook playbooks/site.yml
```

`site.yml` prépare les nœuds, crée le cluster, restaure la clé Sealed Secrets,
installe Argo CD, puis attend qu'Argo CD ait déployé toute la plateforme depuis
`gitops/apps/`.

Pour détruire et reconstruire le cluster (démo de soutenance), voir
[docs/reconstruction-cluster.md](docs/reconstruction-cluster.md).
L'état d'avancement par rapport au sujet est dans [docs/README.md](docs/README.md).

## Utilisation au quotidien

```bash
./scripts/k8s-tunnel.sh             # terminal 1 : accès à l'API Kubernetes (via SSM)
export KUBECONFIG=~/.kube/kube-lab.conf
kubectl get nodes                   # compte admin (certificat, accès de secours)
kubectl --context kube-lab-oidc get pods -A   # compte Keycloak (RBAC)
./scripts/self-check.sh             # checklist complète de la plateforme
```

Les nœuds s'arrêtent automatiquement à **21h** (heure de Paris) pour limiter les coûts.

## Secrets

Aucun secret n'est stocké en clair dans ce dépôt.

- Les scripts `scripts/seal-*.sh` génèrent des mots de passe aléatoires et les
  chiffrent avec Sealed Secrets.
- Seul le cluster peut les déchiffrer.
- Les copies en clair restent sur le poste de l'administrateur, dans
  `~/kube-secrets-backup/`, hors Git, avec la clé privée Sealed Secrets et les
  certificats HTTPS (`scripts/backup-sealed-secrets-key.sh`).
- Lors d'une reconstruction, Ansible réinjecte cette clé avant le déploiement
  de la plateforme (rôle `platform_restore`).
