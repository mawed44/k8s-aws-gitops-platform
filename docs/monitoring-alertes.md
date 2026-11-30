# Monitoring, logs et alertes

Cette page explique comment la plateforme est surveillée : ce qui est mesuré,
où le voir, et comment on est prévenu en cas de problème.

---

## Vue d'ensemble

```
             MÉTRIQUES                                   LOGS
 ┌───────────────────────────────┐          ┌───────────────────────────┐
 │ nœuds, kubelet, control plane │          │ /var/log/pods de chaque   │
 │ Argo CD, cert-manager,        │          │ nœud                      │
 │ Traefik, Keycloak             │          └────────────┬──────────────┘
 └──────────────┬────────────────┘                       │ Alloy (DaemonSet)
                │ collecte (ServiceMonitors)             ▼
                ▼                                 ┌────────────┐
         ┌────────────┐   règles d'alerte         │    Loki    │
         │ Prometheus │──────────────┐            └─────┬──────┘
         └─────┬──────┘              ▼                  │
               │              ┌──────────────┐          │
               │              │ Alertmanager │──► Discord (#alertes)
               │              └──────────────┘          │
               └──────────────► Grafana ◄───────────────┘
                     tableaux de bord + exploration des logs (SSO Keycloak)
```

| Composant | Rôle | Où le voir |
|---|---|---|
| **Prometheus** | Collecte et stocke les métriques (3 jours, sur EFS) | via Grafana |
| **Alertmanager** | Reçoit les alertes, les regroupe, les envoie sur Discord | Discord, Grafana |
| **Grafana** | Tableaux de bord et exploration des logs | https://grafana.18-168-180-31.sslip.io |
| **Loki** | Stocke les logs de tous les conteneurs (3 jours) | Grafana → *Explore* → Loki |
| **Alloy** | Agent sur chaque nœud : lit les logs et les envoie à Loki | — |

---

## Ce qui est collecté

kube-prometheus-stack surveille déjà les nœuds (node-exporter), les objets
Kubernetes (kube-state-metrics), le kubelet et le control plane (API server,
etcd, scheduler, controller-manager).

Pour les outils de la plateforme, on ajoute des **ServiceMonitors**. Un
ServiceMonitor dit à Prometheus « collecte ce service, sur ce port » :

| ServiceMonitor | Ce qu'on y gagne |
|---|---|
| `argocd` | État de chaque application (Synced/OutOfSync, Healthy/Degraded) |
| `cert-manager` | Date d'expiration et état de chaque certificat HTTPS |
| `traefik` | Requêtes par site, codes HTTP (dont les erreurs 5xx), latences |
| `keycloak` | Disponibilité du fournisseur d'identité (port de management 9000) |

Pour Traefik et Argo CD, il a fallu activer leurs métriques dans les valeurs
Helm (`metrics.prometheus.service.enabled`, `*.metrics.enabled`). cert-manager et
Keycloak les exposaient déjà.

---

## Les alertes

### Règles propres au projet

Le chart fournit environ 150 règles génériques (nœud indisponible, pod en
CrashLoop, disque presque plein…). On y ajoute 9 règles liées à **notre**
plateforme :

| Alerte | Sévérité | Se déclenche quand… |
|---|---|---|
| `TraefikDown` | critical | aucun Traefik ne répond depuis 5 min : plus aucun site accessible |
| `TraefikInstanceDown` | warning | un pod Traefik ne répond plus depuis 5 min |
| `KeycloakDown` | critical | Keycloak ne répond plus depuis 5 min : plus aucune connexion SSO |
| `TraefikHighErrorRate` | warning | plus de 5 % d'erreurs 5xx sur un site pendant 10 min |
| `ArgoCDAppUnhealthy` | warning | une application Argo CD est en mauvaise santé depuis 15 min |
| `ArgoCDAppOutOfSync` | warning | une application ne correspond plus à Git depuis 30 min |
| `CertificateExpiringSoon` | warning | un certificat expire dans moins de 14 jours (renouvellement en échec) |
| `CertificateNotReady` | warning | cert-manager n'obtient pas un certificat depuis 15 min |
| `EtcdBackupTooOld` | warning | aucune sauvegarde etcd réussie depuis 36 h ([sauvegarde-etcd.md](sauvegarde-etcd.md)) |

Les délais (`for:`) évitent les fausses alertes pendant un redémarrage normal.

### Notification sur Discord

| Règle de routage | Effet |
|---|---|
| Sévérités `warning` et `critical` | Message sur Discord, puis un second message quand l'alerte se termine |
| Alertes arrivant ensemble | Regroupées en un seul message (30 s d'attente) |
| Alerte toujours active | Rappel toutes les 12 h |
| `Watchdog` (alerte permanente de bon fonctionnement), sévérité `info` | Pas de notification, visibles dans Grafana |
| Alerte `critical` active | Masque les `warning` correspondantes (règles d'inhibition du chart) |

**Le secret :** l'URL du webhook Discord permet d'écrire dans le salon, elle
n'apparaît donc jamais en clair dans Git :

1. `scripts/seal-alertmanager-discord.sh` la chiffre avec Sealed Secrets ;
2. le Secret `alertmanager-discord` est monté dans Alertmanager comme un fichier ;
3. la configuration désigne ce fichier (`webhook_url_file`), sans contenir l'URL elle-même.

---

## Démonstration

```bash
./scripts/test-alert.sh        # alerte de test de 5 minutes
```

1. Après environ 30 secondes, un message **FIRING** `TestAlerteKubeLab` arrive sur Discord.
2. Quelques minutes après la fin de l'alerte, un message **RESOLVED** arrive.

> **Déduplication :** relancer le script pendant que l'alerte est active
> n'envoie **pas** de second message. Mêmes labels = même alerte : Alertmanager
> la prolonge sans renotifier, ce qui évite d'être inondé pendant une panne.
> Attendre le message RESOLVED avant de refaire un test. *Testé le 30/11/2026 :
> message FIRING reçu sur Discord.*

Autres démonstrations possibles :

- **Logs :** Grafana → *Explore* → source **Loki** → requête
  `{namespace="keycloak"}`.
- **Alerte réelle :** arrêter un nœud worker. `TraefikInstanceDown` et les
  alertes Kubernetes standard se déclenchent en quelques minutes.

---

## Fichiers concernés

| Fichier | Contenu |
|---|---|
| `gitops/components/kube-prometheus-stack/values.yaml` | Prometheus, Grafana (SSO), Alertmanager (routage Discord) |
| `gitops/components/monitoring-config/base/servicemonitors.yaml` | Ce que Prometheus collecte en plus |
| `gitops/components/monitoring-config/base/alerting-rules.yaml` | Les 9 règles d'alerte du projet |
| `gitops/envs/lab/kube-prometheus-stack/` | URL de Grafana, secrets chiffrés (Grafana, Discord) |
| `gitops/components/loki/`, `gitops/components/alloy/` | Logs |
| `scripts/seal-alertmanager-discord.sh` | Chiffrement du webhook Discord |
| `scripts/test-alert.sh` | Alerte de test |

## Limites (lab)

- Rétention courte (3 jours) et stockage sur EFS : adapté au quota de 20 Go du
  groupe, pas à une production.
- Prometheus, Alertmanager et Loki ne sont pas exposés sur Internet : on y
  accède via Grafana. Le bonus kube-rbac-proxy (multi-locataire) reste à faire.
