---
marp: true
theme: course
paginate: true
title: "Lab 20 · Operate releases with Helm"
footer: "Lab 20 · Operate releases with Helm · ~40 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 20 · Operate releases with Helm

### Install, configure, upgrade, roll back – then a big chart

About 40 minutes · work in the **Ubuntu** terminal and a Windows browser

---

<!-- _class: labstep lab -->

# Step 1 · Read the chart before you install it

```bash
kubectl create namespace lab20 && kubens lab20
cd ~/course/labs/files/part4/lab20-helm
CHART=oci://ghcr.io/stefanprodan/charts/podinfo
helm show chart  $CHART --version 6.16.0
helm show values $CHART --version 6.16.0 > podinfo-defaults.yaml
grep -nE '^(replicaCount|ui|redis|httpRoute|resources):' -A3 podinfo-defaults.yaml | head -n 40
cat shop-values.yaml
```

| Question | Your answer |
|---|---|
| Default `replicaCount`? Default Service type? | |
| Which settings does `shop-values.yaml` change? | |

---

<!-- _class: labstep lab -->

# Step 2 · Install the release

```bash
helm install shop $CHART --version 6.16.0 -f shop-values.yaml --wait
helm list
kubectl get deploy,svc,httproute
curl -s http://shop.localhost/ | jq '{hostname, version, message}'
kubectl exec deploy/shop-podinfo -- curl -s -X POST -d 'kept by redis' localhost:9898/cache/note
helm get values shop
helm get manifest shop | grep -E '^kind:|^  name:' | paste - - | head
```

Open **http://shop.localhost** in Windows.

<p class="check"><b>6.16.0</b>, "Installed with Helm", 2 replicas, a Redis Deployment – all from one command</p>

---

<!-- _class: labstep lab -->

# Step 3 · Upgrade – values and chart version

```bash
cat shop-values-v2.yaml
helm upgrade shop $CHART --version 6.17.0 -f shop-values.yaml -f shop-values-v2.yaml --wait
helm history shop
kubectl get deploy shop-podinfo
curl -s http://shop.localhost/ | jq '{version, message}'
kubectl exec deploy/shop-podinfo -- curl -s localhost:9898/cache/note; echo
```

<p class="check">Revision 2: chart <b>6.17.0</b>, 3 replicas, "Upgraded with Helm" – and the cached note is still there</p>

Now the classic mistake – a "quick" upgrade with one `--set` and **without** your values files:

```bash
helm upgrade shop $CHART --version 6.17.0 --set replicaCount=4 --wait
curl -s -m 3 http://shop.localhost/ ; echo "exit $?"
helm get values shop
```

**Think:** what disappeared, and why? Which revision would you roll back to?

---

<!-- _class: labstep lab -->

# Step 4 · History and rollback

```bash
helm history shop
helm rollback shop 2 --wait
helm history shop
curl -s http://shop.localhost/ | jq '{version, message}'
kubectl get secrets -l owner=helm,name=shop
helm get values shop --revision 1
```

| Question | Your answer |
|---|---|
| What number did the rollback get? | |
| How many release Secrets exist? What's in them? | |
| What would `helm rollback` **not** bring back? | |

<p class="check">Back on chart 6.17.0 with your values · a new revision · one Secret per revision</p>

---

<!-- _class: labstep lab -->

# Step 5 · See it before you apply it

```bash
helm template shop $CHART --version 6.17.0 -f shop-values.yaml -f shop-values-v2.yaml > rendered.yaml
grep -c '^kind:' rendered.yaml
kubeconform -summary -ignore-missing-schemas rendered.yaml
helm upgrade shop $CHART --version 6.17.0 -f shop-values.yaml -f shop-values-v2.yaml \
  --set replicaCount=5 --dry-run=server | head -n 20
kubectl get deploy shop-podinfo                       # still 3 - dry run
```

<p class="check">kubeconform: all resources <b>valid</b> (the HTTPRoute is skipped – no built-in schema) · the dry run changed nothing</p>

**Think:** where in a delivery pipeline would you run `helm template | kubeconform`?

---

<!-- _class: labstep lab -->

# Step 6 · A big chart: kube-prometheus-stack

```bash
source ~/course/versions.env
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm install monitoring prometheus-community/kube-prometheus-stack --version "$KPS_CHART_VERSION" \
  -n monitoring --create-namespace -f monitoring-values.yaml --wait --timeout 10m
kubectl get pods -n monitoring
kubectl apply -f grafana-route.yaml
kubectl -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d; echo
```

Open **http://grafana.localhost**, log in as `admin` with that password. Explore:

- *Dashboards* → **Kubernetes / Compute Resources / Namespace (Pods)** → namespace `lab20`
- *Alerting* → *Alert rules* – find `KubePodCrashLooping`

<p class="check">All monitoring Pods Running · Grafana shows CPU and memory of the <code>shop</code> Pods</p>

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

```bash
helm uninstall shop -n lab20
kubectl get all -n lab20                 # what's left?
kubectl delete namespace lab20
kubens default
```

Keep `monitoring` for Module 21 if your laptop copes (`free -h` in WSL); otherwise `helm uninstall monitoring -n monitoring`.

**1 · Release in another namespace.** Install a second release `shop2` in a new namespace with a different message. `helm list -A`.

**2 · Where did a value land?** Find `ui.message` in the chart's templates: `helm pull $CHART --version 6.17.0 --untar` and `grep -rn ui.message podinfo/templates`.

**3 · Size of the big one.** `helm get manifest monitoring -n monitoring | grep -c '^kind:'` – how many objects did one command create? How many CRDs (`kubectl get crd | grep -c monitoring.coreos.com`)?
