---
marp: true
theme: course
paginate: true
title: "Lab 15 · Healthy, and three tickets"
footer: "Lab 15 · Healthy, and three tickets · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 15 · Healthy, and three tickets

### Probes and limits doing their job – and three Deployments that don't work

About 20 minutes · work in pairs: one drives, one writes down the evidence

---

<!-- _class: labstep lab -->

# Step 1 · A well-behaved Deployment

```bash
kubectl create namespace lab15 && kubens lab15
cd ~/course/labs/files/part3/lab15-health
kubectl apply -f probes.yaml -f guaranteed.yaml
kubectl rollout status deployment/podinfo
kubectl describe pod -l app=podinfo | grep -E 'Liveness|Readiness|Startup|Limits|Requests' -A2 | head -n 30
kubectl run besteffort --image=ghcr.io/stefanprodan/podinfo:6.17.0
kubectl get pods -o custom-columns=NAME:.metadata.name,QOS:.status.qosClass
```

| Pod | QoS class | Why? |
|---|---|---|
| `podinfo-…` | | |
| `podinfo-guaranteed` | | |
| `besteffort` | | |

---

<!-- _class: labstep lab -->

# Step 2 · Readiness – out of rotation and back

```bash
POD=$(kubectl get pod -l app=podinfo -o jsonpath='{.items[0].metadata.name}')
kubectl exec $POD -- curl -s -X POST localhost:9898/readyz/disable
kubectl get pods -l app=podinfo                     # READY 0/1 for that Pod?
kubectl get endpointslices -l kubernetes.io/service-name=podinfo \
  -o jsonpath='{range .items[*].endpoints[*]}{.targetRef.name} ready={.conditions.ready}{"\n"}{end}'
kubectl describe pod $POD | tail -n 3
kubectl exec $POD -- curl -s -X POST localhost:9898/readyz/enable
kubectl get pods -l app=podinfo
```

<p class="check"><code>READY 0/1</code>, <code>ready=false</code>, but <b>RESTARTS 0</b> – then back to ready</p>

---

<!-- _class: labstep lab -->

# Ticket A · "podinfo-live keeps restarting"

```bash
kubectl apply -f bad-liveness.yaml
```

> *"podinfo-live keeps restarting, but the app logs look fine. Started an hour ago."*

Wait a minute, then investigate. Some tools:

```bash
kubectl get pods -l app=podinfo-live -w
kubectl logs deploy/podinfo-live --previous | tail -n 3
kubectl describe pod -l app=podinfo-live | tail -n 10
```

| Symptom | Evidence – which command showed it? | Root cause | Fix |
|---|---|---|---|
| | | | |

Fix it (edit the file, `apply`) and prove RESTARTS stops climbing.

---

<!-- _class: labstep lab -->

# Ticket B · "podinfo-mem never stays up"

```bash
kubectl apply -f oom.yaml
```

> *"podinfo-mem crashes right after start. Nothing in the logs."*

```bash
kubectl get pods -l app=podinfo-mem -w
kubectl describe pod -l app=podinfo-mem | grep -A6 'Last State'
kubectl get pod -l app=podinfo-mem -o jsonpath='{.items[0].status.containerStatuses[0].lastState.terminated}' | jq
kubectl logs deploy/podinfo-mem --previous | tail -n 3
```

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Two possible fixes – which one is right depends on whether 256 MB is what the app *should* use.

---

<!-- _class: labstep lab -->

# Ticket C · "podinfo-big never started"

```bash
kubectl apply -f too-big.yaml
```

> *"podinfo-big was deployed an hour ago. No Pod is running, no logs at all."*

```bash
kubectl get pods -l app=podinfo-big
kubectl logs deploy/podinfo-big                    # why does this fail?
kubectl describe pod -l app=podinfo-big | tail -n 5
kubectl describe node course-worker | grep -A8 'Allocated resources'
```

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<p class="check">After the fix (a realistic CPU request) the Pod is scheduled and Running</p>

---

<!-- _class: labstep lab -->

# Wrap up, clean up, stretch goals

| Ticket | Kubernetes said | Part 2 twin (Lab 8) |
|---|---|---|
| A | | |
| B | | |
| C | | – Docker has no scheduler |

```bash
kubectl delete namespace lab15
kubens default
```

**1 · Startup probe.** In `probes.yaml` set the startup probe to a wrong path (`/nope`). How long until the first restart? Which number decides it?

**2 · CPU limit.** Run podinfo with `PODINFO_STRESS_CPU=2` and `limits.cpu: 100m`. Is it killed? (`kubectl exec … -- cat /sys/fs/cgroup/cpu.stat` – look at `nr_throttled`.)

**3 · Eviction order.** Which of this lab's Pods would the kubelet evict first under memory pressure? Check with the QoS column.
