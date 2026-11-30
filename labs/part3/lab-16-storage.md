---
marp: true
theme: course
paginate: true
title: "Lab 16 · Keep the data"
footer: "Lab 16 · Keep the data · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 16 · Keep the data

### Which data survives what – and what deletes it

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Step 1 · A class and a claim that waits

```bash
kubectl create namespace lab16 && kubens lab16
cd ~/course/labs/files/part3/lab16-storage
kubectl get storageclass
kubectl describe storageclass standard | grep -E 'Provisioner|ReclaimPolicy|VolumeBindingMode'
kubectl apply -f pvc.yaml
kubectl get pvc
kubectl describe pvc podinfo-data | tail -n 3
```

| Question | Your answer |
|---|---|
| Which class is the default? Its reclaim policy? | |
| PVC STATUS – and what do the Events say it's waiting for? | |

<p class="check">PVC <b>Pending</b> – waiting for its first consumer, which is normal</p>

---

<!-- _class: labstep lab -->

# Step 2 · Data that outlives the Pod

```bash
kubectl apply -f podinfo-pvc.yaml
kubectl rollout status deployment/podinfo
kubectl get pvc,pv
HASH=$(kubectl exec deploy/podinfo -- curl -s -X POST -d 'kept on a PV' localhost:9898/store | jq -r .hash)
echo $HASH
kubectl exec deploy/podinfo -- ls -l /data

kubectl delete pod -l app=podinfo                  # the Deployment replaces it
kubectl rollout status deployment/podinfo
kubectl exec deploy/podinfo -- curl -s localhost:9898/store/$HASH; echo
```

<p class="check">The new Pod returns <b>kept on a PV</b></p>

**Think:** write a second file, then run `kubectl rollout restart deployment/podinfo`. Why does this Deployment use `strategy: Recreate`?

---

<!-- _class: labstep lab -->

# Step 3 · Where is the volume?

```bash
kubectl get pv -o custom-columns=NAME:.metadata.name,CLAIM:.spec.claimRef.name,RECLAIM:.spec.persistentVolumeReclaimPolicy,PATH:.spec.hostPath.path,LOCAL:.spec.local.path
kubectl get pv -o jsonpath='{.items[0].spec.nodeAffinity}' | jq
NODE=$(kubectl get pod -l app=podinfo -o jsonpath='{.items[0].spec.nodeName}'); echo $NODE
docker exec $NODE ls -l /var/local-path-provisioner/
```

| Question | Your answer |
|---|---|
| Which node holds the data? | |
| What would happen to this Pod if that node died? | |

<p class="check">The file you stored is in a directory on <b>one node</b> – the kind node is a container, so <code>docker exec</code> reaches it</p>

---

<!-- _class: labstep lab -->

# Step 4 · Redis as a StatefulSet

```bash
kubectl apply -f redis-statefulset.yaml
kubectl get pods -l app=redis -w                   # order of start-up? · Ctrl+C when both Running
kubectl get pvc
kubectl exec redis-0 -- redis-cli SET owner "<your name>"
kubectl exec redis-1 -- redis-cli GET owner        # empty - two independent servers
kubectl delete pod redis-0
kubectl get pods -l app=redis -w                   # same name comes back · Ctrl+C
kubectl exec redis-0 -- redis-cli GET owner
kubectl run dns --image=busybox:1.37 --rm -i --restart=Never -- nslookup redis-0.redis
```

<p class="check"><code>redis-0</code> keeps its <b>name</b>, its <b>PVC</b> and its <b>data</b> · DNS resolves <code>redis-0.redis</code></p>

---

<!-- _class: labstep lab -->

# Step 5 · Delete the StatefulSet – what's left?

```bash
kubectl delete statefulset redis
kubectl get pods,pvc
kubectl apply -f redis-statefulset.yaml
kubectl rollout status statefulset/redis
kubectl exec redis-0 -- redis-cli GET owner
```

| Question | Your answer |
|---|---|
| Which objects survived `delete statefulset`? | |
| Is your value still there after re-creating it? Why? | |

<p class="check">The PVCs survive the StatefulSet – and so does the data</p>

---

<!-- _class: labstep lab -->

# Step 6 · Clean up – and watch the data go

```bash
kubectl get pv                                     # note the names and RECLAIM POLICY
kubectl delete namespace lab16                     # deletes the PVCs in it...
kubectl get pv                                     # ...and with reclaimPolicy Delete, the PVs (give it a few seconds)
docker exec course-worker ls /var/local-path-provisioner/ ; docker exec course-worker2 ls /var/local-path-provisioner/
kubens default
```

<p class="check">PVs and directories gone – <b>deleting a namespace deleted the data</b></p>

### Stretch goals

**1 · Retain.** Create a StorageClass copy of `standard` with `reclaimPolicy: Retain`, use it in a PVC, delete the PVC. What state is the PV in? How would you reuse it?

**2 · Scale.** Scale the StatefulSet to 3, then to 1. Which Pods go, in which order? Which PVCs remain?

**3 · Too big.** Request `storage: 10Ti`. Does local-path care? Would a cloud provider?
