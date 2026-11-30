#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Print the localhost URL(s) for a LoadBalancer Service on Docker Desktop.
#
#   ./scripts/lb-url.sh <service> [namespace]
#
# cloud-provider-kind runs one Envoy proxy container per LoadBalancer Service
# and (in port-mapping mode) publishes each Service port on a random localhost
# port. This looks the container up and prints one URL per port.
# -----------------------------------------------------------------------------
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need kubectl; need docker

svc="${1:?usage: $0 <service> [namespace]}"
ns="${2:-$(kubectl config view --minify -o jsonpath='{..namespace}')}"; ns="${ns:-default}"

type=$(kubectl -n "$ns" get svc "$svc" -o jsonpath='{.spec.type}')
[[ "$type" == "LoadBalancer" ]] || die "service $ns/$svc is type '$type', not LoadBalancer"

ip=$(kubectl -n "$ns" get svc "$svc" -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
[[ -n "$ip" ]] || die "no EXTERNAL-IP yet - is cloud-provider-kind running? (./scripts/start-cloud-provider.sh --status)"

# cloud-provider-kind labels each proxy container "<kind cluster>/<namespace>/<service>"
cluster=$(kubectl config current-context | sed 's/^kind-//')
ctr=$(docker ps -q --filter "label=io.x-k8s.cloud-provider-kind.loadbalancer.name=${cluster}/${ns}/${svc}" | head -n 1)
if [[ -z "$ctr" ]]; then
  # fall back to matching the container on the kind network with that IP
  ctr=$(docker ps -q --filter "name=kindccm" | while read -r c; do
          [[ "$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$c")" == *"$ip"* ]] && echo "$c"
        done | head -n 1)
fi
[[ -n "$ctr" ]] || die "found EXTERNAL-IP $ip but no load balancer container"

echo "EXTERNAL-IP ${ip} (inside Docker only) is published on:"
for p in $(kubectl -n "$ns" get svc "$svc" -o jsonpath='{range .spec.ports[*]}{.port}/{.protocol}{"\n"}{end}' | tr 'A-Z' 'a-z'); do
  hp=$(docker port "$ctr" "$p" 2>/dev/null | head -n 1 | awk -F: '{print $NF}')
  [[ -n "$hp" ]] && echo "  port ${p%/*}  ->  http://localhost:${hp}"
done
