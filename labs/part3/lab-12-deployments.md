---
marp: true
theme: course
paginate: true
title: "Lab 12 · Upgrade, break, roll back"
footer: "Lab 12 · Upgrade, break, roll back · ~30 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 12 · Upgrade, break, roll back

### A full release cycle for podinfo

About 30 minutes · two **Ubuntu** terminal tabs

---

<!-- _class: labstep lab -->

# Step 1 · Deploy 6.16.0

```bash
kubectl create namespace lab12 && kubens lab12
cd ~/course/labs/files/part3/lab12-deployments
cat deployment.yaml
kubectl apply -f deployment.yaml
kubectl rollout status deployment/podinfo
kubectl get deploy,rs,pods -o wide
```

Open a **second tab** and leave this running for the whole lab:

```bash
kubens lab12 && kubectl get pods -L pod-template-hash -w
```

| Question | Your answer |
|---|---|
| How are the Pod names built? | |
| What does the `pod-template-hash` column match? | |

<p class="check"><code>READY 4/4</code>, one ReplicaSet</p>

---

<!-- _class: labstep lab -->

# Step 2 · Self-healing and scaling

```bash
kubectl delete pod $(kubectl get pod -l app=podinfo -o jsonpath='{.items[0].metadata.name}')
kubectl get deploy podinfo                       # watch the second tab too
kubectl scale deployment podinfo --replicas=6
kubectl get rs                                   # still ONE ReplicaSet, now 6
kubectl scale deployment podinfo --replicas=4
kubectl describe deployment podinfo | tail -n 6  # ScalingReplicaSet events
```

<p class="check">A replacement appears within seconds · scaling never creates a new ReplicaSet</p>

**Think:** you scaled with a command, but `deployment.yaml` says 4. What would `kubectl apply -f deployment.yaml` do after `--replicas=6`?

---

<!-- _class: labstep lab -->

# Step 3 · Upgrade to 6.17.0

```bash
kubectl set image deployment/podinfo podinfo=ghcr.io/stefanprodan/podinfo:6.17.0
kubectl annotate deployment/podinfo kubernetes.io/change-cause="upgrade to 6.17.0" --overwrite
kubectl rollout status deployment/podinfo        # watch the second tab: one at a time
kubectl get rs -o wide
kubectl rollout history deployment/podinfo
kubectl exec deploy/podinfo -- curl -s localhost:9898/version
```

| Question | Your answer |
|---|---|
| Highest number of podinfo Pods during the rollout? Why? | |
| What happened to the old ReplicaSet? | |

<p class="check">New ReplicaSet 4/4, old ReplicaSet 0 · version <b>6.17.0</b></p>

---

<!-- _class: labstep lab -->

# Step 4 · Roll back – and forward

```bash
kubectl rollout undo deployment/podinfo
kubectl rollout status deployment/podinfo
kubectl exec deploy/podinfo -- curl -s localhost:9898/version     # 6.16.0
kubectl rollout history deployment/podinfo                         # revision numbers?
kubectl get rs                                                     # which ReplicaSet is at 4 now?

kubectl rollout undo deployment/podinfo --to-revision=2            # forward to 6.17.0 again
kubectl rollout status deployment/podinfo
```

<p class="check">Rolling back reuses the <b>old ReplicaSet</b> – no new one is created</p>

**Think:** the 6.17.0 release also changed a ConfigMap and the database schema. What does `rollout undo` bring back – and what not?

---

<!-- _class: labstep lab -->

# Step 5 · A broken release

A colleague releases "6.71.0" (it doesn't exist):

```bash
kubectl set image deployment/podinfo podinfo=ghcr.io/stefanprodan/podinfo:6.71.0
kubectl rollout status deployment/podinfo        # wait for it to give up (~1 minute)
echo "exit code: $?"
kubectl get pods
kubectl describe deployment podinfo | grep -A4 Conditions
kubectl get deploy podinfo                        # READY 4/4 ?  UP-TO-DATE 1 ?
kubectl describe $(kubectl get pod -l app=podinfo --field-selector=status.phase=Pending -o name | head -n1) | tail -n 5
```

| Question | Your answer |
|---|---|
| How many Pods serve traffic right now? Which version? | |
| What would a pipeline do with that exit code? | |

```bash
kubectl rollout undo deployment/podinfo && kubectl rollout status deployment/podinfo
```

<p class="check"><code>ProgressDeadlineExceeded</code>, exit code ≠ 0 – yet <b>4 old Pods kept serving</b> the whole time</p>

---

<!-- _class: labstep lab -->

# Step 6 · Drift – the file vs the cluster

Everything above was **imperative**. The file still says 6.16.0 and 4 replicas:

```bash
kubectl diff -f deployment.yaml                  # what would apply change?
```

Make the file the truth: edit `deployment.yaml` – image `6.17.0`, change-cause `"upgrade to 6.17.0 (from file)"` – then:

```bash
kubectl diff -f deployment.yaml                  # only what you meant to change?
kubectl apply -f deployment.yaml
kubectl rollout status deployment/podinfo
```

<p class="check"><code>diff</code> is empty after the apply – file and cluster agree</p>

In real life the file lives in Git; changes go through review, then `apply` (or a pipeline / Helm, Part 4).

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

```bash
cd ~/course && git checkout -- labs/files/part3/lab12-deployments/deployment.yaml
kubectl delete namespace lab12
kubens default
```

**1 · Recreate.** Change the strategy to `type: Recreate` (remove `rollingUpdate:`) and change the image. What do you see in the second tab? When would you want this?

**2 · Faster, riskier.** Set `maxSurge: 2`, `maxUnavailable: 2`, `minReadySeconds: 0`. Time a rollout with `time kubectl rollout status …`.

**3 · Pause.** `kubectl rollout pause`, then change the image *and* an env var (`kubectl set env deploy/podinfo PODINFO_UI_COLOR=#b45309`), then `resume`. How many new ReplicaSets?
