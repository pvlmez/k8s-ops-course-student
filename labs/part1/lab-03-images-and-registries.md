---
marp: true
theme: course
paginate: true
title: "Lab 3 · Images and the local registry"
footer: "Lab 3 · Images and the local registry · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 3 · Images and the local registry

### Find out exactly what you're running – and move images around

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Step 1 · Short names and image IDs

```bash
cd ~/course
docker pull nginx:1.28-alpine
docker pull docker.io/library/nginx:1.28-alpine
docker image inspect nginx:1.28-alpine --format '{{.Id}}'
docker image inspect docker.io/library/nginx:1.28-alpine --format '{{.Id}}'
```

<p class="check">Both IDs are identical – the short name is just shorthand</p>

Now give the image a second name and look again:

```bash
docker tag nginx:1.28-alpine my-nginx:prod
docker images | grep -E 'nginx'
```

**Think:** how much extra disk space did `docker tag` use? Why?

---

<!-- _class: labstep lab -->

# Step 2 · Tags vs digests

Find the digest behind the tag, then pull **by digest**:

```bash
DIGEST_REF=$(docker image inspect ghcr.io/stefanprodan/podinfo:6.17.0 --format '{{index .RepoDigests 0}}')
echo "$DIGEST_REF"
docker pull "$DIGEST_REF"
docker run --rm "$DIGEST_REF" ./podinfo --version
```

<p class="check">Pulling by digest says the image is up to date and runs version 6.17.0</p>

| | Tag `6.17.0` | Digest `sha256:…` |
|---|---|---|
| Can the publisher change what it points to? | | |
| Human-readable? | | |
| Best for production manifests? | | |

---

<!-- _class: labstep lab -->

# Step 3 · Read an image's config and history

```bash
IMG=ghcr.io/stefanprodan/podinfo:6.17.0
docker image inspect $IMG --format 'User:  {{.Config.User}}'
docker image inspect $IMG --format 'Cmd:   {{json .Config.Cmd}}'
docker image inspect $IMG --format 'Ports: {{json .Config.ExposedPorts}}'
docker image inspect $IMG --format 'Dir:   {{.Config.WorkingDir}}'
docker image history $IMG
docker buildx imagetools inspect $IMG | head -n 20
```

| Question | Answer |
|---|---|
| Which user does podinfo run as? | |
| Which instruction created the biggest layer? | |
| Name two CPU platforms this tag supports | |

---

<!-- _class: labstep lab -->

# Step 4 · Explore the layers with `dive`

```bash
dive ghcr.io/stefanprodan/podinfo:6.17.0
```

| Key | Does |
|---|---|
| <span class="kbd">Tab</span> | switch between layer list and file tree |
| <span class="kbd">↑</span> <span class="kbd">↓</span> | move |
| <span class="kbd">Ctrl</span>+<span class="kbd">U</span> | show only files changed in this layer |
| <span class="kbd">Ctrl</span>+<span class="kbd">C</span> | quit |

Find: the layer that adds the `podinfo` binary – how big is it? Where is the `ui` folder? What efficiency score does the image get?

<div class="tip">

`dive` can't read the image? Use an archive: `docker save IMAGE -o /tmp/p.tar` then `dive --source docker-archive /tmp/p.tar`

</div>

---

<!-- _class: labstep lab -->

# Step 5 · Push to your own registry

```bash
./scripts/start-registry.sh
docker tag ghcr.io/stefanprodan/podinfo:6.17.0 localhost:5001/podinfo:6.17.0
docker tag ghcr.io/stefanprodan/podinfo:6.17.0 localhost:5001/team-a/podinfo:stable
docker push localhost:5001/podinfo:6.17.0
docker push localhost:5001/team-a/podinfo:stable

curl -s localhost:5001/v2/_catalog | jq
curl -s localhost:5001/v2/podinfo/tags/list | jq
```

Did the second push upload the layers again? Read the push output.

Now prove the registry really has it – delete your local copy and pull it back:

```bash
docker image rm localhost:5001/podinfo:6.17.0
docker pull localhost:5001/podinfo:6.17.0
```

<p class="check">The catalog lists <code>podinfo</code> and <code>team-a/podinfo</code> · the second push said "Layer already exists"</p>

---

<!-- _class: labstep lab -->

# Step 6 · Save and load

```bash
docker save localhost:5001/podinfo:6.17.0 -o /tmp/podinfo.tar
ls -lh /tmp/podinfo.tar
tar -tf /tmp/podinfo.tar | head        # it's just a tar file

docker image rm localhost:5001/podinfo:6.17.0
docker load -i /tmp/podinfo.tar
docker images | grep localhost:5001
```

<p class="check"><code>docker load</code> restores the image with its name and tag</p>

**Think:** how would you get this image onto a server with no internet and no registry?

---

<!-- _class: labstep lab -->

# Step 7 · Clean up

```bash
rm -f /tmp/podinfo.tar
docker image rm my-nginx:prod localhost:5001/team-a/podinfo:stable
docker image prune -f
docker system df
```

Leave the **registry container running** – you use it again in Part 2.

### What you proved

- Short names are shorthand for full names – same image ID
- A tag is a pointer; `docker tag` copies nothing
- A digest pins exact content
- Registries share one API – push and pull work the same everywhere
- Layers are uploaded and stored once

---

<!-- _class: labstep lab -->

# Stretch goals

**1 · Compare two versions.** Pull `ghcr.io/stefanprodan/podinfo:6.16.0` and compare its layer digests with 6.17.0:

```bash
for v in 6.16.0 6.17.0; do
  docker image inspect ghcr.io/stefanprodan/podinfo:$v --format "$v {{json .RootFS.Layers}}" | cut -c1-200
done
```

Which layers – if any – do they share? Why might that be?

---

<!-- _class: labstep lab -->

# Stretch goals (continued)

**2 · Another platform.** What happens with this – and why?

```bash
docker run --rm --platform linux/arm64 busybox:1.37 uname -m
```

**3 · Registry internals.** `curl -sI localhost:5001/v2/podinfo/manifests/6.17.0` – which header holds the digest?

Clean up: `docker image rm ghcr.io/stefanprodan/podinfo:6.16.0 && docker pull --platform linux/amd64 busybox:1.37`
