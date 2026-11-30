---
marp: true
theme: course
paginate: true
title: "Lab 18 · Least privilege"
footer: "Lab 18 · Least privilege · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 18 · Least privilege

### A read-only identity, a hardened Pod, a namespace with a firewall

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Step 1 · RBAC – a read-only identity

```bash
kubectl create namespace lab18 && kubens lab18
cd ~/course/labs/files/part4/lab18-security
kubectl apply -f rbac.yaml
kubectl run web --image=ghcr.io/stefanprodan/podinfo:6.17.0
SA=system:serviceaccount:lab18:log-reader

kubectl auth can-i --list --as=$SA | head -n 12
kubectl get pods --as=$SA
kubectl logs web --as=$SA | tail -n 2
kubectl delete pod web --as=$SA                  # expected: Forbidden
kubectl get secrets --as=$SA                     # expected: Forbidden
kubectl get pods -n default --as=$SA             # another namespace?
```

| Question | Your answer |
|---|---|
| Which of the last four commands worked? | |
| Why does `-n default` fail – the Role allows `list pods`? | |

---

<!-- _class: labstep lab -->

# Step 2 · Pod Security – a restricted namespace

```bash
kubectl apply -f restricted-namespace.yaml
kubectl get namespace lab18-restricted --show-labels
kubectl -n lab18-restricted apply -f insecure-pod.yaml
```

Note each violation in the error – and which `securityContext` field would fix it. Then the same Pod in a normal namespace:

```bash
kubectl apply -f insecure-pod.yaml               # lab18 has no Pod Security labels
kubectl exec insecure -- id
```

<p class="check">Rejected in <code>lab18-restricted</code>, accepted in <code>lab18</code> – running as <b>uid=0(root)</b></p>

---

<!-- _class: labstep lab -->

# Step 3 · A hardened podinfo

```bash
kubectl -n lab18-restricted apply -f secure-deployment.yaml
kubectl -n lab18-restricted rollout status deployment/podinfo
kubectl -n lab18-restricted exec deploy/podinfo -- id
kubectl -n lab18-restricted exec deploy/podinfo -- touch /home/app/x
kubectl -n lab18-restricted exec deploy/podinfo -- grep Cap /proc/1/status
kubectl exec insecure -- grep Cap /proc/1/status
```

| | `insecure` (lab18) | `podinfo` (restricted) |
|---|---|---|
| user | | |
| can write its filesystem? | | |
| `CapEff` | | |

<p class="check">podinfo runs as <b>10001</b>, read-only, <code>CapEff: 0000000000000000</code> – and still serves</p>

**Think:** Lab 4's `Dockerfile.good` already used a non-root user. What does setting it in the Pod add?

---

<!-- _class: labstep lab -->

# Step 4 · NetworkPolicy – default deny, then one client

```bash
kubectl create deployment podinfo --image=ghcr.io/stefanprodan/podinfo:6.17.0
kubectl expose deployment podinfo --port=9898
kubectl rollout status deployment/podinfo
t() { kubectl run "t$RANDOM" --rm -i --restart=Never --image=busybox:1.37 "$@" -- \
        wget -qO- -T 3 http://podinfo:9898/healthz >/dev/null 2>&1 && echo ALLOWED || echo BLOCKED; }
t                                            # no policy yet
kubectl apply -f netpol-default-deny.yaml
t                                            # deny all ingress
kubectl apply -f netpol-allow-client.yaml
t                                            # no label
t --labels=role=client                       # labelled client
```

<p class="check">ALLOWED · BLOCKED · BLOCKED · <b>ALLOWED</b></p>

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

```bash
kubectl delete namespace lab18 lab18-restricted
kubens default
```

**1 · Built-in roles.** Bind the built-in ClusterRole `view` to `log-reader` with a RoleBinding: `kubectl create rolebinding lr-view --clusterrole=view --serviceaccount=lab18:log-reader`. What can it do now? Can it read Secrets?

**2 · Dry-run tightening.** `kubectl label --dry-run=server --overwrite ns default pod-security.kubernetes.io/enforce=restricted`. Which existing Pods would violate it?

**3 · Deny egress too.** Add `Egress` to the default-deny policy. What breaks first inside the client Pod? (Hint: names.)

**4 · ServiceAccount token.** `kubectl exec deploy/podinfo -- ls /var/run/secrets/kubernetes.io/serviceaccount` – what's there, and how do you stop it being mounted?
