#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Sauvegarde des clés privées du contrôleur Sealed Secrets (HORS du dépôt Git).
# Sans elles, un cluster recréé ne pourrait plus déchiffrer les SealedSecrets.
#   ./scripts/backup-sealed-secrets-key.sh
# Restauration sur un nouveau cluster (avant d'installer le contrôleur) :
#   kubectl apply -f <fichier> && kubectl -n kube-system delete pod -l app.kubernetes.io/name=sealed-secrets
# ---------------------------------------------------------------------------
set -euo pipefail

BACKUP_DIR="${BACKUP_DIR:-$HOME/kube-secrets-backup}"
FILE="$BACKUP_DIR/sealed-secrets-master-$(date +%Y%m%d-%H%M%S).yaml"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"

kubectl get secret -n kube-system \
  -l sealedsecrets.bitnami.com/sealed-secrets-key \
  -o yaml > "$FILE"
chmod 600 "$FILE"

COUNT=$(grep -c "kind: Secret" "$FILE" || true)
echo "Sauvegarde : $FILE ($COUNT clé(s))"
echo "Copie ce fichier dans un endroit sûr (gestionnaire de mots de passe, clé USB)."
echo "Ne JAMAIS le commiter : il permet de déchiffrer tous les secrets."
