#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Catch-up for Lab 17: install the Gateway API CRDs and Traefik (pinned
# versions from versions.env) into the current kubectl context.
#
#   ./scripts/install-gateway.sh
#
# Afterwards: http://localhost reaches the Gateway (NodePort 30080 -> port 80).
# -----------------------------------------------------------------------------
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need kubectl; need helm

info "Context: $(kubectl config current-context)"
info "Gateway API CRDs ${GATEWAY_API_VERSION} (standard channel)"
kubectl apply --server-side -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml" >/dev/null
ok "CRDs installed"

info "Traefik chart ${TRAEFIK_CHART_VERSION}"
helm repo add traefik https://traefik.github.io/charts --force-update >/dev/null
helm upgrade --install traefik traefik/traefik --version "${TRAEFIK_CHART_VERSION}" \
  -n traefik --create-namespace -f "${COURSE_ROOT}/labs/files/traefik/values.yaml" --wait --timeout 5m >/dev/null
ok "Traefik installed"
kubectl get gatewayclass,gateway -A
