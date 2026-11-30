---
marp: true
theme: course
paginate: true
title: "Lab 7 · podinfo + Redis with Compose"
footer: "Lab 7 · podinfo + Redis with Compose · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 7 · podinfo + Redis with Compose

### Run, change and tear down the whole app from one file

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Step 1 · Read the file, start the project

```bash
docker rm -f podinfo podinfo2 redis 2>/dev/null; true        # leftovers from Lab 6
cd ~/course/labs/files/part2/compose
cat compose.yaml
docker compose config | head -n 30      # variables filled in, defaults added
docker compose up -d
docker compose ps
```

| Question | Your answer |
|---|---|
| In which order did Compose start the containers? Why? | |
| What does the `STATUS` column show for redis? | |
| What are the containers called? | |

<p class="check">Both services are Up; redis shows <code>(healthy)</code></p>

---

<!-- _class: labstep lab -->

# Step 2 · Use it – and see what Compose created

```bash
curl -s -X POST -d 'stored by compose' localhost:8080/cache/k -w '%{http_code}\n'
curl -s localhost:8080/cache/k; echo
docker compose exec redis redis-cli KEYS '*'

docker network ls | grep podinfo-stack
docker volume ls  | grep podinfo-stack
docker compose logs --tail 5 podinfo
```

Open **http://localhost:8080** – what message and colour does podinfo show? Where were they set?

<p class="check">You see a network <code>podinfo-stack_default</code> and a volume <code>podinfo-stack_redis-data</code> you never created by hand</p>

---

<!-- _class: labstep lab -->

# Step 3 · Change configuration

Put your own message in a `.env` file – Compose reads it automatically:

```bash
echo 'UI_MESSAGE=Hello from <your name>' > .env
docker compose up -d                    # read the output: what was Recreated? what was Running?
docker compose ps
```

Refresh the browser. Now run `up -d` again with **no** change:

```bash
docker compose up -d
```

<p class="check">Only podinfo was recreated; Redis kept running · the second <code>up -d</code> changed nothing</p>

**Think:** this is *declarative* – you describe the end state, the tool works out the steps. Where have you seen this before?

---

<!-- _class: labstep lab -->

# Step 4 · Does the data survive?

```bash
docker compose down                     # what does it remove? read the output
docker ps -a | grep podinfo-stack       # anything left?
docker volume ls | grep podinfo-stack   # and the volume?

docker compose up -d
docker compose exec redis redis-cli GET k
```

<p class="check">After <code>down</code> + <code>up</code>, Redis still returns "stored by compose"</p>

---

<!-- _class: labstep lab -->

# Step 5 · Upgrade and roll back with a variable

The image tag is a variable with a default: `podinfo:${PODINFO_VERSION:-6.17.0}`.

```bash
PODINFO_VERSION=6.16.0 docker compose up -d          # "roll back" to the previous release
curl -s localhost:8080/version | jq -r .version

docker compose up -d                                 # back to the default, 6.17.0
curl -s localhost:8080/version | jq -r .version
docker compose exec redis redis-cli GET k            # data untouched by either change
```

<p class="check">Version goes 6.16.0 → 6.17.0, and the cached data is still there</p>

**Think:** how long was podinfo unavailable during each change? (Hint: there's one container.) Part 3 fixes this with rolling updates.

---

<!-- _class: labstep lab -->

# Step 6 · Crash it – the restart policy

podinfo has `restart: unless-stopped`. Crash it and watch:

```bash
docker compose ps podinfo
curl -s localhost:8080/panic               # podinfo exits with code 255
sleep 3
docker compose ps podinfo                  # Up again?
docker inspect podinfo-stack-podinfo-1 --format 'RestartCount={{.RestartCount}}'
docker compose logs --tail 3 podinfo
```

<p class="check">podinfo is Up again and RestartCount is 1 – Docker restarted it, nobody typed anything</p>

Module 8 covers restart policies – and what happens when a container crashes again and again.

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

```bash
rm -f .env
docker compose down -v                  # -v: the volume - and the data - go too
docker volume ls | grep podinfo-stack   # nothing
```

**1 · Scale.** `docker compose up -d --scale podinfo=2` fails. Read the error. What would you change in the file to run two podinfo containers? What would then be missing?

**2 · Ordering.** Remove the `depends_on` block, run `docker compose down && docker compose up -d`, and check podinfo's logs. Does it cope with Redis starting later?

**3 · Validation.** Introduce a YAML mistake (bad indentation) and run `docker compose config`. How helpful is the error?

Undo your edits afterwards: `git checkout -- compose.yaml`
