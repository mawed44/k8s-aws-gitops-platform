#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Sauvegarde, HORS du dépôt Git, de ce qu'un cluster neuf doit récupérer :
#   1. les clés privées du contrôleur Sealed Secrets (indispensable : sans
#      elles, plus aucun SealedSecret de Git ne peut être déchiffré) ;
#   2. les certificats TLS émis par cert-manager (confort : évite de
#      redemander des certificats à Let's Encrypt, limité à 5 par semaine).
#   ./scripts/backup-sealed-secrets-key.sh
# Restauration : automatique, rôle Ansible platform_restore (playbook 04).
# ---------------------------------------------------------------------------
set -euo pipefail

# Kubeconfig du projet par défaut (évite de viser Docker Desktop par erreur)
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/kube-lab.conf}"

BACKUP_DIR="${BACKUP_DIR:-$HOME/kube-secrets-backup}"
STAMP=$(date +%Y%m%d-%H%M%S)
KEYS_FILE="$BACKUP_DIR/sealed-secrets-master-$STAMP.yaml"
TLS_FILE="$BACKUP_DIR/tls-certificates-$STAMP.yaml"

mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR"
umask 077

# On écrit d'abord dans des fichiers temporaires : en cas d'échec, aucun
# fichier vide ou partiel ne doit devenir la « dernière sauvegarde ».
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

kubectl cluster-info >/dev/null 2>&1 || {
  echo "ERREUR : cluster injoignable (tunnel ouvert ? KUBECONFIG=$KUBECONFIG)" >&2
  exit 1
}

# 1. Clés Sealed Secrets
kubectl get secret -n kube-system \
  -l sealedsecrets.bitnami.com/sealed-secrets-key \
  -o yaml > "$TMP/keys.yaml"
KEYS=$(grep -c "kind: Secret" "$TMP/keys.yaml" || true)
if [[ "$KEYS" -eq 0 ]]; then
  echo "ERREUR : aucune clé Sealed Secrets trouvée dans ce cluster" >&2
  exit 1
fi

# 2. Certificats TLS gérés par cert-manager (JSON = YAML valide)
kubectl get secrets -A --field-selector type=kubernetes.io/tls -o json \
  | jq '{apiVersion: "v1", kind: "List",
         items: [.items[] | select(.metadata.annotations["cert-manager.io/certificate-name"])]}' \
  > "$TMP/tls.yaml"
CERTS=$(jq '.items | length' "$TMP/tls.yaml")

mv "$TMP/keys.yaml" "$KEYS_FILE"
mv "$TMP/tls.yaml" "$TLS_FILE"

echo "Clés Sealed Secrets : $KEYS_FILE ($KEYS clé(s))"
echo "Certificats TLS     : $TLS_FILE ($CERTS certificat(s))"
echo "Copie ce dossier dans un endroit sûr (gestionnaire de mots de passe, clé USB)."
echo "Ne JAMAIS le commiter : il permet de déchiffrer tous les secrets."
