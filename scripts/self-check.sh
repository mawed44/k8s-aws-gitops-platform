#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Auto-vérification de la plateforme (checklist de soutenance).
#   ./scripts/self-check.sh
# Prérequis : tunnel SSM ouvert (scripts/k8s-tunnel.sh), kubectl, curl, jq.
# Code de sortie = nombre de vérifications en échec.
# ---------------------------------------------------------------------------
set -uo pipefail

# Kubeconfig du projet par défaut (évite de viser Docker Desktop par erreur)
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/kube-lab.conf}"

DOMAIN="${DOMAIN:-18-168-180-31.sslip.io}"
FAIL=0
ok()   { printf '  \033[32m✔\033[0m %s\n' "$1"; }
ko()   { printf '  \033[31m✘\033[0m %s\n' "$1"; FAIL=$((FAIL + 1)); }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else ko "$1"; fi; }
title() { printf '\n\033[1m%s\033[0m\n' "$1"; }

# Sans accès à l'API, toutes les vérifications kubectl seraient fausses
# (listes vides interprétées comme "aucune erreur") : on s'arrête.
if ! kubectl get --raw /readyz >/dev/null 2>&1; then
  printf '\033[31mAPI Kubernetes injoignable\033[0m (KUBECONFIG=%s)\n' "$KUBECONFIG"
  printf '  1. tunnel ouvert ?        ./scripts/k8s-tunnel.sh\n'
  printf '  2. session AWS valide ?   aws login --profile kube --region eu-west-2 --remote\n'
  exit 99
fi

title "1. Cluster"
NODES_READY=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2=="Ready"' | wc -l)
[[ "$NODES_READY" -eq 3 ]] && ok "3 nœuds Ready" || ko "nœuds Ready : $NODES_READY/3"
check "kube-1 control plane schedulable (pas de taint NoSchedule)" \
  "! kubectl get node kube-1 -o jsonpath='{.spec.taints}' | grep -q NoSchedule"
BAD_PODS=$(kubectl get pods -A --no-headers 2>/dev/null | grep -v -E 'Running|Completed' | wc -l)
[[ "$BAD_PODS" -eq 0 ]] && ok "aucun pod en erreur" || ko "$BAD_PODS pod(s) en erreur"
check "metrics-server répond (kubectl top)" "kubectl top nodes"

title "2. GitOps (Argo CD)"
APPS=$(kubectl get applications -n argocd -o json 2>/dev/null)
TOTAL=$(jq '.items | length' <<<"$APPS")
NOK=$(jq -r '.items[] | select(.status.sync.status!="Synced" or .status.health.status!="Healthy") | .metadata.name' <<<"$APPS")
[[ -z "$NOK" ]] && ok "$TOTAL applications Synced/Healthy" || ko "applications KO : $(tr '\n' ' ' <<<"$NOK")"

title "3. Certificats TLS (cert-manager / Let's Encrypt)"
CERTS=$(kubectl get certificates -A -o json 2>/dev/null)
CNOK=$(jq -r '.items[] | select(any(.status.conditions[]?; .type=="Ready" and .status=="True") | not) | .metadata.namespace+"/"+.metadata.name' <<<"$CERTS")
[[ -z "$CNOK" ]] && ok "$(jq '.items|length' <<<"$CERTS") certificats Ready" || ko "certificats KO : $CNOK"

title "4. Points d'entrée HTTPS (via l'EIP)"
for host in argocd keycloak dex grafana headlamp; do
  url="https://$host.$DOMAIN"
  [[ $host == dex ]] && url="$url/.well-known/openid-configuration"
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url")
  [[ "$code" =~ ^(200|302|303)$ ]] && ok "$host → HTTP $code" || ko "$host → HTTP $code"
done
check "HTTP redirigé vers HTTPS" \
  "curl -s -o /dev/null -w '%{http_code}' http://argocd.$DOMAIN | grep -q -E '30[18]'"

title "5. Sécurité"
check "SSO : issuer OIDC dex publié" \
  "curl -sf https://dex.$DOMAIN/.well-known/openid-configuration | jq -e '.issuer'"
check "RBAC OIDC : groupes Keycloak liés (oidc:platform-admins...)" \
  "kubectl get clusterrolebinding oidc-platform-admins oidc-developers-edit oidc-viewers-view"
VAP=$(kubectl get validatingadmissionpolicies --no-headers 2>/dev/null | wc -l)
[[ "$VAP" -ge 3 ]] && ok "$VAP ValidatingAdmissionPolicies" || ko "ValidatingAdmissionPolicies : $VAP"
NP=$(kubectl get networkpolicies -A --no-headers 2>/dev/null | wc -l)
[[ "$NP" -ge 1 ]] && ok "$NP NetworkPolicies" || ko "aucune NetworkPolicy"
check "Pod Security 'restricted' sur keycloak" \
  "kubectl get ns keycloak -o jsonpath='{.metadata.labels}' | grep -q '\"pod-security.kubernetes.io/enforce\":\"restricted\"'"
check "Sealed Secrets : contrôleur prêt" \
  "kubectl -n kube-system rollout status deploy/sealed-secrets-controller --timeout=5s"

title "6. Stockage et observabilité"
PVC_NOK=$(kubectl get pvc -A --no-headers 2>/dev/null | awk '$3!="Bound"' | wc -l)
[[ "$PVC_NOK" -eq 0 ]] && ok "tous les PVC Bound (EFS)" || ko "$PVC_NOK PVC non Bound"
TARGETS=$(kubectl get --raw "/api/v1/namespaces/monitoring/services/kube-prometheus-stack-prometheus:9090/proxy/api/v1/targets" 2>/dev/null)
DOWN=$(jq '[.data.activeTargets[] | select(.health!="up")] | length' <<<"$TARGETS" 2>/dev/null || echo "?")
[[ "$DOWN" == "0" ]] && ok "Prometheus : toutes les cibles UP" || ko "Prometheus : $DOWN cible(s) DOWN"
check "Loki prêt" \
  "kubectl get --raw /api/v1/namespaces/monitoring/services/loki:3100/proxy/ready | grep -q ready"

printf '\n'
if [[ $FAIL -eq 0 ]]; then
  printf '\033[32mTout est OK.\033[0m\n'
else
  printf '\033[31m%d vérification(s) en échec.\033[0m\n' "$FAIL"
fi
exit "$FAIL"
