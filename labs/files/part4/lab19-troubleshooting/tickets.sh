#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Lab 19 - Kubernetes troubleshooting tickets. Each ticket deploys a small,
# broken "shop" app into its own namespace (ticket-1 ... ticket-8) and prints
# what the user reported. Your job: evidence -> root cause -> fix.
#
#   ./tickets.sh list            show the tickets
#   ./tickets.sh start <n>       (re)deploy ticket n (1-8)
#   ./tickets.sh ticket <n>      print a ticket again
#   ./tickets.sh check <n>       is it fixed? (runs the user's test)
#   ./tickets.sh reset           delete all ticket namespaces
#
# GATEWAY_URL (default http://localhost) is where ticket 3's check reaches the Gateway.
#
# Instructors: answers are in instructor/lab-answers-part4.md
# -----------------------------------------------------------------------------
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
source "${ROOT}/scripts/lib.sh"
need kubectl

P="${PODINFO_IMAGE}:${PODINFO_VERSION}"
ns() { echo "ticket-$1"; }

ticket() {
  local n="$1"; echo
  printf '%s─── Ticket %s · namespace %s ─────────────────────────────%s\n' "${C_BOLD}" "$n" "$(ns "$n")" "${C_RESET}"
  case "$n" in
    1) cat <<'EOF'
From: release manager
"We deployed the shop to ticket-1 twenty minutes ago. No Pod has ever
started. The image name was copied from the vendor's email."
EOF
    ;;
    2) cat <<'EOF'
From: developer
"shop in ticket-2 won't start since we moved its settings into a ConfigMap.
The ConfigMap is definitely there - I created it myself."
EOF
    ;;
    3) cat <<'EOF'
From: web team
"http://shop.localhost gives an error page. The Pods are running and
healthy - we checked. Something in front of them is wrong."
EOF
    ;;
    4) cat <<'EOF'
From: monitoring
"shop in ticket-4: all Pods Running, zero restarts - but the Service
answers nothing and the rollout never finished:

  kubectl -n ticket-4 run t --rm -i --restart=Never --image=busybox:1.37 -- wget -qO- -T 3 http://shop"
EOF
    ;;
    5) cat <<'EOF'
From: web team
"shop in ticket-5 is up, but storing anything in its cache just hangs
since the security team 'tightened the network' this morning. We give up
after 15 seconds. Redis is running."

  kubectl -n ticket-5 exec deploy/shop -- curl -s -m 15 -X POST -d x localhost:9898/cache/k; echo "exit code $?"
EOF
    ;;
    6) cat <<'EOF'
From: DBA
"The new shop database in ticket-6 has been 'Pending' since yesterday.
Other teams' Pods start fine."
EOF
    ;;
    7) cat <<'EOF'
From: capacity planning (bonus)
"shop in ticket-7 must run on our SSD nodes, so we pinned it. It never
started. The cluster has plenty of free capacity."
EOF
    ;;
    8) cat <<'EOF'
From: developer (bonus)
"I changed the start command of shop in ticket-8 to the new binary name
from our build pipeline. Now it restarts over and over."
EOF
    ;;
    *) die "no such ticket: $n (1-8)";;
  esac
  echo
}

apply() { kubectl apply -n "$(ns "$1")" -f - >/dev/null; }

deploy_shop() {   # deploy_shop <n> <container yaml (indented 10)> [replicas] [pod-level yaml (indented 6)]
  apply "$1" <<EOF
apiVersion: apps/v1
kind: Deployment
metadata: { name: shop, labels: { app: shop } }
spec:
  replicas: ${3:-2}
  selector: { matchLabels: { app: shop } }
  template:
    metadata: { labels: { app: shop } }
    spec:
      containers:
        - name: shop
$2
          ports: [ { name: http, containerPort: 9898 } ]
${4:-}
---
apiVersion: v1
kind: Service
metadata: { name: shop }
spec:
  selector: { app: shop }
  ports: [ { name: http, port: 80, targetPort: http } ]
EOF
}

start() {
  local n="$1" N; N=$(ns "$n")
  kubectl delete namespace "$N" --wait=true --timeout=60s >/dev/null 2>&1
  kubectl create namespace "$N" >/dev/null && kubectl label namespace "$N" course=k8s-ops lab=19 >/dev/null
  case "$n" in
    1) deploy_shop 1 "          image: ghcr.io/stefanprodan/podinfo-shop:${PODINFO_VERSION}" ;;
    2) apply 2 <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata: { name: shop-settings }
data: { ui.message: "Welcome to the shop" }
EOF
       deploy_shop 2 "          image: ${P}
          env:
            - name: PODINFO_UI_MESSAGE
              valueFrom: { configMapKeyRef: { name: shop-config, key: ui.message } }" ;;
    3) kubectl get crd httproutes.gateway.networking.k8s.io >/dev/null 2>&1 \
         || warn "Gateway API isn't installed - do Lab 17 first (or run ~/course/scripts/install-gateway.sh)"
       deploy_shop 3 "          image: ${P}"
       apply 3 <<'EOF'
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata: { name: shop }
spec:
  parentRefs: [ { name: traefik-gateway, namespace: traefik } ]
  hostnames: ["shop.localhost"]
  rules:
    - backendRefs: [ { name: shop-frontend, port: 80 } ]
EOF
       ;;
    4) deploy_shop 4 "          image: ${P}
          readinessProbe:
            httpGet: { path: /ready, port: http }
            periodSeconds: 2" ;;
    5) apply 5 <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata: { name: redis, labels: { app: redis } }
spec:
  replicas: 1
  selector: { matchLabels: { app: redis } }
  template:
    metadata: { labels: { app: redis } }
    spec:
      containers:
        - { name: redis, image: redis:8.0-alpine, ports: [ { containerPort: 6379 } ] }
---
apiVersion: v1
kind: Service
metadata: { name: redis }
spec:
  selector: { app: redis }
  ports: [ { port: 6379 } ]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: default-deny-ingress }
spec:
  podSelector: {}
  policyTypes: [Ingress]
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: allow-web-to-shop }
spec:
  podSelector: { matchLabels: { app: shop } }
  policyTypes: [Ingress]
  ingress:
    - ports: [ { protocol: TCP, port: 9898 } ]
EOF
       deploy_shop 5 "          image: ${P}
          env: [ { name: PODINFO_CACHE_SERVER, value: 'tcp://redis:6379' } ]" 1 ;;
    6) apply 6 <<'EOF'
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: shop-db }
spec:
  storageClassName: fast-ssd
  accessModes: [ReadWriteOnce]
  resources: { requests: { storage: 100Mi } }
---
apiVersion: apps/v1
kind: Deployment
metadata: { name: shop-db, labels: { app: shop-db } }
spec:
  replicas: 1
  strategy: { type: Recreate }
  selector: { matchLabels: { app: shop-db } }
  template:
    metadata: { labels: { app: shop-db } }
    spec:
      containers:
        - name: redis
          image: redis:8.0-alpine
          volumeMounts: [ { name: data, mountPath: /data } ]
      volumes:
        - { name: data, persistentVolumeClaim: { claimName: shop-db } }
EOF
       ;;
    7) deploy_shop 7 "          image: ${P}" 1 "      nodeSelector:
        disktype: ssd" ;;
    8) deploy_shop 8 "          image: ${P}
          command: [\"./podinfo-server\"]" 1 ;;
    *) die "no such ticket: $n (1-8)";;
  esac
  ok "ticket $n deployed in namespace $N"
  ticket "$n"
}

check() {
  local n="$1" N; N=$(ns "$n")
  local web='kubectl -n '"$N"' run check-$RANDOM --rm -i --quiet --restart=Never --image='"${BUSYBOX_IMAGE}"' -- wget -qO- -T 4 http://shop'
  case "$n" in
    1|2|4|7|8) kubectl -n "$N" rollout status deploy/shop --timeout=60s >/dev/null 2>&1 && timeout 30 bash -c "$web" </dev/null 2>/dev/null | grep -q hostname ;;   # </dev/null: 'run -i' under timeout must not read the terminal
    3) curl -s -m 5 -H 'Host: shop.localhost' "${GATEWAY_URL:-http://localhost}/" 2>/dev/null | grep -q hostname ;;
    5) # a fixed shop answers the POST at once (202, empty body); blocked, it hangs ~30 s
       [[ "$(timeout 20 kubectl -n "$N" exec deploy/shop -- curl -s -m 10 -o /dev/null -w '%{http_code}' -X POST -d x localhost:9898/cache/k 2>/dev/null)" == 202 ]] \
         && [[ "$(timeout 20 kubectl -n "$N" exec deploy/shop -- curl -s -m 10 localhost:9898/cache/k 2>/dev/null)" == x ]] ;;
    6) kubectl -n "$N" rollout status deploy/shop-db --timeout=60s >/dev/null 2>&1 \
         && [[ "$(kubectl -n "$N" get pvc -o jsonpath='{.items[0].status.phase}')" == Bound ]] ;;
    *) die "no such ticket: $n (1-8)";;
  esac
}

case "${1:-}" in
  list) cat <<'EOF'
Lab 19 tickets - start one with: ./tickets.sh start <n>

  1  "No Pod has ever started"
  2  "Won't start since we moved settings into a ConfigMap"
  3  "http://shop.localhost gives an error page"         (needs Lab 17's Gateway)
  4  "Pods Running, Service answers nothing"
  5  "Cache fails since the network was tightened"
  6  "The database has been Pending since yesterday"
  7  "Pinned to SSD nodes, never started"                (bonus)
  8  "Restarts over and over after a command change"     (bonus)
EOF
    ;;
  start)  start "${2:?usage: $0 start <n>}" ;;
  ticket) ticket "${2:?usage: $0 ticket <n>}" ;;
  check)
    if check "${2:?usage: $0 check <n>}"; then ok "ticket $2: fixed - the user's test passes"
    else warn "ticket $2: not fixed yet"; exit 1; fi ;;
  reset)
    for n in 1 2 3 4 5 6 7 8; do kubectl delete namespace "$(ns "$n")" --wait=false >/dev/null 2>&1; done
    ok "all ticket namespaces are being deleted" ;;
  *) die "usage: $0 list | start <n> | ticket <n> | check <n> | reset" ;;
esac
