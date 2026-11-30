#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Génère des mots de passe aléatoires pour Keycloak et les CHIFFRE en
# SealedSecret (seul le cluster peut les déchiffrer).
#   ./scripts/seal-keycloak-secrets.sh
# - gitops/envs/lab/keycloak/sealed-secret.yaml  -> à commiter (chiffré)
# - ~/kube-secrets-backup/keycloak-secrets.env   -> copie EN CLAIR, hors Git
#   (mots de passe de connexion, DEX_CLIENT_SECRET réutilisé pour dex)
# ---------------------------------------------------------------------------
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/gitops/envs/lab/keycloak/sealed-secret.yaml"
BACKUP_DIR="$HOME/kube-secrets-backup"
ENV_FILE="$BACKUP_DIR/keycloak-secrets.env"

if [[ -f "$OUT" ]]; then
  echo "$OUT existe déjà : supprime-le d'abord pour régénérer les secrets." >&2
  exit 1
fi

gen() { openssl rand -base64 32 | tr -dc 'A-Za-z0-9' | head -c "${1:-24}"; }

mkdir -p "$BACKUP_DIR" && chmod 700 "$BACKUP_DIR"
cat > "$ENV_FILE" <<EOF
KC_BOOTSTRAP_ADMIN_PASSWORD=$(gen 24)
KC_DB_PASSWORD=$(gen 32)
DEX_CLIENT_SECRET=$(gen 40)
KC_USER_ADMIN_PASSWORD=$(gen 16)
KC_USER_DEV_PASSWORD=$(gen 16)
KC_USER_VIEWER_PASSWORD=$(gen 16)
EOF
chmod 600 "$ENV_FILE"

kubectl create secret generic keycloak-secrets \
  --namespace keycloak \
  --from-env-file="$ENV_FILE" \
  --dry-run=client -o yaml \
  | kubeseal --format yaml > "$OUT"

echo "SealedSecret écrit : $OUT (à commiter)"
echo "Mots de passe en clair : $ENV_FILE (NE PAS commiter)"
