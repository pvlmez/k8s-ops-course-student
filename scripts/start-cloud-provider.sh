#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Run cloud-provider-kind: it gives LoadBalancer Services in kind a real
# EXTERNAL-IP, the way a cloud provider would (Module 13 onwards).
#
#   ./scripts/start-cloud-provider.sh               run in this terminal (Ctrl+C stops it)
#   ./scripts/start-cloud-provider.sh --background  run in the background, log to a file
#   ./scripts/start-cloud-provider.sh --status      is it running?
#   ./scripts/start-cloud-provider.sh --stop        stop the background copy
#
# On Docker Desktop the EXTERNAL-IP (172.18.x.x) is NOT reachable from Windows.
# Port-mapping mode publishes each load balancer on a random localhost port.
# Find it with:
#   ./scripts/lb-url.sh <service> [namespace]
#
# Gateway API support is disabled: the course uses Traefik for that (Module 17).
# Docs: https://github.com/kubernetes-sigs/cloud-provider-kind
# -----------------------------------------------------------------------------
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need cloud-provider-kind; need docker

STATE_DIR="${HOME}/.cache/k8s-ops-course"
PIDFILE="${STATE_DIR}/cloud-provider-kind.pid"
LOGFILE="${STATE_DIR}/cloud-provider-kind.log"
ARGS=(--enable-lb-port-mapping --gateway-channel disabled)
mkdir -p "${STATE_DIR}"

running_pid() {
  local pid
  pid=$(cat "${PIDFILE}" 2>/dev/null || true)
  [[ -n "$pid" ]] && grep -q cloud-provider <<<"$(ps -p "$pid" -o comm= 2>/dev/null)" && echo "$pid"
  return 0
}

case "${1:-}" in
  --status)
    if pid=$(running_pid) && [[ -n "$pid" ]]; then ok "running in the background (PID $pid, log: $LOGFILE)"
    elif pgrep -f '^(\S*/)?cloud-provider-kind( |$)' >/dev/null; then ok "running in a terminal"
    else warn "not running - LoadBalancer Services will stay <pending>"; fi
    ;;
  --stop)
    if pid=$(running_pid) && [[ -n "$pid" ]]; then kill "$pid"; rm -f "$PIDFILE"; ok "stopped (PID $pid)"
    else warn "no background copy running"; fi
    ;;
  --background)
    if pid=$(running_pid) && [[ -n "$pid" ]]; then ok "already running (PID $pid)"; exit 0; fi
    nohup cloud-provider-kind "${ARGS[@]}" >"${LOGFILE}" 2>&1 &
    echo $! > "${PIDFILE}"
    sleep 2
    if pid=$(running_pid) && [[ -n "$pid" ]]; then ok "running in the background (PID $pid)"; echo "    log:  tail -f ${LOGFILE}"
    else fail "it exited straight away - see ${LOGFILE}"; exit 1; fi
    ;;
  "")
    info "cloud-provider-kind ${CLOUD_PROVIDER_KIND_VERSION} - watching all kind clusters. Leave this tab open; Ctrl+C stops it."
    exec cloud-provider-kind "${ARGS[@]}"
    ;;
  *) die "unknown option: $1 (try --background, --status, --stop)" ;;
esac
