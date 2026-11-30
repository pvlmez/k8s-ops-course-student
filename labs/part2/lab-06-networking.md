---
marp: true
theme: course
paginate: true
title: "Lab 6 · Connect podinfo to Redis"
footer: "Lab 6 · Connect podinfo to Redis · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 6 · Connect podinfo to Redis

### A two-container app that talks by name

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Before you start

```bash
docker rm -f test podinfo podinfo2 redis 2>/dev/null; docker network rm app-net 2>/dev/null; true
docker network ls
```

| Network | What you'll use it for |
|---|---|
| `bridge` | the default – Step 1 shows its limits |
| `app-net` | the network you create in Step 2 |

---

<!-- _class: labstep lab -->

# Step 1 · Names on the default bridge

```bash
docker run -d --name test alpine:3.22 sleep 600
docker run --rm alpine:3.22 ping -c 1 test

TEST_IP=$(docker inspect test --format '{{.NetworkSettings.IPAddress}}')
echo "$TEST_IP"
docker run --rm alpine:3.22 ping -c 1 "$TEST_IP"
docker run --rm alpine:3.22 cat /etc/resolv.conf     # which DNS server does it use?
```

<p class="check">By name: "bad address 'test'" · by IP: 1 packet received</p>

```bash
docker rm -f test
```

---

<!-- _class: labstep lab -->

# Step 2 · A network with DNS

```bash
docker network create app-net
docker run -d --name redis --network app-net redis:8.0-alpine
docker run -d --name podinfo --network app-net -p 8080:9898 \
  -e PODINFO_CACHE_SERVER=tcp://redis:6379 ghcr.io/stefanprodan/podinfo:6.17.0

docker run --rm --network app-net busybox:1.37 nslookup redis
docker run --rm --network app-net alpine:3.22 cat /etc/resolv.conf
docker network inspect app-net --format '{{range .Containers}}{{.Name}} {{.IPv4Address}}{{"\n"}}{{end}}'
```

<p class="check"><code>nslookup</code> answers from <b>127.0.0.11</b> with Redis's IP · both containers are listed on app-net</p>

**Think:** Redis has no `-p`. Who can reach it?

---

<!-- _class: labstep lab -->

# Step 3 · Store and read data through podinfo

```bash
curl -s -X POST -d 'hello from <your name>' localhost:8080/cache/greeting -w '%{http_code}\n'
curl -s localhost:8080/cache/greeting; echo
curl -s localhost:8080/cache/nothing-here -w '%{http_code}\n'

docker exec redis redis-cli KEYS '*'
docker exec redis redis-cli GET greeting
```

What is the **other** key in Redis? Compare it with:

```bash
docker exec podinfo hostname
```

<p class="check">POST returns 202, GET returns your text, a missing key returns 404, Redis holds <code>greeting</code> plus podinfo's hostname</p>

---

<!-- _class: labstep lab -->

# Step 4 · Break it – diagnose it

A colleague started a second podinfo, but forgot the network:

```bash
docker run -d --name podinfo2 -p 8081:9898 \
  -e PODINFO_CACHE_SERVER=tcp://redis:6379 ghcr.io/stefanprodan/podinfo:6.17.0
curl -s -X POST -d 'test' localhost:8081/cache/k1 -w '  (HTTP %{http_code})\n'
```

It fails – the status says **200**, the **body** says `"code": 500`. Never trust a status code alone. Find out why – **without** reading ahead:

```bash
docker logs podinfo2 2>&1 | tail -n 5 | jq -r '.msg + " " + (.error // "")'
docker exec podinfo2 nslookup redis
docker inspect podinfo2 --format '{{json .NetworkSettings.Networks}}' | jq 'keys'
```

| Question | Your answer |
|---|---|
| What does podinfo2 log? | |
| Does `redis` resolve inside podinfo2? | |
| Which network(s) is podinfo2 on? | |

---

<!-- _class: labstep lab -->

# Step 5 · Fix it – without recreating the container

```bash
docker network connect app-net podinfo2
docker exec podinfo2 nslookup redis
curl -s -X POST -d 'test' localhost:8081/cache/k1 -w '%{http_code}\n'
curl -s localhost:8080/cache/k1; echo          # read it back through the OTHER podinfo
```

<p class="check">The POST now returns 202 – and the first podinfo can read what the second one wrote</p>

**Think:** `docker network connect` fixed the running container. What would happen the next time someone recreates it with the same `docker run` command? What's the real fix?

---

<!-- _class: labstep lab -->

# Clean up and stretch goals

```bash
docker rm -f podinfo podinfo2 redis
docker network rm app-net
```

**1 · Ports.** Publish Redis on `127.0.0.1:6379` only. From Ubuntu, can you reach it with `nc -zv 127.0.0.1 6379`? What changes if you publish it as `-p 6379:6379`?

**2 · Aliases.** Start Redis with `--network-alias cache`. Can podinfo use `tcp://cache:6379`? Why might that be useful during a migration?

**3 · No network.** `docker run --rm --network none alpine:3.22 ip addr` – what's left?
