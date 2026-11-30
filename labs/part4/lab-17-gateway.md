---
marp: true
theme: course
paginate: true
title: "Lab 17 · One entry point, two versions"
footer: "Lab 17 · One entry point, two versions · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 17 · One entry point, two versions

### Traefik as the Gateway – host routing and a canary release

About 20 minutes · work in the **Ubuntu** terminal and a Windows browser

---

<!-- _class: labstep lab -->

# Step 1 · Install the Gateway

```bash
cd ~/course
source versions.env
kubectl apply --server-side -f \
  "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml"
kubectl api-resources | grep gateway.networking
helm repo add traefik https://traefik.github.io/charts
helm install traefik traefik/traefik --version "${TRAEFIK_CHART_VERSION}" \
  -n traefik --create-namespace -f labs/files/traefik/values.yaml --wait
kubectl get gatewayclass,gateway -A
curl -s -o /dev/null -w '%{http_code}\n' http://localhost/
```

<p class="check">GatewayClass <b>traefik</b> ACCEPTED · Gateway PROGRAMMED · <code>404</code> from localhost</p>

Fell behind? `~/course/scripts/install-gateway.sh` does all of this.

---

<!-- _class: labstep lab -->

# Step 2 · Two versions of podinfo

```bash
kubectl create namespace lab17 && kubens lab17
cd ~/course/labs/files/part4/lab17-gateway
kubectl apply -f podinfo-blue-green.yaml
kubectl rollout status deployment/podinfo-blue
kubectl rollout status deployment/podinfo-green
kubectl get deploy,svc -L track
```

| Question | Your answer |
|---|---|
| Which image does each track run? | |
| Why do both Services select `app: podinfo` **and** `track`? | |

<p class="check">Two Deployments, two Services: <code>podinfo-blue</code> and <code>podinfo-green</code></p>

---

<!-- _class: labstep lab -->

# Step 3 · Route by host name

```bash
kubectl apply -f route-hosts.yaml
kubectl get httproute
kubectl describe httproute blue | grep -A12 'Parents:'
curl -s http://blue.localhost/  | jq -r '.version + "  " + .message'
curl -s http://green.localhost/ | jq -r '.version + "  " + .message'
curl -s -H 'Host: green.localhost' http://localhost/ | jq -r .message      # the same, explicitly
```

Open **http://blue.localhost** and **http://green.localhost** in Windows – two colours.

<p class="check">Conditions <b>Accepted: True</b>, <b>ResolvedRefs: True</b> · each host reaches its own version</p>

---

<!-- _class: labstep lab -->

# Step 4 · A canary release

```bash
cat route-canary.yaml
kubectl apply -f route-canary.yaml
for i in $(seq 1 30); do curl -s http://podinfo.localhost/ | jq -r .message; done | sort | uniq -c
curl -s -H 'X-Canary: always' http://podinfo.localhost/ | jq -r .message
```

Happy with green? Send everyone:

```bash
kubectl patch httproute podinfo --type json -p \
  '[{"op":"replace","path":"/spec/rules/1/backendRefs/0/weight","value":0},
    {"op":"replace","path":"/spec/rules/1/backendRefs/1/weight","value":100}]'
for i in $(seq 1 10); do curl -s http://podinfo.localhost/ | jq -r .message; done | sort | uniq -c
```

<p class="check">About 24 / 6 at first · testers always get green · then 0 / 10</p>

**Think:** how is this different from Lab 12's rolling update? What does rolling back cost here?

---

<!-- _class: labstep lab -->

# Step 5 · Break a route – read its status

```bash
kubectl patch httproute green --type json -p \
  '[{"op":"replace","path":"/spec/rules/0/backendRefs/0/name","value":"podinfo-grean"}]'
curl -s -o /dev/null -w '%{http_code}\n' http://green.localhost/
kubectl describe httproute green | grep -B2 -A6 ResolvedRefs

kubectl patch httproute green --type json -p \
  '[{"op":"replace","path":"/spec/parentRefs/0/name","value":"traefik-gw"}]'
kubectl describe httproute green | tail -n 15
```

| Break | HTTP code | Condition and reason |
|---|---|---|
| backend name typo | | |
| parentRef typo | | |

Repair it: `kubectl apply -f route-hosts.yaml`

---

<!-- _class: labstep lab -->

# Clean up – keep Traefik

```bash
kubectl delete namespace lab17
kubens default
kubectl get pods -n traefik            # keep this - Labs 19 and 20 use the Gateway
```

### Stretch goals

**1 · Ingress, for comparison.** Apply `ingress-for-comparison.yaml` in a namespace with the blue app and open `http://blue-ingress.localhost`. Compare the YAML with `route-hosts.yaml`.

**2 · Path routing.** Add a rule to the `blue` route: requests to `/version` go to `podinfo-green`. Which version does `curl http://blue.localhost/version` report?

**3 · Who may attach?** Look at the Gateway's listener: `kubectl get gateway -n traefik traefik-gateway -o yaml | yq '.spec.listeners'`. What would `from: Same` change?
