---
marp: true
theme: course
paginate: true
title: "Lab 14 · Configure podinfo"
footer: "Lab 14 · Configure podinfo · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 14 · Configure podinfo

### One image, three kinds of configuration – and what a change does

About 20 minutes · two **Ubuntu** terminal tabs

---

<!-- _class: labstep lab -->

# Step 1 · Create the configuration, deploy

```bash
kubectl create namespace lab14 && kubens lab14
cd ~/course/labs/files/part3/lab14-config
cat configmap.yaml secret.yaml
kubectl apply -f configmap.yaml -f secret.yaml
kubectl get configmaps,secrets
kubectl apply -f deployment.yaml
kubectl rollout status deployment/podinfo
```

In the **second tab** (keep it open):

```bash
kubens lab14 && kubectl port-forward deploy/podinfo 8080:9898
```

Open **http://localhost:8080** – green page, ConfigMap message.

<p class="check">The page shows <b>Configured by a ConfigMap</b></p>

---

<!-- _class: labstep lab -->

# Step 2 · Find every value

```bash
curl -s localhost:8080/ | jq '{message, color}'                 # env vars, as podinfo sees them
curl -s localhost:8080/configs | jq                             # the ConfigMap files
kubectl exec deploy/podinfo -- ls -la /config /secrets
kubectl exec deploy/podinfo -- cat /secrets/api-token; echo
kubectl exec deploy/podinfo -- printenv API_TOKEN
```

| Value | Where it comes from | How it reaches the container |
|---|---|---|
| UI message | | |
| `settings.yaml` | | |
| API token | | |

<p class="check">Files under <code>/config</code> are symlinks into <code>..data/</code></p>

---

<!-- _class: labstep lab -->

# Step 3 · Change a file – watch it update

```bash
kubectl edit configmap podinfo-files             # change maxItems: 50 → 100, save
```

Then watch – it can take a few seconds or up to a minute or two:

```bash
watch -n 5 "curl -s localhost:8080/configs | jq -r '.\"settings.yaml\"'"
```

Ctrl+C once you see `maxItems: 100`.

```bash
kubectl get pods                                 # RESTARTS? AGE?
kubectl logs deploy/podinfo | grep -i fscache
```

<p class="check">The file changed in the <b>running</b> Pod – no restart, no new Pod</p>

---

<!-- _class: labstep lab -->

# Step 4 · Change an env value

```bash
kubectl patch configmap podinfo-env --type merge -p '{"data":{"ui.message":"Changed in the ConfigMap"}}'
sleep 90; curl -s localhost:8080/ | jq -r .message       # still the old message?
kubectl rollout restart deployment/podinfo
kubectl rollout status deployment/podinfo
```

The port-forward in tab 2 broke – its Pod is gone. Restart it, then:

```bash
curl -s localhost:8080/ | jq -r .message
```

<p class="check">Only the <b>restart</b> brought in the new message</p>

**Think:** an on-call colleague changed a ConfigMap at 02:00 and "nothing happened". Then at 09:00 a node was drained – and the app behaved differently. Why?

---

<!-- _class: labstep lab -->

# Step 5 · Read the Secret like an attacker

Anyone who may `get` Secrets in this namespace:

```bash
kubectl get secret podinfo-secret -o yaml | grep api-token
kubectl get secret podinfo-secret -o jsonpath='{.data.api-token}' | base64 -d; echo
```

Anyone who may `exec` into the Pod – or reach an app that dumps its environment:

```bash
curl -s localhost:8080/env | jq -r '.[]' | grep API_TOKEN
```

<p class="check">Three ways to the token – none of them needed a password</p>

**Think:** which of these does RBAC control (Part 4)? Which one only the application can prevent?

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

Stop the port-forward (Ctrl+C in tab 2), then:

```bash
kubectl delete namespace lab14
kubens default
```

**1 · envFrom.** Replace the two `configMapKeyRef` entries with `envFrom: [{ configMapRef: { name: podinfo-env } }]`. What are the variables called now – and why doesn't podinfo use them?

**2 · Imperative creation.** `kubectl create configmap motd --from-file=motd.txt=/etc/os-release --dry-run=client -o yaml`. When is `--from-file` handy?

**3 · Immutable.** Add `immutable: true` to `podinfo-files`, apply, and try to edit it. What does the API say? How would you roll out a change now?

**4 · Missing reference.** Point `secretKeyRef` at a key that doesn't exist. What STATUS does the new Pod show?
