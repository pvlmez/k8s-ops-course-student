---
marp: true
theme: course
paginate: true
title: "Lab 10 · Build and explore your cluster"
footer: "Lab 10 · Build and explore your cluster · ~30 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 10 · Build and explore your cluster

### A working course cluster – and confidence with kubectl

About 30 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Step 1 · Create the cluster

```bash
cd ~/course
docker compose -f labs/files/part2/compose/compose.yaml down -v 2>/dev/null   # free port 8080 etc.
./scripts/create-cluster.sh
```

Then look at it from **Docker's** side and from **Kubernetes'** side:

```bash
kind get clusters
docker ps --filter label=io.x-k8s.kind.cluster=course --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}'
kubectl get nodes -o wide
```

<p class="check">Three containers in Docker = three <b>Ready</b> nodes in Kubernetes</p>

**Think:** which node container publishes ports 80, 443 and 30000–30002? Why only that one?

---

<!-- _class: labstep lab -->

# Step 2 · Contexts – which cluster am I talking to?

```bash
kubectl config get-contexts
kubectl config current-context
kubectl config view --minify | grep -E 'server|namespace|name:'
kubectx                                   # same list, shorter
kubens                                    # namespaces; the current one is highlighted
kubectl cluster-info
```

| Question | Answer |
|---|---|
| What is the API server's address? Why `127.0.0.1`? | |
| Which namespace do commands use by default? | |

<p class="check">The current context is <code>kind-course</code>; the server is <code>https://127.0.0.1:&lt;port&gt;</code></p>

---

<!-- _class: labstep lab -->

# Step 3 · Explore nodes and the control plane

```bash
kubectl get pods -n kube-system -o wide
kubectl describe node course-worker | sed -n '/Capacity/,/System Info/p'
kubectl get pods -A
docker exec course-control-plane crictl ps --name kube-apiserver
```

| Question | Answer |
|---|---|
| On which node do `etcd` and `kube-apiserver` run? | |
| How many CPUs and how much memory can Pods use on `course-worker`? (Allocatable) | |
| Which Pods run on **every** node? | |

<p class="check">The control plane runs as Pods on <code>course-control-plane</code>; <code>kindnet</code> and <code>kube-proxy</code> run on every node</p>

---

<!-- _class: labstep lab -->

# Step 4 · Run podinfo

```bash
kubectl create deployment podinfo --image=ghcr.io/stefanprodan/podinfo:6.17.0 --replicas=2
kubectl get deploy,rs,pods -o wide
POD=$(kubectl get pods -l app=podinfo -o jsonpath='{.items[0].metadata.name}')
echo "$POD"
kubectl describe pod "$POD" | sed -n '/Events/,$p'
kubectl logs "$POD"
kubectl exec "$POD" -- curl -s localhost:9898/version
```

| Question | Answer |
|---|---|
| Name the 3 kinds of object created – from one command | |
| Which Events appear, in which order? | |
| Which node did each Pod land on? | |

<p class="check">2 Pods Running; Events show Scheduled → Pulled → Created → Started</p>

---

<!-- _class: labstep lab -->

# Step 5 · Desired state – delete, scale, watch

Open a **second terminal tab** and leave this running:

```bash
kubectl get pods -l app=podinfo -o wide -w
```

In the first tab:

```bash
kubectl delete pod "$POD"                          # "a crash"
kubectl scale deployment podinfo --replicas=4      # "more traffic"
kubectl scale deployment podinfo --replicas=1      # "quiet night"
kubectl get deployment podinfo
```

Watch the second tab after each command.

<p class="check">The deleted Pod is replaced at once with a new name; scaling creates and removes Pods across both workers</p>

**Think:** how would you *really* get rid of all podinfo Pods?

---

<!-- _class: labstep lab -->

# Step 6 · Export YAML, edit, diff, apply

```bash
mkdir -p ~/work && cd ~/work
kubectl create deployment hello --image=ghcr.io/stefanprodan/podinfo:6.17.0 \
  --replicas=1 --dry-run=client -o yaml > hello.yaml
cat hello.yaml
kubectl apply -f hello.yaml
```

Now edit `hello.yaml`: change `replicas: 1` to `replicas: 3` (`code hello.yaml` or `nano hello.yaml`).

```bash
kubectl diff -f hello.yaml        # what would change in the cluster?
kubectl apply -f hello.yaml
kubectl get deploy hello
kubectl explain deployment.spec.replicas
```

<p class="check"><code>diff</code> shows only the replicas line; after <code>apply</code>, READY is 3/3</p>

---

<!-- _class: labstep lab -->

# Step 7 · Get exactly what you need

```bash
kubectl get pods -o custom-columns=NAME:.metadata.name,NODE:.spec.nodeName,IP:.status.podIP
kubectl get deploy hello -o jsonpath='{.status.readyReplicas}{"\n"}'
kubectl get pods -l app=hello -o json | jq -r '.items[].status.phase'
kubectl api-resources | grep -E '^(pods|deployments|services|configmaps) '
```

Which **short names** does `api-resources` list for those four types? Try one: `kubectl get deploy`.

<p class="check">You can answer "which Pod runs where, with which IP" in one command</p>

---

<!-- _class: labstep lab -->

# Clean up – keep the cluster!

```bash
kubectl delete -f ~/work/hello.yaml
kubectl delete deployment podinfo
kubectl get all                      # only the 'kubernetes' Service is left
kubectl get nodes                    # the cluster stays for Part 3
```

**Do not** delete the cluster – Parts 3 and 4 use it. If it ever gets into a mess: `./scripts/create-cluster.sh --recreate`

### Stretch goals

**1 · k9s.** Run `k9s`. Type `:pods`, `:deploy`, `:nodes`; press <span class="kbd">?</span> for help, <span class="kbd">Ctrl</span>+<span class="kbd">C</span> to quit.

**2 · Your own registry.** Run a Deployment from the image you pushed in Lab 3: `localhost:5001/podinfo:6.17.0`. Does it pull? (Check the Events.)

**3 · Node failure.** `docker stop course-worker2`, then watch `kubectl get nodes -w`. How long until it's NotReady? Start it again with `docker start course-worker2`.
