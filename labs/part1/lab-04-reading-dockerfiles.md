---
marp: true
theme: course
paginate: true
title: "Lab 4 · Build, compare, lint and scan"
footer: "Lab 4 · Build, compare, lint and scan · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 4 · Build, compare, lint and scan

### Review two images of the same app like an ops engineer

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Before you start

```bash
cd ~/course/labs/files/part1/sample-app
ls -la
cat Dockerfile.bad
cat Dockerfile.good
```

| File | What it is |
|---|---|
| `app.py` | a tiny Python web service – standard library only |
| `Dockerfile.bad` | deliberately full of problems |
| `Dockerfile.good` | the same app, built well |
| `Dockerfile.good.dockerignore` | allow-list: only `app.py` goes into the good image |
| `secrets.env` | **fake** credentials, to show how secrets leak |

Before you build anything: write down three problems you can see in `Dockerfile.bad`.

---

<!-- _class: labstep lab -->

# Step 1 · Build both images

```bash
docker build -f Dockerfile.bad  -t sample:bad  .
docker build -f Dockerfile.good -t sample:good .
```

The bad build downloads a large base image the first time – read the build output while you wait:

- Which steps show `CACHED`?
- What does each `[n/m]` line correspond to in the Dockerfile?

Now change one character in `app.py` (e.g. edit a comment) and rebuild the **good** image:

```bash
docker build -f Dockerfile.good -t sample:good .
```

<p class="check">The FROM, RUN and WORKDIR steps show CACHED; COPY and everything after it rebuild</p>

---

<!-- _class: labstep lab -->

# Step 2 · Compare size, user and history

```bash
docker images sample
docker run --rm sample:bad  id
docker run --rm sample:good id
docker image history sample:good
docker image inspect sample:good --format '{{json .Config.Labels}}' | jq
```

| | `sample:bad` | `sample:good` |
|---|---|---|
| Image size | | |
| Runs as user | | |
| Python version (`docker run --rm IMAGE python --version`) | | |
| Has a healthcheck? (`docker inspect` → `.Config.Healthcheck`) | | |

<p class="check">bad is around 1 GB and runs as root · good is around 50 MB and runs as uid 10001</p>

---

<!-- _class: labstep lab -->

# Step 3 · Find the leaked secrets

**Secret 1** – baked in with `ENV`:

```bash
docker history --no-trunc sample:bad | grep API_KEY
docker run --rm sample:bad env | grep API_KEY
```

**Secret 2** – copied in, then "deleted" in a later layer:

```bash
docker run --rm sample:bad ls /app                # secrets.env is not visible...
mkdir -p /tmp/bad && docker save sample:bad | tar -x -C /tmp/bad
for f in /tmp/bad/blobs/sha256/*; do
  tar -xOf "$f" app/secrets.env 2>/dev/null && echo "^ found in layer ${f##*/}"
done
rm -rf /tmp/bad
```

<p class="check">You can read both "secrets" – the deleted file is still inside an earlier layer</p>

**Think:** what would a real fix for each secret look like?

---

<!-- _class: labstep lab -->

# Step 4 · Run both and time `docker stop`

```bash
docker run -d --name bad  -p 8001:8000 sample:bad
docker run -d --name good -p 8002:8000 sample:good
sleep 5
curl -s localhost:8001 | jq ; curl -s localhost:8002 | jq
docker ps --format 'table {{.Names}}\t{{.Status}}'      # note "(healthy)"

docker top bad                     # who is PID 1 of the bad container?
time docker stop bad
time docker stop good
docker logs good | tail -n 2
docker ps -a --filter name=bad --filter name=good --format 'table {{.Names}}\t{{.Status}}'
```

<p class="check">bad: the full grace period (3 s on Docker Desktop), Exited (137) · good: under a second, Exited (0), log says "SIGTERM received"</p>

```bash
docker rm bad good
```

---

<!-- _class: labstep lab -->

# Step 5 · Lint with hadolint

```bash
hadolint Dockerfile.bad
hadolint Dockerfile.good
```

Match each hadolint finding to a row of the problem table from the slides. Then answer:

| Question | Answer |
|---|---|
| How many findings for `Dockerfile.bad`? For `Dockerfile.good`? | |
| Which problems did hadolint **not** catch? | |

Look up one rule you don't understand: `https://github.com/hadolint/hadolint/wiki/DL3020` (replace the code).

<p class="check">hadolint flags the bad file several times and the good file not at all (or nearly)</p>

---

<!-- _class: labstep lab -->

# Step 6 · Scan with trivy

```bash
trivy image --severity HIGH,CRITICAL --quiet sample:bad  | tail -n 25
trivy image --severity HIGH,CRITICAL --quiet sample:good
trivy image --severity HIGH,CRITICAL --quiet ghcr.io/stefanprodan/podinfo:6.17.0
```

| Image | HIGH | CRITICAL |
|---|---|---|
| `sample:bad` | | |
| `sample:good` | | |
| `podinfo:6.17.0` | | |

For one finding, note the **package**, the **installed** version and the **fixed** version. What would the fix be?

<p class="check">The bad image has many findings, the good one few or none</p>

<div class="note">

The first scan downloads trivy's vulnerability database (tens of MB) – it was pre-pulled in Lab 0 if you ran `prepull-images.sh`.

</div>

---

<!-- _class: labstep lab -->

# Step 7 · Fix it yourself

Make your own copy and fix **at least three** problems: an explicit small tag, a non-root user, exec-form `CMD`, no secrets…

```bash
cp Dockerfile.bad Dockerfile.mine
printf '*\n!app.py\n' > Dockerfile.mine.dockerignore     # keep secrets out of the context
code Dockerfile.mine                                      # or: nano Dockerfile.mine
docker build -f Dockerfile.mine -t sample:mine .
```

Prove each fix:

```bash
hadolint Dockerfile.mine
docker run --rm sample:mine id
docker run -d --name mine sample:mine && sleep 2 && time docker stop mine && docker rm mine
docker images sample
```

<p class="check">Fewer hadolint findings, not root, stops in under a second</p>

Hint for Debian-based images: `RUN useradd -r -u 10001 app` then `USER 10001`.

---

<!-- _class: labstep lab -->

# Stretch goals, then clean up

**1 · Find the layer.** Use `dive sample:bad` to find the layer that still contains `secrets.env`, and how much space `apt-get install curl vim` added.

**2 · ENTRYPOINT vs CMD.** What do these do, and why?

```bash
docker run --rm sample:good python --version
docker run --rm --entrypoint sh sample:good -c 'id; ls -la'
```

**3 · Push your fixed image** to the local registry as `localhost:5001/sample:1.0.0` and list its tags with `curl`.

**When you're done:**

```bash
docker rm -f bad good mine 2>/dev/null; true
rm -f Dockerfile.mine Dockerfile.mine.dockerignore
git checkout -- app.py                                        # undo your Step 1 edit
docker image rm sample:bad sample:mine 2>/dev/null; true
```
