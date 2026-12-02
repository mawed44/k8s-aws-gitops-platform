# Documentation du projet Kube

Ce dossier explique **ce qui a été fait**, **pourquoi**, et **comment
l'utiliser**. Il est mis à jour au fur et à mesure de l'avancement.

| Document | Contenu |
|---|---|
| [README.md](README.md) (cette page) | État d'avancement par rapport au sujet, bonus compris |
| [choix-techniques.md](choix-techniques.md) | Justification de chaque outil et alternatives écartées |
| [reconstruction-cluster.md](reconstruction-cluster.md) | Détruire puis reconstruire le cluster de zéro avec Ansible |
| [monitoring-alertes.md](monitoring-alertes.md) | Monitoring, logs et alertes Discord : ce qui est collecté, les règles, la démo |
| [sauvegarde-etcd.md](sauvegarde-etcd.md) | CronJob de sauvegarde d'etcd : pourquoi, comment, restauration |
| [application-laravel.md](application-laravel.md) | Intégration de l'application Laravel : Argo CD multi-sources, secrets scellés, stockage, problèmes rencontrés |
| [../gitops/README.md](../gitops/README.md) | Organisation du dépôt GitOps (kustomize, valeurs Helm, ajouter un environnement ou un composant) |

**Légende :** ✅ fait et vérifié · 🟡 partiel ou en cours · ⏳ à faire · 👥 partie
application (dépôt séparé, prise en charge par un coéquipier)

---

## 1. Infrastructure

| Exigence du sujet | État | Comment |
|---|---|---|
| 3 nœuds : kube-1 (control plane + worker), kube-2, kube-3 | ✅ | Terraform (modules `network`, `security`, `efs`, `compute`, `scheduler`), 3 × m7i-flex.large |
| Exposition via Ingress Controller en NodePort, résolu par sslip.io | ✅ | Traefik (DaemonSet, NodePort 80/443) sur l'EIP de kube-1 → `*.18-168-180-31.sslip.io` |
| Accès aux machines par AWS SSM (pas de SSH public) | ✅ | Ansible se connecte par SSM ; l'API Kubernetes passe par un tunnel SSM |
| Cluster provisionné avec **Ansible**, reconstructible | ✅ | `00-reset-cluster.yml` puis `site.yml` : cluster détruit et reconstruit en **une commande, 10 min 47 s**, self-check entièrement vert (testé le 30/11/2026). Voir [reconstruction-cluster.md](reconstruction-cluster.md) |
| Stockage persistant sur l'**EFS** partagé | ✅ | csi-driver-nfs, StorageClasses `efs` (défaut) et `efs-retain` ; PVC de Keycloak, Prometheus et Loki |
| Arrêt automatique le soir | ✅ | EventBridge Scheduler (21h, heure de Paris) |
| Deux dépôts séparés : infrastructure / application | ✅ | Infrastructure : ce dépôt. Application : `valentinCHEEL/kube-sample-app` (👥), déployée par Argo CD avec les valeurs et secrets du lab. Voir [application-laravel.md](application-laravel.md) |

## 2. Objectifs : outillage du cluster

| Exigence | État | Outil retenu |
|---|---|---|
| Exposition (Ingress / Gateway API) | ✅ | **Traefik** (Ingress Kubernetes standard) |
| Dashboard | ✅ | **Headlamp** (connexion OIDC, droits de l'utilisateur connecté) |
| Monitoring : collecte, visualisation | ✅ | **kube-prometheus-stack** (Prometheus, Grafana) |
| Monitoring : **alertes** | ✅ | Alertmanager → **Discord** (webhook chiffré), 9 règles propres au projet, ServiceMonitors Argo CD / cert-manager / Traefik / Keycloak. Testé le 30/11/2026 (`scripts/test-alert.sh` → message reçu sur Discord). Voir [monitoring-alertes.md](monitoring-alertes.md) |
| Logs | ✅ | **Loki** (stockage) + **Alloy** (collecte sur chaque nœud), consultables dans Grafana |
| Dépôt GitOps + opérateur | ✅ | **Argo CD** (app-of-apps, auto-géré) |
| Manifestes réutilisables en **kustomize** | ✅ | `gitops/components/` (bases kustomize + valeurs Helm génériques) et `gitops/envs/lab/` (overlays). Domaine, IP et EFS uniquement dans `envs/lab/`. Migration vérifiée : rendu Helm **identique à l'octet** pour les 11 charts. Voir [gitops/README.md](../gitops/README.md) |

## 3. Bonnes pratiques

| Exigence | État | Détail |
|---|---|---|
| Requests/limits CPU et RAM | 🟡 | Définies sur la plupart des composants ; à compléter (csi-driver-nfs…) |
| Secrets jamais en clair dans Git | ✅ | **Sealed Secrets** ; copies en clair hors Git (`~/kube-secrets-backup/`) |
| Secrets dans des Secrets, configuration dans des ConfigMaps | ✅ | Ex. : realm Keycloak en ConfigMap, mots de passe en SealedSecret |
| Labels recommandés (`app.kubernetes.io/*`) | 🟡 | Sur les manifestes du projet ; contrôlés par une politique d'admission (`require-app-label`) |
| Redondance (réplicas, anti-affinité) | 👥 | Partie application |
| Persistance de la base de données | ✅ | MySQL sur un PVC EFS `efs-retain` de 2 Gi (02/12/2026) |
| **CronJob** utile | ✅ | **Sauvegarde d'etcd** 2 fois par jour : snapshot vérifié, compressé (≈ 9 Mo), 7 jours conservés sur l'EFS (`efs-retain`), alerte Discord si aucun succès depuis 36 h. Testé le 30/11/2026. Restauration documentée, à répéter. Voir [sauvegarde-etcd.md](sauvegarde-etcd.md). Dump de la base de l'app : 👥 |
| HTTPS partout | ✅ | cert-manager + Let's Encrypt, redirection HTTP → HTTPS |
| Registre privé authentifié | ✅ | Image privée sur `ghcr.io`, téléchargée avec un `imagePullSecret` scellé (`ghcr-pull`) ; politique « registre autorisé » à ajouter |

## 4. Sécurité et contrôle

| Exigence | État | Détail |
|---|---|---|
| Politique d'admission native (CEL) | ✅ | 3 **ValidatingAdmissionPolicies** : limites obligatoires, pas de tag `:latest`, label `app` obligatoire. Refus dans les namespaces marqués `policy.kube.lab/enforce=true`, avertissement ailleurs |
| OIDC via **dex** sur **tous les outils** | ✅ | Argo CD, Grafana, Headlamp, kubectl (kubelogin) |
| OIDC sur l'**API Kubernetes** | ✅ | `AuthenticationConfiguration` structurée (claims `email` et `groups`, préfixe `oidc:`) |
| Fournisseur d'identité déployé dans le cluster | ✅ | **Keycloak** (realm `kube` versionné, base PostgreSQL sur EFS) |
| Droits selon les groupes | ✅ | `platform-admins` → cluster-admin, `developers` → edit, `viewers` → lecture seule |

## 5. Soutenance : démonstrations attendues

| Démonstration | État | Comment |
|---|---|---|
| Provisionner un cluster neuf avec Ansible | ✅ | `00-reset-cluster.yml` puis `site.yml` (≈ 11 min mesurées ; prévoir 15 min en démo) |
| Déployer une nouvelle version par GitOps | 👥 | Commit dans le dépôt application → Argo CD synchronise |
| Déploiement progressif, version défaillante bloquée | 👥 | Readiness probe + stratégie de rollout (Argo Rollouts envisagé) |
| Preuve OIDC, HTTPS, politique d'admission | ✅ | `scripts/self-check.sh` + démonstrations manuelles (compte `viewer` refusé, déploiement non conforme refusé) |

---

## 6. Bonus

| Bonus proposé par le sujet | État | Détail |
|---|---|---|
| RBAC fin | ✅ | 3 groupes Keycloak → 3 niveaux de droits (Kubernetes et Argo CD) ; Headlamp n'a aucun droit propre |
| Renforcement réseau | 🟡 | Fait : seuls 80/443 ouverts, API non exposée, pas de SSH, NetworkPolicies sur Keycloak/PostgreSQL. Prévu : `default-deny` par namespace |
| Multi-tenancy Prometheus/Loki (kube-rbac-proxy) | ⏳ | Prévu |
| Évaluation de la sécurité des charts Helm | ⏳ | Prévu : scan Trivy/Checkov des charts et rapport |
| Documentation de la mise à jour du cluster | ⏳ | Prévu ; base existante : changement de type des nœuds un par un (drain → modification → uncordon) |
| Images Docker légères | 👥 | Image de l'application |
| Déploiement sans interruption | 👥 | Application |

### En plus de ce que demande le sujet

- **Terraform** pour l'infrastructure AWS : le sujet suppose des machines déjà
  fournies.
- **Pod Security Admission** (`restricted`) sur Keycloak, dex et Headlamp.
- **Argo CD auto-géré** : Argo CD se met à jour lui-même depuis Git.
- **Script d'auto-vérification** (`scripts/self-check.sh`) : 22 contrôles en une
  commande.
- **Sauvegarde et restauration automatiques** de la clé Sealed Secrets et des
  certificats.

---

## 7. Reste à faire côté infrastructure

1. ✅ Reconstruction complète testée et chronométrée.
2. ✅ Structure kustomize `components/` (réutilisable) + `envs/lab/` (overlays).
3. ✅ Alertes Discord, règles du projet et ServiceMonitors (testé).
4. ✅ CronJob de sauvegarde d'etcd (testé) ; répéter une fois la restauration avant la soutenance.
5. ⏳ Compléter les limits ; politique « registre autorisé » pour l'application.
6. ⏳ Bonus : kube-rbac-proxy, `default-deny`, scan des charts, documentation de mise à jour.
