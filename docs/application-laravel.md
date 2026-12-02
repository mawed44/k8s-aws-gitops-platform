# Intégration de l'application Laravel

L'application vit dans un **dépôt séparé**, maintenu par Valentin :
[`valentinCHEEL/kube-sample-app`](https://github.com/valentinCHEEL/kube-sample-app)
(code, Dockerfile, chart Helm `charts/laravel`). Ce dépôt-ci (infrastructure)
décide **comment** elle est déployée sur le cluster du lab.

URL : **https://laravel.18-168-180-31.sslip.io**

---

## Qui fait quoi

| Dépôt | Contenu | Responsable |
|---|---|---|
| `kube-sample-app` | Code Laravel, `Dockerfile`, chart Helm générique (Deployment, Service, ConfigMap, MySQL en sous-chart) | Application (Valentin) |
| `k8s-aws-gitops-platform` (ce dépôt) | Application Argo CD, valeurs propres au lab, secrets scellés, projet Argo CD | Infrastructure |

Le chart ne contient **ni domaine, ni secret, ni classe de stockage** : il
reste réutilisable sur un autre cluster. Tout ce qui dépend du lab est ici.

---

## Fonctionnement

```
                   ┌──────────────────────────── Application Argo CD "laravel" ───┐
kube-sample-app ──►│ source 3 : chart charts/laravel  + values.yaml (Valentin)     │
                   │                                  + $values/.../values.yaml    │
ce dépôt ─────────►│ source 1 : ref "values" ─────────────────┘ (valeurs du lab)   │
ce dépôt ─────────►│ source 2 : gitops/envs/lab/laravel/  (3 SealedSecrets)        │
                   └───────────────────────────────┬───────────────────────────────┘
                                                   ▼
                     namespace laravel : Deployment laravel ─► Service ─► Ingress (Traefik, HTTPS)
                                         StatefulSet mysql ─► PVC 2 Gi (EFS, efs-retain)
```

| Fichier | Rôle |
|---|---|
| `gitops/apps/02-project-applications.yaml` | Projet Argo CD `applications` : seuls le dépôt de l'app et ce dépôt sont autorisés, seul le namespace `laravel` est ciblé, seule ressource de niveau cluster permise : le `Namespace` |
| `gitops/apps/70-laravel.yaml` | Application Argo CD (3 sources, synchronisation automatique, `selfHeal`) |
| `gitops/envs/lab/laravel/values.yaml` | Surcharges du lab : retrait du `nodeSelector` arm64, Ingress + certificat Let's Encrypt, stockage MySQL sur l'EFS |
| `gitops/envs/lab/laravel/sealed-*.yaml` | Secrets chiffrés pour **ce** cluster |
| `scripts/seal-laravel-secrets.sh` | Génère et chiffre les secrets |

### Les secrets

| Secret | Clés | Utilisé par |
|---|---|---|
| `mysql-auth` | `MYSQL_ROOT_PASSWORD`, `MYSQL_DATABASE`, `MYSQL_USER`, `MYSQL_PASSWORD` | MySQL |
| `laravel-app-secrets` | `APP_KEY`, `DB_PASSWORD` (identique à `MYSQL_PASSWORD`) | Laravel |
| `ghcr-pull` | Identifiants `ghcr.io` (jeton GitHub `read:packages`) | Téléchargement de l'image **privée** |

```bash
./scripts/seal-laravel-secrets.sh      # tunnel SSM ouvert
git add gitops/envs/lab/laravel && git commit -m "..." && git push
```

Les mots de passe sont générés une seule fois et conservés en clair **hors
Git** dans `~/kube-secrets-backup/laravel-secrets.env`. Relancer le script
réutilise les mêmes valeurs : la base garde son mot de passe.

---

## Problèmes rencontrés lors de la mise en place

| Symptôme | Cause | Correction |
|---|---|---|
| L'application n'apparaît pas dans Argo CD | Fichiers non listés dans `gitops/apps/kustomization.yaml` | Ajoutés à `resources:` |
| Pod `Pending` : *didn't match Pod's node affinity/selector* | Chart en `nodeSelector: arm64`, nœuds en amd64 | Surcharge dans les valeurs du lab ; image reconstruite en amd64 |
| `mysql-0` en `CreateContainerConfigError` | Secret `mysql-auth` absent | Secrets scellés |
| `ImagePullBackOff` (*401 Unauthorized*) | Image GHCR privée, pas d'`imagePullSecret` | Secret `ghcr-pull` |
| Argo CD *Sync failed* : *updates to statefulset spec … are forbidden* | Ajout d'un volume persistant : `volumeClaimTemplates` est **immuable** | `kubectl -n laravel delete statefulset mysql`, puis Sync (base encore vide) |
| Laravel redémarre en boucle (liveness : HTTP 500) | La page `/` lit la table `counters`, mais **aucune migration** n'avait été lancée | Job `php artisan migrate --force` (voir ci-dessous) |

Après ces corrections : `laravel` et `mysql-0` en `1/1 Running`, application
accessible en HTTPS, base persistante sur l'EFS (02/12/2026).

### Lancer les migrations à la main

```bash
kubectl -n laravel apply -f - <<'EOF'
apiVersion: batch/v1
kind: Job
metadata:
  name: laravel-migrate
spec:
  backoffLimit: 3
  ttlSecondsAfterFinished: 3600
  template:
    spec:
      restartPolicy: Never
      imagePullSecrets: [{ name: ghcr-pull }]
      containers:
        - name: migrate
          image: ghcr.io/valentincheel/kube-sample-app:v1
          command: ["php", "artisan", "migrate", "--force"]
          envFrom: [{ configMapRef: { name: laravel-config } }]
          env:
            - name: APP_KEY
              valueFrom: { secretKeyRef: { name: laravel-app-secrets, key: APP_KEY } }
            - name: DB_PASSWORD
              valueFrom: { secretKeyRef: { name: laravel-app-secrets, key: DB_PASSWORD } }
          resources:
            requests: { cpu: 100m, memory: 128Mi }
            limits:   { cpu: 500m, memory: 256Mi }
EOF
kubectl -n laravel logs -f job/laravel-migrate
```

---

## Reste à faire (chart de l'application)

| Point | Pourquoi |
|---|---|
| Migrations dans le chart : Job avec `argocd.argoproj.io/hook: Sync` | Aujourd'hui lancées à la main : après une reconstruction, la base serait sans tables |
| Liveness en `tcpSocket`, readiness sur `/`, `initialDelaySeconds` / `timeoutSeconds` | Une panne de MySQL ne doit pas faire redémarrer Laravel en boucle |
| `LOG_CHANNEL: stderr` dans la ConfigMap | Erreurs Laravel visibles dans `kubectl logs` et dans Loki/Grafana |
| Image construite par la CI (GitHub Actions), `linux/amd64`, tag versionné | Démonstration GitOps : nouveau tag → commit → Argo CD déploie |
| Réplicas ≥ 2 et anti-affinité | Redondance demandée par le sujet |

Côté infrastructure : marquer le namespace `laravel` avec
`policy.kube.lab/enforce=true` (les politiques d'admission refuseront alors
au lieu d'avertir), une fois le chart conforme.

---

## Diagnostic rapide

```bash
kubectl -n argocd get application laravel -o jsonpath='{.status.operationState.message}'; echo
kubectl -n laravel get pods,pvc,ingress,certificate
kubectl -n laravel describe pod -l app.kubernetes.io/name=laravel | tail -15   # Events
kubectl -n laravel logs deploy/laravel --tail=30
kubectl -n laravel exec deploy/laravel -- tail -20 storage/logs/laravel.log    # erreurs PHP
```
