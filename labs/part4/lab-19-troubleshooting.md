---
marp: true
theme: course
paginate: true
title: "Lab 19 · Eight tickets"
footer: "Lab 19 · Eight tickets · ~40 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 19 · Eight tickets

### Evidence first, then the fix

About 40 minutes · work in pairs: one drives, one writes down the evidence

---

<!-- _class: labstep lab -->

# How this lab works

```bash
cd ~/course/labs/files/part4/lab19-troubleshooting
./tickets.sh list
./tickets.sh start 1        # deploys a broken app into namespace ticket-1, prints the ticket
./tickets.sh ticket 1       # print it again
./tickets.sh check 1        # runs the user's own test: fixed or not?
./tickets.sh reset          # delete all ticket namespaces
```

For every ticket fill in four things **before** you change anything:

| Symptom | Evidence – which command showed it? | Root cause | Fix |
|---|---|---|---|
| what the user said | the output that proves it | why it happens | what to change – and where |

Tickets **1 → 6**; **7 and 8** are bonus. Ticket 3 needs the Gateway from Lab 17. Swap driver and writer after each ticket.

---

<!-- _class: labstep lab -->

# The method – keep this page open

```bash
N=ticket-1                                            # set per ticket
kubectl -n $N get deploy,rs,pods,svc -o wide           # 1. what state is everything in?
kubectl -n $N describe pod -l app=shop | tail -n 20    # 2. why? (Events, Last State)
kubectl -n $N get events --sort-by=.lastTimestamp      # 3. what happened, in order
kubectl -n $N logs deploy/shop --previous              # 4. what did the app say before it died?
kubectl -n $N get endpointslices                       # 5. does the Service have endpoints?
kubectl -n $N describe httproute,pvc,networkpolicy     # 6. the objects around the Pods
stern -n $N .                                          #    all logs, live (Ctrl+C)
```

| `STATUS` / symptom | Start with |
|---|---|
| `ImagePullBackOff`, `CreateContainerConfigError`, `Pending` | Events of the Pod (`describe pod`) |
| `CrashLoopBackOff` | `logs --previous`, `Last State` |
| Running, but users get errors | route status → EndpointSlices → probes → dependencies |

---

<!-- _class: labstep lab -->

# Tickets 1 and 2

**Ticket 1** – `./tickets.sh start 1`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: read the image error word by word. Does "denied" always mean "no permission"?

**Ticket 2** – `./tickets.sh start 2`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: there are two ways to fix it. Which one fixes the **definition**, and which one only hides the mistake?

---

<!-- _class: labstep lab -->

# Tickets 3 and 4

**Ticket 3** – `./tickets.sh start 3`, then `curl -i http://shop.localhost/`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: the Pods really are fine. Which object sits between the Gateway and them? What does its *status* say?

**Ticket 4** – `./tickets.sh start 4`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: READY column. Which endpoint does podinfo offer for readiness? (`kubectl -n ticket-4 exec deploy/shop -- curl -s -o /dev/null -w '%{http_code}\n' localhost:9898/readyz`)

---

<!-- _class: labstep lab -->

# Tickets 5 and 6

**Ticket 5** – `./tickets.sh start 5`, then the command from the ticket

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: curl exit code **28** = timed out. A refused connection fails fast; a **dropped** one hangs. What drops packets? Which Pods does each policy select – and what does it allow?

**Ticket 6** – `./tickets.sh start 6`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: Pods aren't the only thing that can be Pending. `kubectl get storageclass`. A PVC's class can't be edited – and a PVC that a Pod is waiting for won't delete until that Pod is gone.

---

<!-- _class: labstep lab -->

# Bonus · Tickets 7 and 8

**Ticket 7** – `./tickets.sh start 7`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: `kubectl get nodes --show-labels`. Two possible fixes – one changes the app, one changes the cluster. Who should decide?

**Ticket 8** – `./tickets.sh start 8`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Hint: compare with Part 2, Lab 8 ticket 3. What does the image run by default? (`docker image inspect ghcr.io/stefanprodan/podinfo:6.17.0 --format '{{.Config.Cmd}}'`)

---

<!-- _class: labstep lab -->

# Wrap up

```bash
./tickets.sh reset
kubectl get ns | grep ticket            # being deleted, then gone
```

Discuss with your partner:

- Which tickets did `describe pod` solve? Which needed another object's **status**?
- In which tickets were the Pods `Running` – and still broken?
- For each fix: did you change the **running object** or the **definition**? Where would the definition live in real life?
- Which Part 2 (Docker) ticket was the twin of each one?

<div class="tip">

The same eight problems show up as alerts in Grafana (Lab 20): `KubePodNotReady`, `KubePodCrashLooping`, `KubeDeploymentReplicasMismatch`, …

</div>
