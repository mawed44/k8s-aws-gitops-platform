#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Secrets de l'application Laravel, chiffrés en SealedSecrets.
#   ./scripts/seal-laravel-secrets.sh
#
# Génère (une seule fois) les mots de passe de la base et la clé Laravel,
# demande les identifiants GHCR (image privée), puis écrit 3 fichiers
# chiffrés dans gitops/envs/lab/laravel/ :
#   mysql-auth           MYSQL_ROOT_PASSWORD, MYSQL_DATABASE, MYSQL_USER, MYSQL_PASSWORD
#   laravel-app-secrets  APP_KEY, DB_PASSWORD (= MYSQL_PASSWORD)
#   ghcr-pull            identifiants du registre ghcr.io (imagePullSecret)
#
# Copie en clair : ~/kube-secrets-backup/laravel-secrets.env (hors Git).
# Relancer le script réutilise les mêmes valeurs (la base garde son mot de passe).
# ---------------------------------------------------------------------------
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/kube-lab.conf}"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="$REPO_ROOT/gitops/envs/lab/laravel"
BACKUP_DIR="$HOME/kube-secrets-backup"
ENV_FILE="$BACKUP_DIR/laravel-secrets.env"
NS=laravel

# Doit correspondre à database.name / database.username du chart
DB_NAME=app_database
DB_USER=app_user

kubectl get --raw /readyz >/dev/null 2>&1 || {
  echo "ERREUR : cluster injoignable (tunnel SSM lancé ? KUBECONFIG=$KUBECONFIG)" >&2
  exit 1
}

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

if [[ -f "$ENV_FILE" ]]; then
  echo "Valeurs reprises depuis $ENV_FILE"
  # shellcheck disable=SC1090
  source "$ENV_FILE"
else
  MYSQL_ROOT_PASSWORD=$(openssl rand -hex 24)
  DB_PASSWORD=$(openssl rand -hex 24)
  APP_KEY="base64:$(openssl rand -base64 32)"
  read -rp  "Utilisateur GitHub propriétaire de l'image (ex. valentinCHEEL) : " GHCR_USER
  read -rsp "Jeton GitHub (PAT classique, droit read:packages uniquement) : " GHCR_TOKEN
  echo
  [[ -n "$GHCR_USER" && -n "$GHCR_TOKEN" ]] || { echo "Identifiants GHCR vides" >&2; exit 1; }
  ( umask 077; cat > "$ENV_FILE" <<EOF
MYSQL_ROOT_PASSWORD='$MYSQL_ROOT_PASSWORD'
DB_PASSWORD='$DB_PASSWORD'
APP_KEY='$APP_KEY'
GHCR_USER='$GHCR_USER'
GHCR_TOKEN='$GHCR_TOKEN'
EOF
  )
fi

seal() { kubeseal --format yaml > "$OUT_DIR/$1"; echo "Écrit : $OUT_DIR/$1"; }

kubectl create secret generic mysql-auth -n "$NS" \
  --from-literal=MYSQL_ROOT_PASSWORD="$MYSQL_ROOT_PASSWORD" \
  --from-literal=MYSQL_DATABASE="$DB_NAME" \
  --from-literal=MYSQL_USER="$DB_USER" \
  --from-literal=MYSQL_PASSWORD="$DB_PASSWORD" \
  --dry-run=client -o yaml | seal sealed-mysql-auth.yaml

kubectl create secret generic laravel-app-secrets -n "$NS" \
  --from-literal=APP_KEY="$APP_KEY" \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --dry-run=client -o yaml | seal sealed-laravel-app-secrets.yaml

kubectl create secret docker-registry ghcr-pull -n "$NS" \
  --docker-server=ghcr.io \
  --docker-username="$GHCR_USER" \
  --docker-password="$GHCR_TOKEN" \
  --dry-run=client -o yaml | seal sealed-ghcr-pull.yaml

echo "Copie en clair (NE PAS commiter) : $ENV_FILE"
