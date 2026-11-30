#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Secrets OIDC de dex et des outils, chiffrés en SealedSecrets.
#   ./scripts/seal-sso-secrets.sh
# Réutilise DEX_CLIENT_SECRET (déjà connu de Keycloak) et génère les secrets
# des clients argocd / grafana / headlamp.
# - gitops/envs/lab/dex/sealed-secret.yaml     -> dex (tous les secrets clients)
# - gitops/envs/lab/argocd/sealed-secret.yaml  -> Argo CD (son secret client)
# - ~/kube-secrets-backup/sso-secrets.env      -> copie EN CLAIR, hors Git
#   (GRAFANA/HEADLAMP_CLIENT_SECRET serviront aux étapes suivantes)
# ---------------------------------------------------------------------------
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKUP_DIR="$HOME/kube-secrets-backup"
KC_ENV="$BACKUP_DIR/keycloak-secrets.env"
SSO_ENV="$BACKUP_DIR/sso-secrets.env"
DEX_OUT="$REPO_ROOT/gitops/envs/lab/dex/sealed-secret.yaml"
ARGO_OUT="$REPO_ROOT/gitops/envs/lab/argocd/sealed-secret.yaml"

for f in "$DEX_OUT" "$ARGO_OUT"; do
  [[ -f "$f" ]] && { echo "$f existe déjà : supprime-le pour régénérer." >&2; exit 1; }
done
[[ -f "$KC_ENV" ]] || { echo "$KC_ENV introuvable (lancer seal-keycloak-secrets.sh avant)." >&2; exit 1; }

gen() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 40; }

DEX_CLIENT_SECRET=$(grep '^DEX_CLIENT_SECRET=' "$KC_ENV" | cut -d= -f2-)
[[ -n "$DEX_CLIENT_SECRET" ]] || { echo "DEX_CLIENT_SECRET absent de $KC_ENV" >&2; exit 1; }

if [[ ! -f "$SSO_ENV" ]]; then
  cat > "$SSO_ENV" <<EOF
DEX_CLIENT_SECRET=$DEX_CLIENT_SECRET
ARGOCD_CLIENT_SECRET=$(gen)
GRAFANA_CLIENT_SECRET=$(gen)
HEADLAMP_CLIENT_SECRET=$(gen)
EOF
  chmod 600 "$SSO_ENV"
fi
ARGOCD_CLIENT_SECRET=$(grep '^ARGOCD_CLIENT_SECRET=' "$SSO_ENV" | cut -d= -f2-)

mkdir -p "$(dirname "$DEX_OUT")" "$(dirname "$ARGO_OUT")"

# dex : tous les secrets clients (variables d'environnement)
kubectl create secret generic dex-secrets \
  --namespace dex --from-env-file="$SSO_ENV" \
  --dry-run=client -o yaml \
  | kubeseal --format yaml > "$DEX_OUT"

# Argo CD : le label part-of=argocd est OBLIGATOIRE pour que
# la référence $argocd-oidc:clientSecret de argocd-cm soit résolue
kubectl create secret generic argocd-oidc \
  --namespace argocd --from-literal=clientSecret="$ARGOCD_CLIENT_SECRET" \
  --dry-run=client -o yaml \
  | kubectl label --local -f - app.kubernetes.io/part-of=argocd -o yaml \
  | kubeseal --format yaml > "$ARGO_OUT"

echo "Écrits (à commiter) : $DEX_OUT, $ARGO_OUT"
echo "Copie en clair (NE PAS commiter) : $SSO_ENV"
