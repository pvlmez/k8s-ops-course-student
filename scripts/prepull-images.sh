#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Pull every image the course uses, so demos and labs don't wait on downloads
# and ten laptops don't hit Docker Hub at the same moment. Run in Lab 0, ideally
# before the course starts.
# -----------------------------------------------------------------------------
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need docker

IMAGES=(
  "${KIND_NODE_IMAGE}"
  "${REGISTRY_IMAGE}"
  "${PODINFO_IMAGE}:${PODINFO_VERSION}"
  "${PODINFO_IMAGE}:${PODINFO_PREVIOUS_VERSION}"
  "${REDIS_IMAGE}"
  "${NGINX_IMAGE}"
  "${ALPINE_IMAGE}"
  "${BUSYBOX_IMAGE}"
  "${POSTGRES_IMAGE}"
  "${PYTHON_GOOD_IMAGE}"
  "${PYTHON_BAD_IMAGE}"
  "hello-world:latest"
)

info "Pulling ${#IMAGES[@]} images (kind node and python:latest are large - be patient)"
failed=()
for img in "${IMAGES[@]}"; do
  if out=$(docker pull --quiet "${img}" 2>&1); then
    ok "${img%@*}"
  else
    fail "${img}"
    printf '%s\n' "${out}" | tail -n 2 | sed 's/^/      /'
    failed+=("${img}")
  fi
done

# trivy's vulnerability database (Module 4) - tens of MB, once per laptop
if command -v trivy >/dev/null 2>&1; then
  if out=$(trivy image --download-db-only --quiet 2>&1); then ok "trivy vulnerability database"
  else fail "trivy vulnerability database"; printf '%s\n' "${out}" | tail -n 2 | sed 's/^/      /'; failed+=("trivy-db"); fi
else
  warn "trivy not installed yet - run ./scripts/install-tools.sh, then this script again"
fi

echo
if ((${#failed[@]})); then
  warn "Failed: ${failed[*]}"
  warn "Check: docker pull ${failed[0]}   (Docker Hub rate limits? proxy?)"
  exit 1
fi
info "All images present. 'docker images' lists them."
