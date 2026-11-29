#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Configuration OIDC de Headlamp chiffrée en SealedSecret (secret "headlamp-oidc").
# HEADLAMP_CLIENT_SECRET est déjà connu de dex (sso-secrets.env).
#   ./scripts/seal-headlamp-secrets.sh
# ---------------------------------------------------------------------------
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/gitops/platform/headlamp/sealed-secret.yaml"
SSO_ENV="$HOME/kube-secrets-backup/sso-secrets.env"
DOMAIN="18-168-180-31.sslip.io"

[[ -f "$OUT" ]] && { echo "$OUT existe déjà : supprime-le pour régénérer." >&2; exit 1; }
[[ -f "$SSO_ENV" ]] || { echo "$SSO_ENV introuvable (lancer seal-sso-secrets.sh avant)." >&2; exit 1; }

HEADLAMP_CLIENT_SECRET=$(grep '^HEADLAMP_CLIENT_SECRET=' "$SSO_ENV" | cut -d= -f2-)
[[ -n "$HEADLAMP_CLIENT_SECRET" ]] || { echo "HEADLAMP_CLIENT_SECRET absent de $SSO_ENV" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"
kubectl create secret generic headlamp-oidc --namespace headlamp \
  --from-literal=OIDC_CLIENT_ID=headlamp \
  --from-literal=OIDC_CLIENT_SECRET="$HEADLAMP_CLIENT_SECRET" \
  --from-literal=OIDC_ISSUER_URL="https://dex.$DOMAIN" \
  --from-literal=OIDC_SCOPES="openid,profile,email,groups" \
  --from-literal=OIDC_CALLBACK_URL="https://headlamp.$DOMAIN/oidc-callback" \
  --from-literal=OIDC_USE_PKCE=true \
  --dry-run=client -o yaml | kubeseal --format yaml > "$OUT"

echo "Écrit (à commiter) : $OUT"
