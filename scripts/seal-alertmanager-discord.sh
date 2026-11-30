#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Webhook Discord d'Alertmanager, chiffré en SealedSecret.
#   ./scripts/seal-alertmanager-discord.sh
# L'URL du webhook est demandée (saisie masquée) : quiconque la possède peut
# écrire dans le salon Discord, elle ne doit donc jamais être en clair dans Git.
# Copie en clair : ~/kube-secrets-backup/alertmanager-discord.env (hors Git).
# ---------------------------------------------------------------------------
set -euo pipefail

# Kubeconfig du projet par défaut (évite de viser Docker Desktop par erreur)
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/kube-lab.conf}"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO_ROOT/gitops/envs/lab/kube-prometheus-stack/sealed-alertmanager-discord.yaml"
BACKUP_DIR="$HOME/kube-secrets-backup"
ENV_FILE="$BACKUP_DIR/alertmanager-discord.env"

if [[ -f "$ENV_FILE" ]]; then
  WEBHOOK_URL=$(grep '^DISCORD_WEBHOOK_URL=' "$ENV_FILE" | cut -d= -f2-)
  echo "Webhook repris depuis $ENV_FILE"
else
  read -rsp "URL du webhook Discord (saisie masquée) : " WEBHOOK_URL
  echo
fi

# Format complet attendu : https://discord.com/api/webhooks/<id>/<jeton>
# (refuse aussi une URL collée plusieurs fois ou tronquée)
[[ "$WEBHOOK_URL" =~ ^https://(discord\.com|discordapp\.com)/api/webhooks/[0-9]+/[A-Za-z0-9_-]+$ ]] || {
  echo "URL invalide : attendu https://discord.com/api/webhooks/<id>/<jeton> (une seule fois)" >&2
  echo "Si elle vient de $ENV_FILE, supprime ce fichier et relance." >&2
  exit 1
}

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
( umask 077; echo "DISCORD_WEBHOOK_URL=$WEBHOOK_URL" > "$ENV_FILE" )

# Fichier monté dans Alertmanager : /etc/alertmanager/secrets/alertmanager-discord/webhook-url
kubectl create secret generic alertmanager-discord --namespace monitoring \
  --from-literal=webhook-url="$WEBHOOK_URL" \
  --dry-run=client -o yaml | kubeseal --format yaml > "$OUT"

echo "Écrit (à commiter) : $OUT"
echo "Copie en clair (NE PAS commiter) : $ENV_FILE"
