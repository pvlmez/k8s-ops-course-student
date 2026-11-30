---
marp: true
theme: course
paginate: true
title: "Lab 2 · Operate podinfo with the Docker CLI"
footer: "Lab 2 · Operate podinfo with the Docker CLI · ~25 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 2 · Operate podinfo with the Docker CLI

### Run, reach, inspect, reconfigure and stop a real app

About 25 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Before you start

```bash
cd ~/course
docker rm -f web web2 sleeper 2>/dev/null; true     # clean slate
```

**Tip:** open a second terminal tab and run this – leave it running for the whole lab:

```bash
docker events --format '{{.Time}} {{.Type}} {{.Action}} {{.Actor.Attributes.name}}'
```

Every command you run in tab 1 shows up in tab 2 as engine events.

You will practise: `run` and ports · `logs` · `exec` · `inspect` · configuration with `-e` · `stop`/`kill` and exit codes · clean-up.

---

<!-- _class: labstep lab -->

# Step 1 · Run podinfo and reach it

```bash
docker run -d --name web -p 8080:9898 ghcr.io/stefanprodan/podinfo:6.17.0
docker ps
curl -s localhost:8080 | jq
```

Open **http://localhost:8080** in your Windows browser. Then answer from the output:

| Question | Your answer |
|---|---|
| Which **host** port maps to which **container** port? (`PORTS` column) | |
| What `hostname` does podinfo report? What does it match in `docker ps`? | |
| Which `version` is running? | |

Try running a second container on the **same** host port:

```bash
docker run -d --name clash -p 8080:9898 ghcr.io/stefanprodan/podinfo:6.17.0
```

<p class="check">The second run fails with "port is already allocated"</p>

```bash
docker rm clash     # it was created, but never started - clean it up
```

---

<!-- _class: labstep lab -->

# Step 2 · Logs

```bash
docker logs web                     # podinfo logs one JSON object per line
docker logs web 2>&1 | jq -r .msg   # just the messages
```

podinfo only logs startup at the default level. Run a copy that logs **every request**:

```bash
docker run -d --name chatty -p 8082:9898 -e PODINFO_LEVEL=debug ghcr.io/stefanprodan/podinfo:6.17.0
docker logs -f chatty               # leave this following...
```

In **another** tab, send some traffic and watch the log:

```bash
for i in 1 2 3 4 5; do curl -s localhost:8082/version >/dev/null; done
curl -s localhost:8082/status/500    # ask podinfo to return an error
```

Press <span class="kbd">Ctrl</span>+<span class="kbd">C</span> to stop following, then:

```bash
docker logs --tail 3 -t chatty; docker rm -f chatty    # timestamps, then clean up
```

<p class="check">Each request appeared in the log stream as you made it</p>

---

<!-- _class: labstep lab -->

# Step 3 · A shell inside with `exec`

```bash
docker exec -it web sh
```

You are now **inside** the `web` container. Investigate:

```bash
whoami && id                  # which user runs podinfo?
ps                            # which PID does podinfo have? what else runs?
pwd && ls                     # where are we? what's here?
env | sort                    # environment variables
wget -qO- localhost:9898/env | head -c 300; echo
exit
```

```bash
docker ps        # still running? exiting the shell didn't stop the container
```

<p class="check">podinfo runs as user <code>app</code> (not root) as PID 1, and <code>web</code> is still Up after you exit</p>

---

<!-- _class: labstep lab -->

# Step 4 · Answer questions with `inspect`

Use `docker inspect web` with `--format` or `jq` to answer:

| Question | Hint |
|---|---|
| What is the container's IP address? | `--format '{{.NetworkSettings.IPAddress}}'` |
| Which command does it run? | `--format '{{json .Config.Cmd}}'` |
| Which user does the image say to run as? | `--format '{{.Config.User}}'` |
| When did it start? | `.State.StartedAt` |
| Is there a memory limit? | `.HostConfig.Memory` (0 = none) |
| What is its restart policy? | `.HostConfig.RestartPolicy.Name` |

```bash
docker inspect web | jq '.[0].State'
docker inspect web | jq '.[0].HostConfig | {Memory, NanoCpus, RestartPolicy}'
```

<p class="check">You found an IP like 172.17.0.x, command <code>["./podinfo"]</code>, user <code>app</code>, no memory limit</p>

---

<!-- _class: labstep lab -->

# Step 5 · Same image, different configuration

```bash
docker run -d --name web2 -p 8081:9898 \
  -e PODINFO_UI_COLOR=teal \
  -e PODINFO_UI_MESSAGE="Hello from <your name>" \
  ghcr.io/stefanprodan/podinfo:6.17.0
```

Open **http://localhost:8080** and **http://localhost:8081** side by side.

Now try to change the message of `web2` **without** a new container. (Hint: you can't.)
Instead, replace it:

```bash
docker rm -f web2
docker run -d --name web2 -p 8081:9898 -e PODINFO_UI_COLOR=orange \
  -e PODINFO_UI_MESSAGE="Replaced, not modified" ghcr.io/stefanprodan/podinfo:6.17.0
```

<p class="check">Two browser tabs, two looks – one image</p>

**Think:** what would you have to write down so a colleague could recreate `web2` exactly? (Part 2: Compose files do this for you.)

---

<!-- _class: labstep lab -->

# Step 6 · Stop vs kill – exit codes

```bash
time docker stop -t 10 web         # 10 s grace period: how long did it take?
docker logs web 2>&1 | tail -n 2 | jq -r .msg
docker kill web2                   # no grace period at all
docker run -d --name sleeper alpine:3.22 sleep 600
time docker stop -t 10 sleeper     # how long this time?
docker ps -a --format 'table {{.Names}}\t{{.Status}}'
```

Fill in:

| Container | Stopped with | Took | Exit code | Why that code? |
|---|---|---|---|---|
| `web` | `stop` | | | |
| `web2` | `kill` | | | |
| `sleeper` | `stop` | | | |

<p class="check">web: ~3 s, exit 0 · web2: instant, exit 137 · sleeper: the full 10 s, exit 137</p>

`-t 10` sets the grace period for this stop. Without it, Docker Desktop uses **3 s** – a Linux server's Docker Engine uses 10 s.

---

<!-- _class: labstep lab -->

# Step 7 · Start again, then clean up

A stopped container still exists – with its name, config and logs:

```bash
docker start web
docker logs web 2>&1 | jq -r .msg    # logs from BOTH runs
curl -s localhost:8080/healthz
```

Now clean up:

```bash
docker rm -f web web2 sleeper
docker container prune               # anything else stopped? read the list, answer y
docker ps -a
docker system df                     # images are still here - only containers went
```

<p class="check"><code>docker ps -a</code> shows nothing from this lab · <code>docker images</code> still lists podinfo</p>

---

<!-- _class: labstep lab -->

# Stretch goals

**1 · Crash it.** podinfo has an endpoint that makes the process exit:

```bash
docker run -d --name crashy -p 8083:9898 ghcr.io/stefanprodan/podinfo:6.17.0
curl -s localhost:8083/panic
docker ps -a --filter name=crashy        # what status and exit code?
docker logs crashy 2>&1 | tail -n 1 | jq -r .msg
```

---

<!-- _class: labstep lab -->

# Stretch goals (continued)

**2 · A grace period that's too short.** podinfo needs ~3 s to drain; Docker Desktop's default grace period is 3 s. Run this a few times – what exit codes do you get, and what would that mean for users in production?

```bash
docker run -d --name drain ghcr.io/stefanprodan/podinfo:6.17.0
sleep 2; time docker stop drain; docker inspect drain --format '{{.State.ExitCode}}'; docker rm drain
```

**2b · Fix the slow stop.** Run the sleeper with `--init` and time `docker stop` again. What changed, and why? (Look at `docker top`.)

**3 · Copy a file out.** Copy podinfo's web page from `/home/app/ui/vue.html` to Ubuntu with `docker cp` and find the text that shows the UI message.

**4 · Interactive throw-away.** `docker run --rm -it alpine:3.22 sh` – install a tool with `apk add curl`, exit, run it again. Is curl still there?

Clean up: `docker rm -f crashy sleeper 2>/dev/null`
