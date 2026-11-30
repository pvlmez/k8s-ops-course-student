# Shared helpers for the course scripts. Source it, don't run it.
# shellcheck shell=bash

COURSE_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../versions.env
source "${COURSE_ROOT}/versions.env"

export PATH="${HOME}/.arkade/bin:${PATH}"

if [[ -t 1 ]]; then
  C_RESET=$'\e[0m'; C_BOLD=$'\e[1m'; C_RED=$'\e[31m'; C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'; C_BLUE=$'\e[36m'
else
  C_RESET=''; C_BOLD=''; C_RED=''; C_GREEN=''; C_YELLOW=''; C_BLUE=''
fi

info()    { printf '%s==>%s %s\n' "${C_BLUE}${C_BOLD}" "${C_RESET}" "$*"; }
ok()      { printf '  %s✔%s %s\n' "${C_GREEN}" "${C_RESET}" "$*"; }
warn()    { printf '  %s!%s %s\n' "${C_YELLOW}" "${C_RESET}" "$*"; }
fail()    { printf '  %s✘%s %s\n' "${C_RED}" "${C_RESET}" "$*"; }
die()     { printf '%sERROR:%s %s\n' "${C_RED}${C_BOLD}" "${C_RESET}" "$*" >&2; exit 1; }

need() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' not found. Did you run ./scripts/install-tools.sh and open a new terminal?"
}

is_wsl() { grep -qi microsoft /proc/sys/kernel/osrelease 2>/dev/null; }

registry_running() {
  [[ "$(docker inspect -f '{{.State.Running}}' "${REGISTRY_NAME}" 2>/dev/null || true)" == "true" ]]
}

start_registry() {
  if registry_running; then
    ok "local registry '${REGISTRY_NAME}' already running on localhost:${REGISTRY_PORT}"
  else
    docker rm -f "${REGISTRY_NAME}" >/dev/null 2>&1 || true
    docker run -d --restart=always \
      -p "127.0.0.1:${REGISTRY_PORT}:5000" \
      --network bridge --name "${REGISTRY_NAME}" \
      "${REGISTRY_IMAGE}" >/dev/null
    ok "local registry started on localhost:${REGISTRY_PORT}"
  fi
}

# Wire the local registry into a kind cluster: containerd on every node is told
# that "localhost:5001" means the registry container, and the registry joins
# the "kind" Docker network. See https://kind.sigs.k8s.io/docs/user/local-registry/
connect_registry_to_cluster() {
  local cluster="$1" node dir="/etc/containerd/certs.d/localhost:${REGISTRY_PORT}"
  for node in $(kind get nodes --name "${cluster}"); do
    docker exec "${node}" mkdir -p "${dir}"
    printf '[host."http://%s:5000"]\n' "${REGISTRY_NAME}" | docker exec -i "${node}" cp /dev/stdin "${dir}/hosts.toml"
  done
  if [[ "$(docker inspect -f '{{json .NetworkSettings.Networks.kind}}' "${REGISTRY_NAME}")" == "null" ]]; then
    docker network connect kind "${REGISTRY_NAME}"
  fi
  kubectl --context "kind-${cluster}" apply -f - >/dev/null <<EOF
apiVersion: v1
kind: ConfigMap
metadata:
  name: local-registry-hosting
  namespace: kube-public
data:
  localRegistryHosting.v1: |
    host: "localhost:${REGISTRY_PORT}"
    help: "https://kind.sigs.k8s.io/docs/user/local-registry/"
EOF
  ok "local registry connected to cluster '${cluster}'"
}
