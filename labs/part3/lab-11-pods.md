---
marp: true
theme: course
paginate: true
title: "Lab 11 · Pods and labels"
footer: "Lab 11 · Pods and labels · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 11 · Pods and labels

### Create, inspect, query – and a Pod with three containers

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Step 1 · Your first Pod

```bash
kubectl get nodes                                  # 3 Ready? If not: ~/course/scripts/create-cluster.sh
kubectl create namespace lab11
kubens lab11
cd ~/course/labs/files/part3/lab11-pods
kubectl apply -f pod.yaml
kubectl get pods -o wide
kubectl describe pod podinfo | tail -n 12          # the Events
kubectl logs podinfo | tail -n 3
kubectl port-forward pod/podinfo 8080:9898         # open http://localhost:8080 · Ctrl+C when done
```

| Question | Your answer |
|---|---|
| Which node does the Pod run on, with which IP? | |
| Which Events appear, in which order? | |

<p class="check">STATUS <b>Running</b>, podinfo's page opens in Windows</p>

---

<!-- _class: labstep lab -->

# Step 2 · Labels and selectors

```bash
kubectl get pods --show-labels
kubectl run extra --image=ghcr.io/stefanprodan/podinfo:6.17.0 --labels=app=podinfo,tier=api
kubectl get pods -l app=podinfo                    # both
kubectl get pods -l tier=web                       # only one
kubectl get pods -L tier,env                       # labels as columns
kubectl label pod extra env=lab                    # add a label
kubectl label pod extra tier=web --overwrite       # change one
kubectl get pods -l 'tier=web,env=lab'
```

<p class="check">The last command lists <b>both</b> Pods</p>

**Think:** a Service selects `app=podinfo`. Would it send traffic to `extra`? What if someone labels an unrelated Pod `app=podinfo` by mistake?

---

<!-- _class: labstep lab -->

# Step 3 · Pods that finish

```bash
kubectl apply -f pod-phases.yaml
kubectl get pods -l app=batch -w                   # wait ~10 s, then Ctrl+C
kubectl get pods -l app=batch -o custom-columns=NAME:.metadata.name,PHASE:.status.phase,EXIT:.status.containerStatuses[0].state.terminated.exitCode
kubectl logs done
kubectl logs broken
```

| Pod | STATUS | Phase | Exit code |
|---|---|---|---|
| `done` | | | |
| `broken` | | | |

<p class="check"><code>done</code> → Completed / Succeeded / 0 · <code>broken</code> → Error / Failed / 3</p>

Neither restarts: `restartPolicy: Never`. Part 4 hint: this is what a **Job** builds on.

---

<!-- _class: labstep lab -->

# Step 4 · Init container and sidecar

```bash
kubectl apply -f pod-init-sidecar.yaml
kubectl get pod podinfo-plus -w                    # watch the STATUS change · Ctrl+C when Running
kubectl get pod podinfo-plus -o jsonpath='{range .status.initContainerStatuses[*]}{.name}: {.state}{"\n"}{end}'
kubectl logs podinfo-plus -c write-config
kubectl logs podinfo-plus -c heartbeat --tail 3
kubectl exec podinfo-plus -c podinfo -- curl -s localhost:9898/configs
kubectl exec podinfo-plus -c heartbeat -- wget -qO- localhost:9898/version
```

| Question | Your answer |
|---|---|
| State of `write-config`? Of `heartbeat`? | |
| What does READY show – and why that number? | |

<p class="check"><code>/configs</code> shows <code>greeting.txt</code> · the sidecar reaches podinfo on <b>localhost</b></p>

---

<!-- _class: labstep lab -->

# Step 5 · Broken Pods – read the Events

```bash
kubectl run typo --image=ghcr.io/stefanprodan/podinfo:6.71.0
kubectl run crash --image=busybox:1.37 -- sh -c 'echo "starting..."; sleep 3; echo "fatal: no config" >&2; exit 1'
kubectl get pods -w                                # about a minute · Ctrl+C
kubectl describe pod typo | tail -n 8
kubectl describe pod crash | grep -A6 'Last State'
kubectl logs crash --previous
```

| Pod | STATUS | Which command told you why? |
|---|---|---|
| `typo` | | |
| `crash` | | |

<p class="check"><code>typo</code> → ImagePullBackOff · <code>crash</code> → CrashLoopBackOff with growing RESTARTS</p>

Compare with Part 2, Lab 8 tickets 1 and 2 – same problems, Kubernetes words.

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

```bash
kubectl delete pod podinfo
kubectl get pods                         # podinfo is gone for good - nothing recreates it
kubectl delete namespace lab11           # everything else, in one go
kubens default
```

**1 · Owner.** Compare `kubectl get pod extra -o yaml | grep -A6 ownerReferences` with a Pod from the Deployment in Lab 12. What's different?

**2 · Grace period.** Create a Pod and run `time kubectl delete pod <name>`. podinfo drains for ~3 s. Now try `--grace-period=0 --force` – what does the warning say?

**3 · Explain.** `kubectl explain pod.spec.initContainers.restartPolicy` – what values are allowed?
