#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Tunnel SSM vers l'API Kubernetes : 127.0.0.1:6443 (poste) -> kube-1:6443
# Aucun port SSH/6443 ouvert sur Internet : tout passe par AWS Systems Manager.
#   ./scripts/k8s-tunnel.sh        (Ctrl+C pour fermer)
# ---------------------------------------------------------------------------
set -euo pipefail

PROFILE="${AWS_PROFILE:-kube}"
REGION="${AWS_REGION:-eu-west-2}"
LOCAL_PORT="${LOCAL_PORT:-6443}"

INSTANCE_ID=$(aws ec2 describe-instances \
  --profile "$PROFILE" --region "$REGION" \
  --filters "Name=tag:Name,Values=kube-1" "Name=tag:Project,Values=kube" \
            "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)

if [[ -z "$INSTANCE_ID" || "$INSTANCE_ID" == "None" ]]; then
  echo "kube-1 introuvable ou arrêtée (arrêt automatique à 21h ?)" >&2
  exit 1
fi

echo "Tunnel 127.0.0.1:${LOCAL_PORT} -> ${INSTANCE_ID}:6443 (Ctrl+C pour fermer)"
exec aws ssm start-session \
  --profile "$PROFILE" --region "$REGION" \
  --target "$INSTANCE_ID" \
  --document-name AWS-StartPortForwardingSession \
  --parameters "portNumber=6443,localPortNumber=${LOCAL_PORT}"
