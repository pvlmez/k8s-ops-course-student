#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Install the course CLI tools with arkade, at the versions in versions.env,
# and set up the shell (PATH, kubectl completion, the `k` alias).
#
# Safe to run more than once. Used in Lab 0.
#
#   ./scripts/install-tools.sh            install everything
#   ./scripts/install-tools.sh --shell    only (re)write the shell setup
# -----------------------------------------------------------------------------
set -euo pipefail
source "$(dirname "$0")/lib.sh"

setup_shell() {
  local rc="${HOME}/.bashrc" marker="# >>> k8s-ops-course >>>"
  if grep -qF "${marker}" "${rc}" 2>/dev/null; then
    ok "shell setup already present in ~/.bashrc"
    return
  fi
  cat >> "${rc}" <<'EOF'

# >>> k8s-ops-course >>>
export PATH="$HOME/.arkade/bin:$PATH"
if command -v kubectl >/dev/null 2>&1; then
  source <(kubectl completion bash)
  alias k=kubectl
  complete -o default -F __start_kubectl k
fi
command -v helm >/dev/null 2>&1 && source <(helm completion bash)
command -v kind >/dev/null 2>&1 && source <(kind completion bash)
# <<< k8s-ops-course <<<
EOF
  ok "added PATH, completion and alias 'k' to ~/.bashrc"
}

if [[ "${1:-}" == "--shell" ]]; then setup_shell; exit 0; fi

info "Checking arkade"
if ! command -v arkade >/dev/null 2>&1; then
  die "arkade is not installed. Run:  curl -sLS https://get.arkade.dev | sudo sh"
fi
ok "arkade $(arkade version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)"

# tool@version pairs - arkade downloads each binary into ~/.arkade/bin
TOOLS=(
  "kind@${KIND_VERSION}"
  "kubectl@${KUBECTL_VERSION}"
  "helm@${HELM_VERSION}"
  "k9s@${K9S_VERSION}"
  "stern@${STERN_VERSION}"
  "kubectx@${KUBECTX_VERSION}"
  "kubens@${KUBECTX_VERSION}"
  "jq@${JQ_VERSION}"
  "yq@${YQ_VERSION}"
  "dive@${DIVE_VERSION}"
  "trivy@${TRIVY_VERSION}"
  "hadolint@${HADOLINT_VERSION}"
  "kubeconform@${KUBECONFORM_VERSION}"
)

info "Installing ${#TOOLS[@]} tools into ~/.arkade/bin"
failed=()
for t in "${TOOLS[@]}"; do
  if out=$(arkade get "${t}" --quiet --progress=false 2>&1); then
    ok "${t}"
  else
    fail "${t}"
    printf '%s\n' "${out}" | tail -n 3 | sed 's/^/      /'
    failed+=("${t}")
  fi
done

# cloud-provider-kind is the one course tool arkade doesn't know about, so we
# fetch the pinned GitHub release ourselves and verify its checksum.
install_cloud_provider_kind() {
  local v="${CLOUD_PROVIDER_KIND_VERSION#v}" dest="${HOME}/.arkade/bin/cloud-provider-kind"
  local base="https://github.com/kubernetes-sigs/cloud-provider-kind/releases/download/${CLOUD_PROVIDER_KIND_VERSION}"
  local tgz="cloud-provider-kind_${v}_linux_amd64.tar.gz" tmp
  if [[ -x "$dest" ]] && grep -q "$v" <<<"$("$dest" version 2>/dev/null)"; then
    ok "cloud-provider-kind@${CLOUD_PROVIDER_KIND_VERSION} (already installed)"; return 0
  fi
  tmp=$(mktemp -d)
  if curl -fsSL -o "${tmp}/${tgz}" "${base}/${tgz}" \
     && curl -fsSL -o "${tmp}/checksums.txt" "${base}/cloud-provider-kind_${v}_checksums.txt" \
     && (cd "$tmp" && grep " ${tgz}\$" checksums.txt | sha256sum -c --quiet -) \
     && tar -xzf "${tmp}/${tgz}" -C "$tmp" cloud-provider-kind \
     && install -m 0755 "${tmp}/cloud-provider-kind" "$dest"; then
    ok "cloud-provider-kind@${CLOUD_PROVIDER_KIND_VERSION} (GitHub release, checksum verified)"
  else
    fail "cloud-provider-kind@${CLOUD_PROVIDER_KIND_VERSION}"
    failed+=("cloud-provider-kind")
  fi
  rm -rf "$tmp"
}
mkdir -p "${HOME}/.arkade/bin"
install_cloud_provider_kind

info "Shell setup"
setup_shell

echo
if ((${#failed[@]})); then
  warn "Some tools failed to install: ${failed[*]}"
  warn "Retry one with:  arkade get <tool>@<version>   (check proxy / internet access)"
  exit 1
fi
info "Done. Open a NEW terminal (or run: source ~/.bashrc), then check with:"
echo "    kind version && kubectl version --client && helm version --short"
