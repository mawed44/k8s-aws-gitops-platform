# Choix techniques

Chaque section dit **ce que fait l'outil**, **pourquoi il a été choisi** et
**quelles alternatives ont été écartées**. Les versions indiquées sont celles
qui sont figées dans le dépôt.

---

## 1. Infrastructure AWS

### Terraform (modules)
- **Rôle :** décrire l'infrastructure AWS sous forme de code.
- **Pourquoi :**
  - un `terraform apply` reconstruit l'environnement à l'identique ;
  - chaque changement est relu dans un `plan` avant d'être appliqué ;
  - le code est découpé en **modules** réutilisables (`network`, `security`, `efs`,
    `compute`, `scheduler`).
- **État distant :**
  - l'état est stocké dans un bucket S3 chiffré et versionné, avec verrouillage
    natif (`use_lockfile`) ;
  - ce bucket est créé par une petite pile séparée (`bootstrap/`), car Terraform ne
    peut pas créer le bucket qui contient son propre état.
- **Écarté :**
  - créer les ressources à la main dans la console : rien de reproductible ;
  - CloudFormation : spécifique à AWS et plus verbeux.

### Instances : m7i-flex.large (au lieu de t4g.medium)
- **Référence KubeQuest2 :** 3 × t4g.medium (ARM, 2 vCPU / 4 Go).
- **Choix :**
  - le compte utilise le **plan gratuit AWS**, qui refuse le t4g.medium ;
  - un premier essai en c7i-flex.large (4 Go) atteignait **70 % de RAM** une fois
    le monitoring installé ;
  - m7i-flex.large (2 vCPU / **8 Go**) est éligible au plan gratuit et laisse de la
    marge.
- **Migration sans recréer le cluster :** un nœud à la fois, avec `drain`, changement
  de type, puis `uncordon`.
- Le module `compute` détecte seul l'architecture (x86_64 ou arm64) et choisit
  l'image Amazon Linux 2023 adaptée.

### Réseau minimal et sûr
- Un VPC avec un sous-réseau public et une seule **Elastic IP**, sur kube-1, qui sert
  de point d'entrée.
- Le Security Group n'ouvre que **80 et 443** sur Internet. Le trafic interne entre
  nœuds reste libre.
- Les instances imposent **IMDSv2**, ce qui protège contre le vol des identifiants
  de l'instance.

### AWS SSM au lieu de SSH
- **Rôle :** administrer les machines et joindre l'API Kubernetes (port 6443) par un
  tunnel chiffré.
- **Pourquoi :**
  - **aucun port d'administration n'est exposé** ;
  - aucune clé SSH n'est à gérer ;
  - les accès sont tracés par IAM.
- Ansible utilise aussi SSM (connexion `aws_ssm`).
- **Réglages :**
  - fermeture après **60 minutes d'inactivité** au lieu de 20, le maximum
    accepté par AWS. Ce délai est défini dans Terraform (document
    `SSM-SessionManagerRunShell`) ;
  - côté Ansible, une seule commande peut durer jusqu'à 15 minutes
    (`ansible_aws_ssm_timeout`), ce qui laisse le temps à `kubeadm reset` ou
    à `helm --wait` de se terminer.

### EFS pour le stockage persistant
- **Rôle :** un disque réseau (NFS) partagé par les 3 nœuds.
- **Pourquoi :**
  - le sujet impose un volume persistant sur EFS ;
  - un pod peut changer de nœud sans perdre ses données.
- **Garde-fous :**
  - une alarme CloudWatch se déclenche à 18 Go, sous la limite de 20 Go ;
  - le stockage est chiffré, et le montage sur les nœuds passe par TLS.

### Arrêt automatique (EventBridge Scheduler)
- Les nœuds sont arrêtés à **21h**, heure de Paris, comme dans l'environnement
  KubeQuest2.
- Le rôle IAM du planificateur ne peut agir **que** sur ces trois instances.

---

## 2. Cluster Kubernetes

### kubeadm (et non EKS)
- **Rôle :** outil officiel pour installer un cluster Kubernetes « à la main ».
- **Pourquoi :**
  - le sujet impose de provisionner le cluster soi-même avec Ansible ;
  - EKS masquerait le control plane, qui fait justement partie de l'apprentissage.
- **Topologie :**
  - kube-1 est control plane **et** worker : son taint `NoSchedule` est retiré,
    comme le demande le sujet ;
  - kube-2 et kube-3 sont des workers.
- **Configuration notable :**
  - plage NodePort `80-32767`, pour exposer l'Ingress directement sur 80/443 ;
  - métriques d'etcd, du scheduler et du controller-manager ouvertes à Prometheus.

### Ansible
- **Rôle :** préparer les nœuds et installer Kubernetes de manière idempotente :
  relancer un playbook ne casse rien.
- **Organisation :** des rôles (`common`, `containerd`, `kube_packages`,
  `kubeadm_init`, `kubeadm_join`, `cilium`, `argocd`) et des playbooks numérotés
  (`01` à `05`).
- **Inventaire dynamique :** les machines sont trouvées par leurs tags AWS. Il n'y a
  aucune adresse IP à recopier.

### containerd
- **Rôle :** moteur qui exécute les conteneurs.
- **Pourquoi :**
  - c'est le standard de Kubernetes depuis l'abandon de Docker Engine (dockershim) ;
  - le pilote de cgroups `systemd` est aligné avec celui du kubelet.

### Cilium (CNI)
- **Rôle :**
  - relier les pods entre eux, quel que soit leur nœud ;
  - appliquer les **NetworkPolicies**.
- **Pourquoi :**
  - basé sur eBPF, donc performant ;
  - applique réellement les NetworkPolicies, alors que Flannel ne le fait pas ;
  - offre une visibilité réseau avec Hubble.
- **Choix volontaire :** kube-proxy est conservé. C'est la configuration standard de
  kubeadm, plus simple à expliquer.
- **Écarté :**
  - Flannel : pas de NetworkPolicies ;
  - Calico : bon choix aussi, mais Cilium est plus moderne.

---

## 3. GitOps et déploiement

### Argo CD (app-of-apps, auto-géré)
- **Rôle :** comparer en continu le cluster au dépôt Git et corriger les écarts.
- **Pourquoi :**
  - Git devient la **seule source de vérité** ;
  - un retour arrière se fait avec un `git revert` ;
  - une modification manuelle dans le cluster est annulée automatiquement
    (`selfHeal`) ;
  - l'interface montre l'état de chaque composant.
- **Organisation :**
  - une application racine `root` déploie une Application par composant
    (`gitops/apps/`) ;
  - l'ordre est fixé par des `sync-wave` : stockage et certificats avant Keycloak,
    Keycloak avant dex, etc.
- **Auto-gestion :**
  - Ansible n'installe Argo CD qu'**une seule fois** ;
  - ensuite, Argo CD se gère lui-même depuis Git, sa propre configuration SSO
    comprise.
- **Écarté :** Flux, équivalent fonctionnel mais sans interface web intégrée.

### kustomize : réutilisable d'un côté, environnement de l'autre
- **Rôle :** séparer ce qui est **réutilisable** (`gitops/components/`) de ce qui
  est **propre à un environnement** (`gitops/envs/lab/` : domaine, IP, EFS,
  secrets chiffrés).
- **Comment :**
  - manifestes du projet (Keycloak, RBAC, politiques) : **base** kustomize +
    **overlay** par environnement ;
  - charts Helm : deux fichiers de valeurs superposés (générique puis lab),
    lus par Argo CD grâce aux *multi-sources* (`$values`).
- **Pourquoi :** créer un nouvel environnement revient à copier `envs/lab/` et
  à changer quelques lignes ; les composants ne sont pas dupliqués.
- **Écarté :** `helmCharts` dans kustomize. Il faut activer `--enable-helm` dans
  Argo CD, et les deux outils se retrouvent mélangés. Les multi-sources gardent
  Helm et kustomize chacun dans son rôle.
- **Vérification de la migration :** le rendu Helm avant et après est
  **identique à l'octet** pour les 11 charts.

### Helm
- **Rôle :** installer des logiciels packagés (charts) en ne fournissant que des
  valeurs.
- **Bonne pratique appliquée :**
  - **chaque version de chart est figée** ;
  - une version flottante (`*`) a cassé Traefik lors d'une mise à jour majeure ; la
    leçon a été retenue.

### Traefik (Ingress controller)
- **Rôle :** point d'entrée HTTP(S) unique, qui route chaque domaine vers le bon
  service.
- **Pourquoi :**
  - simple à configurer ;
  - redirige HTTP vers HTTPS ;
  - fournit des access logs et des métriques Prometheus.
- **Exposition :**
  - **NodePort 80/443**, car il n'y a pas de LoadBalancer AWS (coût) et seuls ces
    ports sont ouverts ;
  - Traefik tourne en DaemonSet, un par nœud, avec `externalTrafficPolicy: Local`
    pour **conserver l'IP réelle des visiteurs**.
- **Écarté :** ingress-nginx, dont le projet est en fin de vie.

### API Ingress plutôt que Gateway API
Le sujet laisse le choix entre l'API **Ingress** (avec Nginx ou Traefik) et la
**Gateway API** (avec Traefik ou Envoy Gateway). Nous avons retenu **Ingress +
Traefik**.

- **Pourquoi :**
  - tous les charts de la plateforme (Argo CD, dex, Grafana, Headlamp) créent un
    `Ingress` directement depuis leurs valeurs Helm. Avec la Gateway API, il
    aurait fallu écrire une `HTTPRoute` à la main pour chacun ;
  - cert-manager lit l'annotation `cert-manager.io/cluster-issuer` posée sur
    chaque Ingress : aucun objet supplémentaire à gérer ;
  - le besoin est simple : un nom de domaine par service et du HTTPS. Aucun
    routage avancé n'est nécessaire (répartition par poids, en-têtes, TCP, gRPC).
- **Écarté :**
  - Gateway API avec Envoy Gateway : un contrôleur de plus à exploiter et des
    routes à écrire à la main, sans bénéfice pour notre besoin ;
  - Gateway API avec Traefik : possible, mais même surcoût de configuration.
- **Évolution possible :** Traefik implémente aussi la Gateway API. On peut
  migrer sans changer de contrôleur, par exemple si le déploiement progressif de
  l'application avait besoin d'une répartition du trafic par poids.

### cert-manager + Let's Encrypt + sslip.io
- **Rôle :** certificats HTTPS **gratuits et renouvelés automatiquement**.
- **sslip.io :**
  - transforme l'IP publique en noms de domaine utilisables ;
  - aucun domaine à acheter ;
  - imposé par le sujet.
- **Challenge HTTP-01 :**
  - il passe par Traefik ;
  - une exception à la redirection HTTPS (`allowACMEByPass`) garantit les
    renouvellements.

### Sealed Secrets
- **Rôle :** chiffrer les secrets pour les stocker dans Git.
- **Pourquoi :**
  - en GitOps, tout est dans Git, mais un mot de passe ne doit jamais y être en
    clair ;
  - seul le contrôleur du cluster peut déchiffrer ;
  - le dépôt peut donc être public.
- **Sauvegarde :** la clé privée du contrôleur est sauvegardée hors Git. Sans elle,
  un cluster recréé ne pourrait plus lire les secrets.
- **Écarté :** External Secrets + AWS Secrets Manager, qui fonctionne bien mais
  dépend d'un service payant et d'un accès IAM supplémentaire.

### csi-driver-nfs (stockage sur EFS)
- **Rôle :** créer automatiquement un dossier sur EFS pour chaque volume demandé
  (PVC).
- **Deux StorageClasses :**
  - `efs` (par défaut) : les données sont supprimées avec le volume ;
  - `efs-retain` : les données sont **conservées**, pour les bases de données.
- **Pourquoi pas le driver EFS d'AWS :** il demande des droits IAM supplémentaires et
  un point d'accès par volume. Le driver NFS générique suffit, car EFS parle NFS.

---

## 4. Identité et sécurité

### Keycloak + dex : une seule connexion pour tout
```
Argo CD / Grafana / Headlamp / kubectl ──► dex ──► Keycloak (comptes + groupes)
```
- **Keycloak :**
  - c'est le fournisseur d'identité ;
  - il stocke les comptes et les groupes (`platform-admins`, `developers`,
    `viewers`).
  - Sa configuration, le realm `kube`, est **versionnée dans Git**.
- **dex :**
  - il fédère Keycloak et présente un point OIDC unique aux outils ;
  - le sujet impose dex devant un IdP interne au cluster ;
  - changer d'IdP ne toucherait que dex.
- **Les droits suivent le groupe dans chaque outil :**

  | Groupe | Kubernetes | Argo CD | Grafana |
  |---|---|---|---|
  | `platform-admins` | cluster-admin | admin | Admin |
  | `developers` | edit | lecture seule | Editor |
  | `viewers` | view (sans les Secrets) | lecture seule | Viewer |

### Authentification OIDC de l'API Kubernetes
- **kubectl :** se connecte avec son compte Keycloak grâce à **kubelogin**.
- **Configuration de l'API server :**
  - elle utilise la configuration d'**authentification structurée**
    (`AuthenticationConfiguration`), le mécanisme moderne qui remplace les options
    `--oidc-*` ;
  - le fichier est rechargé sans redémarrage.
- **Préfixe `oidc:` :** il empêche un compte Keycloak de se faire passer pour un
  compte interne (`system:...`).
- **Accès de secours :** le certificat admin reste disponible si Keycloak ou dex
  tombent (« bris de glace »).

### Headlamp sans droits propres
- Headlamp transmet **le jeton de l'utilisateur** à l'API.
- Son compte de service n'a aucun droit : chacun voit uniquement ce que son RBAC
  autorise.
- C'est plus sûr que la configuration par défaut du chart, qui donnait
  `cluster-admin`.

### ValidatingAdmissionPolicy (règles d'admission natives)
- **Rôle :** refuser les objets non conformes **avant** leur création. Ces règles
  sont écrites en CEL et évaluées par l'API server, sans webhook externe.
- **Règles :**
  - requests et limites mémoire obligatoires ;
  - pas d'image `:latest` ;
  - label `app.kubernetes.io/name` obligatoire.
- **Deux niveaux d'application :**
  - **refus** dans les namespaces applicatifs (label `policy.kube.lab/enforce=true`) ;
  - **simple avertissement** ailleurs.
- **Écarté :** Kyverno et OPA Gatekeeper, puissants mais lourds. Le sujet demande la
  solution native.

### Pod Security Admission
- Le niveau **`restricted`** est appliqué sur les namespaces Keycloak, dex et
  Headlamp :
  - pas de conteneur root ;
  - pas de privilèges ni de capabilities ;
  - profil seccomp obligatoire.
- Le namespace `monitoring` est **`privileged`**, par exception documentée :
  node-exporter doit lire les métriques de l'hôte.

### NetworkPolicies
- Ce sont des pare-feu entre pods, appliqués par Cilium.
- **Exemple :**
  - PostgreSQL n'accepte que Keycloak ;
  - Keycloak n'accepte que Traefik et le monitoring.

---

## 5. Observabilité

### kube-prometheus-stack (Prometheus, Alertmanager, Grafana)
- **Rôle :**
  - collecter les métriques de tout le cluster, control plane compris ;
  - fournir des alertes et des tableaux de bord prêts à l'emploi.
- **Pourquoi :**
  - c'est le standard de la communauté ;
  - le chart contient déjà des centaines de règles et de dashboards.
- **Réglages :**
  - Prometheus garde 3 jours de données, limités à 3 Go à cause du quota EFS ;
  - Grafana utilise le SSO, avec un compte admin local de secours.
- **Limite assumée :** Prometheus déconseille NFS pour ses données. On l'accepte pour
  un lab ; en production, on utiliserait un disque EBS.

### Alertes : Alertmanager → Discord
- **Rôle :** prévenir l'équipe en dehors des tableaux de bord.
- **Pourquoi Discord :**
  - gratuit, se met en place en une minute (un webhook), visible sur mobile ;
  - pris en charge nativement par Alertmanager (`discord_configs`).
- **Écartés :**
  - e-mail : il faut un compte SMTP et un mot de passe d'application ;
  - Slack : plus de configuration pour le même résultat.
- **Sécurité :** l'URL du webhook est chiffrée (Sealed Secrets) et lue depuis un
  fichier monté (`webhook_url_file`) : elle n'apparaît ni dans Git ni dans la
  configuration.
- **Règles :** 9 alertes propres à la plateforme (Traefik, Keycloak, Argo CD,
  certificats), en plus de celles du chart. Détails dans
  [monitoring-alertes.md](monitoring-alertes.md).

### Loki + Alloy (logs)
- **Loki :**
  - stocke les logs et les indexe seulement par labels (namespace, pod...), ce qui
    le rend économe ;
  - il est consulté dans Grafana, à côté des métriques.
- **Alloy :**
  - l'agent officiel de Grafana, qui remplace Promtail, aujourd'hui déprécié ;
  - un agent par nœud lit `/var/log/pods` et ajoute les labels Kubernetes.
- **Mode SingleBinary :**
  - un seul pod, adapté à la taille du lab ;
  - rétention de 72 h.
- **Écarté :** la pile ELK (Elasticsearch), bien trop gourmande en mémoire pour
  3 nœuds.

### metrics-server
- **Rôle :** fournir la consommation CPU et mémoire en temps réel. Il alimente
  `kubectl top`, l'autoscaling (HPA) et les graphiques de Headlamp.

### Headlamp
- **Rôle :** dashboard web du cluster.
- **Écarté :** Kubernetes Dashboard, moins actif et sans prise en charge OIDC aussi
  simple.

---

## 6. Vérification

`scripts/self-check.sh` contrôle en une commande l'ensemble de la plateforme :
- les nœuds ;
- les applications Argo CD ;
- les certificats ;
- les URL HTTPS ;
- le SSO et le RBAC ;
- les politiques d'admission ;
- les volumes ;
- les cibles Prometheus et Loki.

C'est la checklist utilisée avant chaque démonstration.
