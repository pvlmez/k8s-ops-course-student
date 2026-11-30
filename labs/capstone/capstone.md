---
marp: true
theme: course
paginate: true
title: "Capstone · podinfo + Redis, operated with Helm"
footer: "Capstone (optional homework) · 2–4 hours"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Capstone · Run it, break it, fix it

### podinfo + Redis on your kind cluster – installed, secured and operated with Helm

Optional homework · 2–4 hours · everything you need is in this repo

---

<!-- _class: labstep lab -->

# The brief

Your team takes over the **capstone** app. Deliver, in a folder `~/capstone` under Git:

| # | Deliverable | Uses |
|---|---|---|
| 1 | `values.yaml` for the podinfo chart **6.16.0**: 3 replicas, requests/limits, Redis enabled, a readiness probe that works, an HTTPRoute on `capstone.localhost` | Modules 15, 17, 20 |
| 2 | Redis data that survives Redis Pod deletion (hint: the chart's Redis has no persistence – run your own Redis StatefulSet and point `cache:` at it) | Module 16 |
| 3 | A NetworkPolicy set: default deny; podinfo reachable from the Gateway; Redis reachable **only** from podinfo | Module 18 |
| 4 | An upgrade to chart **6.17.0** – optionally as a canary with a second release and a weighted HTTPRoute | Modules 12, 17, 20 |
| 5 | `RUNBOOK.md`: how to install, upgrade, roll back, and check health | all |

Start: `kubectl create namespace capstone`, `kubens capstone`. Ask nobody for the answers – use `helm show values`, `kubectl explain` and the docs.

---

<!-- _class: labstep lab -->

# Break it – three times

Ask a colleague (or yourself, with your eyes closed) to make **one** change at a time. Diagnose each from **Events, status and logs only** – no `diff`, no Git history:

- a change to your values that breaks readiness
- a NetworkPolicy edit that cuts podinfo off from Redis
- a bad chart upgrade – then roll back with Helm and prove the cached data survived

Write each one up in `RUNBOOK.md` as **symptom → evidence → root cause → fix**.

---

<!-- _class: labstep lab -->

# Self-check

- [ ] `helm list -n capstone` shows your release; `helm get values` matches `values.yaml` in Git
- [ ] `http://capstone.localhost` answers in Windows; `kubectl describe httproute` shows **Accepted** and **ResolvedRefs**
- [ ] Deleting the Redis Pod doesn't lose cached keys
- [ ] A client Pod without the right labels **can't** reach Redis; podinfo can
- [ ] `helm history` shows install, upgrade and rollback – and you can say what each changed
- [ ] Every container has requests, a memory limit and a readiness probe
- [ ] `helm template … | kubeconform -summary -ignore-missing-schemas` passes
- [ ] Your runbook lets a colleague who missed the course do all of the above

Share the repo with your trainer if you'd like feedback.
