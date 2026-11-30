#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Secrets de Grafana chiffrés en SealedSecrets :
#  - grafana-admin : compte admin local (secours si Keycloak/dex sont indisponibles)
#  - grafana-oidc  : GRAFANA_CLIENT_SECRET (déjà connu de dex, sso-secrets.env)
#   ./scripts/seal-grafana-secrets.sh
# ---------------------------------------------------------------------------
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/gitops/envs/lab/kube-prometheus-stack/sealed-secrets.yaml"
BACKUP_DIR="$HOME/kube-secrets-backup"
SSO_ENV="$BACKUP_DIR/sso-secrets.env"
GRAFANA_ENV="$BACKUP_DIR/grafana-secrets.env"

[[ -f "$OUT" ]] && { echo "$OUT existe déjà : supprime-le pour régénérer." >&2; exit 1; }
[[ -f "$SSO_ENV" ]] || { echo "$SSO_ENV introuvable (lancer seal-sso-secrets.sh avant)." >&2; exit 1; }

GRAFANA_CLIENT_SECRET=$(grep '^GRAFANA_CLIENT_SECRET=' "$SSO_ENV" | cut -d= -f2-)
[[ -n "$GRAFANA_CLIENT_SECRET" ]] || { echo "GRAFANA_CLIENT_SECRET absent de $SSO_ENV" >&2; exit 1; }

if [[ ! -f "$GRAFANA_ENV" ]]; then
  echo "GRAFANA_ADMIN_PASSWORD=$(openssl rand -base64 32 | tr -dc 'A-Za-z0-9' | head -c 24)" > "$GRAFANA_ENV"
  chmod 600 "$GRAFANA_ENV"
fi
GRAFANA_ADMIN_PASSWORD=$(grep '^GRAFANA_ADMIN_PASSWORD=' "$GRAFANA_ENV" | cut -d= -f2-)

mkdir -p "$(dirname "$OUT")"
{
  kubectl create secret generic grafana-admin --namespace monitoring \
    --from-literal=admin-user=admin \
    --from-literal=admin-password="$GRAFANA_ADMIN_PASSWORD" \
    --dry-run=client -o yaml | kubeseal --format yaml
  echo "---"
  kubectl create secret generic grafana-oidc --namespace monitoring \
    --from-literal=GRAFANA_CLIENT_SECRET="$GRAFANA_CLIENT_SECRET" \
    --dry-run=client -o yaml | kubeseal --format yaml
} > "$OUT"

echo "Écrit (à commiter) : $OUT"
echo "Mot de passe admin Grafana en clair (NE PAS commiter) : $GRAFANA_ENV"
