#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Ajoute un utilisateur "oidc" au kubeconfig local : kubectl s'authentifie
# via le navigateur (dex -> Keycloak) grâce au plugin kubelogin.
#   ./scripts/setup-kubelogin.sh
#   kubectl --context kube-lab-oidc get nodes    (ouvre la page de connexion)
# Le contexte admin (certificat) reste disponible en secours.
# ---------------------------------------------------------------------------
set -euo pipefail

ISSUER="https://dex.18-168-180-31.sslip.io"
KUBELOGIN_VERSION="${KUBELOGIN_VERSION:-v1.36.5}"
KUBECONFIG_FILE="${KUBECONFIG:-$HOME/.kube/kube-lab.conf}"

if ! command -v kubectl-oidc_login >/dev/null 2>&1; then
  echo "Installation de kubelogin ${KUBELOGIN_VERSION}..."
  tmp=$(mktemp -d)
  curl -sSfL -o "$tmp/kubelogin.zip" \
    "https://github.com/int128/kubelogin/releases/download/${KUBELOGIN_VERSION}/kubelogin_linux_amd64.zip"
  (cd "$tmp" && unzip -q kubelogin.zip kubelogin)
  sudo install -m 0755 "$tmp/kubelogin" /usr/local/bin/kubectl-oidc_login
  rm -rf "$tmp"
fi

CLUSTER=$(kubectl --kubeconfig "$KUBECONFIG_FILE" config view -o jsonpath='{.clusters[0].name}')

kubectl --kubeconfig "$KUBECONFIG_FILE" config set-credentials oidc \
  --exec-api-version=client.authentication.k8s.io/v1 \
  --exec-interactive-mode=IfAvailable \
  --exec-command=kubectl \
  --exec-arg=oidc-login \
  --exec-arg=get-token \
  --exec-arg=--oidc-issuer-url="$ISSUER" \
  --exec-arg=--oidc-client-id=kubernetes \
  --exec-arg=--oidc-extra-scope=email \
  --exec-arg=--oidc-extra-scope=profile \
  --exec-arg=--oidc-extra-scope=groups \
  --exec-arg=--skip-open-browser

kubectl --kubeconfig "$KUBECONFIG_FILE" config set-context kube-lab-oidc \
  --cluster="$CLUSTER" --user=oidc

echo "Contexte 'kube-lab-oidc' ajouté dans $KUBECONFIG_FILE"
echo "Test : kubectl --context kube-lab-oidc get nodes"
echo "(ouvre l'URL http://localhost:8000 affichée dans ton navigateur Windows)"
