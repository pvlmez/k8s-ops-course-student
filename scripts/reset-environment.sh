#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Get back to a clean state between deliveries (or when a lab went sideways).
#
#   ./scripts/reset-environment.sh            delete course clusters + lab containers
#   ./scripts/reset-environment.sh --all      also remove the registry and prune images
# -----------------------------------------------------------------------------
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need docker

info "Stopping cloud-provider-kind"
"$(dirname "$0")/start-cloud-provider.sh" --stop >/dev/null 2>&1 || true
pkill -f '^(\S*/)?cloud-provider-kind( |$)' 2>/dev/null && ok "stopped" || ok "not running"
ids=$(docker ps -aq --filter label=io.x-k8s.cloud-provider-kind.cluster)
if [[ -n "${ids}" ]]; then docker rm -f ${ids} >/dev/null; ok "removed load balancer containers"; fi

info "Deleting kind clusters"
if command -v kind >/dev/null 2>&1; then
  for c in "${CLUSTER_NAME}" course-validate; do
    if grep -qx "$c" <<<"$(kind get clusters 2>/dev/null)"; then kind delete cluster --name "$c"; ok "deleted $c"; fi
  done
fi

info "Removing lab containers (label course=k8s-ops)"
ids=$(docker ps -aq --filter label=course=k8s-ops)
if [[ -n "${ids}" ]]; then docker rm -f ${ids} >/dev/null; ok "removed"; else ok "none found"; fi

if [[ "${1:-}" == "--all" ]]; then
  info "Removing registry and pruning"
  docker rm -f "${REGISTRY_NAME}" >/dev/null 2>&1 || true
  docker system prune -af --volumes
fi
info "Done."
