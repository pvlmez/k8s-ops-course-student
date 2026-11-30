---
marp: true
theme: course
paginate: true
title: "Lab 13 · Services, inside and out"
footer: "Lab 13 · Services, inside and out · ~30 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 13 · Services, inside and out

### podinfo and Redis by name – then from Windows

About 30 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Step 1 · podinfo + Redis with ClusterIP Services

```bash
kubectl create namespace lab13 && kubens lab13
cd ~/course/labs/files/part3/lab13-services
kubectl apply -f redis.yaml -f podinfo.yaml
kubectl rollout status deployment/podinfo
kubectl get deploy,svc
kubectl describe svc podinfo
```

| Question | Your answer |
|---|---|
| ClusterIP of `podinfo`? Its port and target port? | |
| How does podinfo find Redis? (`grep CACHE podinfo.yaml`) | |

<p class="check">Two Services, TYPE <b>ClusterIP</b>, no EXTERNAL-IP</p>

---

<!-- _class: labstep lab -->

# Step 2 · EndpointSlices follow the Pods

```bash
kubectl get pods -l app=podinfo -o wide
kubectl get endpointslices -l kubernetes.io/service-name=podinfo
```

In the second command's ENDPOINTS column, find the three Pod IPs. Now replace a Pod and scale:

```bash
kubectl delete pod $(kubectl get pod -l app=podinfo -o jsonpath='{.items[0].metadata.name}')
kubectl scale deployment podinfo --replicas=4
kubectl get endpointslices -l kubernetes.io/service-name=podinfo      # run until 4 IPs show
kubectl get svc podinfo                                                # did the ClusterIP change?
```

<p class="check">The EndpointSlice changes with every Pod · the Service IP <b>never</b> does</p>

---

<!-- _class: labstep lab -->

# Step 3 · DNS and load balancing from a client Pod

```bash
kubectl run client --image=busybox:1.37 --rm -it --restart=Never -- sh
```

Inside the client:

```bash
cat /etc/resolv.conf
nslookup podinfo
nslookup podinfo.lab13.svc.cluster.local
nslookup kubernetes.default
for i in 1 2 3 4 5 6; do wget -qO- http://podinfo/ | grep hostname; done
wget -qO- --post-data='hello' http://podinfo/cache/greeting; wget -qO- http://podinfo/cache/greeting; echo
exit
```

| Question | Your answer |
|---|---|
| Which `search` domains make the short name work? | |
| How many different hostnames answered? | |

<p class="check">Requests spread across Pods · <code>greeting</code> is stored in Redis via the <code>redis</code> Service</p>

---

<!-- _class: labstep lab -->

# Step 4 · NodePort – from Windows

```bash
kubectl apply -f nodeport.yaml
kubectl get svc podinfo-nodeport                      # PORT(S) 80:30000/TCP
curl -s localhost:30000 | jq -r '.hostname, .version'
```

Open **http://localhost:30000** in a Windows browser. Refresh a few times and watch the hostname.

<p class="check">podinfo's page on <b>localhost:30000</b></p>

**Think:** port 30000 is open on *all three* nodes. Which node does the Pod that answered run on? Does it matter?

```bash
kubectl get pods -l app=podinfo -o wide
```

---

<!-- _class: labstep lab -->

# Step 5 · Ticket: "the new Service doesn't answer"

```bash
kubectl apply -f broken-service.yaml
kubectl run client --image=busybox:1.37 --rm -i --restart=Never -- wget -qO- -T 3 http://podinfo-v2/ || true
```

Diagnose it with the checklist from the slides – **no** peeking into the file first:

```bash
kubectl get svc podinfo-v2
kubectl get endpointslices -l kubernetes.io/service-name=podinfo-v2
kubectl describe svc podinfo-v2 | grep -E 'Selector|TargetPort'
kubectl get pods --show-labels
```

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

Fix it (`kubectl edit svc podinfo-v2` or edit and re-apply), then repeat the `wget`.

<p class="check">After the fix the EndpointSlice lists the podinfo Pods and <code>wget</code> answers</p>

---

<!-- _class: labstep lab -->

# Step 6 · LoadBalancer – who fulfils it?

```bash
kubectl apply -f loadbalancer.yaml
kubectl get svc podinfo-lb                           # EXTERNAL-IP <pending> - wait 30 s, still?
kubectl describe svc podinfo-lb | tail -n 5          # any events?

~/course/scripts/start-cloud-provider.sh --background
kubectl get svc podinfo-lb -w                        # an EXTERNAL-IP appears · Ctrl+C
~/course/scripts/lb-url.sh podinfo-lb                # → http://localhost:<port>
curl -s "$(~/course/scripts/lb-url.sh podinfo-lb)" | jq -r .hostname
```

Open that URL in Windows too.

<p class="check"><code>&lt;pending&gt;</code> until a controller exists – then a real address</p>

**Think:** on a cloud, what plays the role of cloud-provider-kind? What would you check if it stayed `<pending>`?

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

```bash
kubectl delete svc podinfo-lb                        # BEFORE stopping cloud-provider-kind
~/course/scripts/start-cloud-provider.sh --stop
kubectl delete namespace lab13
kubens default
```

**1 · Readiness matters.** Make one Pod unready: `kubectl exec <pod> -- curl -s -X POST localhost:9898/readyz/disable`. Does it still answer through the Service? Through `port-forward pod/<pod>`?

**2 · Wrong targetPort.** Edit `podinfo-v2` to `targetPort: 8080`. Endpoints present? What does `wget` say now?

**3 · Across namespaces.** From a client Pod in `default`, reach podinfo in `lab13`. Which shortest name works?

**4 · Port-forward a Service.** `kubectl port-forward svc/podinfo 8080:80` – which Pod answers, and does it change between requests?
