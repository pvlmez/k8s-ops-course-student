#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Create the course kind cluster (Module 10 onwards):
#   - one control-plane and two worker nodes, pinned node image
#   - fixed localhost port mappings (see labs/files/kind/course-cluster.yaml)
#   - the local registry localhost:5001 usable from inside the cluster
#
#   ./scripts/create-cluster.sh            create (no-op if it already exists)
#   ./scripts/create-cluster.sh --recreate delete and create again
# -----------------------------------------------------------------------------
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need docker; need kind; need kubectl

CONFIG="${COURSE_ROOT}/labs/files/kind/course-cluster.yaml"

if [[ "${1:-}" == "--recreate" ]]; then
  info "Deleting cluster '${CLUSTER_NAME}'"
  kind delete cluster --name "${CLUSTER_NAME}"
fi

info "Local registry"
start_registry

if grep -qx "${CLUSTER_NAME}" <<<"$(kind get clusters 2>/dev/null)"; then
  ok "cluster '${CLUSTER_NAME}' already exists"
else
  info "Creating cluster '${CLUSTER_NAME}' (1-3 minutes)"
  kind create cluster --name "${CLUSTER_NAME}" --config "${CONFIG}" --image "${KIND_NODE_IMAGE}" --wait 180s
fi

info "Connecting the registry"
connect_registry_to_cluster "${CLUSTER_NAME}"

kubectl config use-context "kind-${CLUSTER_NAME}" >/dev/null
info "Ready:"
kubectl get nodes -o wide
