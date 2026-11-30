#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Envoie une alerte de TEST à Alertmanager pour vérifier toute la chaîne
# jusqu'à Discord (démo de soutenance).
#   ./scripts/test-alert.sh            alerte de 5 minutes
#   ./scripts/test-alert.sh 2          alerte de 2 minutes
# Déroulé : message "FIRING" sur Discord après ~30 s (group_wait), puis
# message "RESOLVED" quelques minutes après la fin (group_interval 5 min).
# Utilise amtool, fourni dans l'image d'Alertmanager (rien à installer).
# Relancé PENDANT qu'une alerte de test est active : pas de nouveau message
# (déduplication : mêmes labels = même alerte, simplement prolongée).
# Attendre le message RESOLVED avant de refaire un test.
# ---------------------------------------------------------------------------
set -euo pipefail

export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/kube-lab.conf}"
MINUTES="${1:-5}"
POD=$(kubectl -n monitoring get pod -l app.kubernetes.io/name=alertmanager -o name | head -1)
[[ -n "$POD" ]] || { echo "Pod Alertmanager introuvable (tunnel ouvert ?)" >&2; exit 1; }
START=$(date -u +%Y-%m-%dT%H:%M:%SZ)
END=$(date -u -d "+${MINUTES} minutes" +%Y-%m-%dT%H:%M:%SZ)

# Valeurs entre guillemets : format attendu par le nouveau parseur d'amtool
kubectl -n monitoring exec "$POD" -c alertmanager -- amtool alert add \
  'alertname="TestAlerteKubeLab"' 'severity="warning"' 'namespace="monitoring"' \
  --annotation='summary="Alerte de test : la chaîne Prometheus → Alertmanager → Discord fonctionne"' \
  --annotation="description=\"Envoyée par scripts/test-alert.sh, active jusqu'à ${END} (UTC).\"" \
  --start="$START" \
  --end="$END" \
  --alertmanager.url=http://localhost:9093

echo "Alerte envoyée (fin : $END UTC). Elle doit apparaître sur Discord dans ~30 s."
echo "Liste des alertes actives :"
kubectl -n monitoring exec "$POD" -c alertmanager -- amtool alert query --alertmanager.url=http://localhost:9093
