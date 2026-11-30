---
marp: true
theme: course
paginate: true
title: "Lab 8 · Troubleshooting tickets"
footer: "Lab 8 · Troubleshooting tickets · ~25 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 8 · Troubleshooting tickets

### Evidence first, then the fix

About 25 minutes · work in pairs: one drives, one writes down the evidence

---

<!-- _class: labstep lab -->

# How this lab works

```bash
cd ~/course/labs/files/part2/troubleshooting
./scenario.sh list              # the tickets
./scenario.sh start 1           # starts the problem and prints the ticket
./scenario.sh ticket 1          # print a ticket again
./scenario.sh reset             # clean up everything (also when you're done)
```

For every ticket, fill in four things before you fix anything:

| Symptom | Evidence – which command showed it? | Root cause | Fix |
|---|---|---|---|
| what the ticket says | the output that proves it | why it happens | what to change – and where |

Work through **1 → 6**. Tickets **7 and 8** are bonus. Swap driver and writer after each ticket.

---

<!-- _class: labstep lab -->

# The method – keep this page open

```bash
docker ps -a                                              # 1. what state is it in?
docker inspect NAME --format 'exit={{.State.ExitCode}} oom={{.State.OOMKilled}} restarts={{.RestartCount}}'
docker inspect NAME --format '{{.State.Error}}'           # 2. how did it end?
docker logs --tail 30 NAME                                # 3. what did it say?
docker inspect NAME | jq '.[0].Config.Env, .[0].Config.Cmd, .[0].HostConfig.Memory'   # 4. configured how?
docker inspect NAME | jq '.[0].NetworkSettings.Networks | keys'
docker run --rm --network NET busybox:1.37 nslookup OTHER  # 5. can it reach / be reached?
docker inspect NAME --format '{{json .State.Health}}' | jq
```

| State in `docker ps -a` | Start with |
|---|---|
| not listed at all | the error message of the command that should have created it |
| `Created`, `Exited (n)`, `Restarting` | exit code, `OOMKilled`, `.State.Error`, then logs |
| `Up` but not working | health, then connectivity – from inside the network |

---

<!-- _class: labstep lab -->

# Tickets 1 and 2

**Ticket 1** – `./scenario.sh start 1`, then run the command from the ticket.

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<span class="muted">Hint: read the error word by word. Which part of the image reference could be wrong? How would you list what exists?</span>

**Ticket 2** – `./scenario.sh start 2`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<span class="muted">Hint: what does `RestartCount` say? Does the restart policy fix anything, or only repeat it?</span>

---

<!-- _class: labstep lab -->

# Tickets 3 and 4

**Ticket 3** – `./scenario.sh start 3`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<span class="muted">Hint: plain `docker ps` hides it. What state is it in, and what's in `.State.Error`? Compare the command with the image's own `CMD`.</span>

**Ticket 4** – `./scenario.sh start 4`, then wait about 30 seconds

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<span class="muted">Hint: the logs look fine on purpose. What else does `inspect` know about how it ended?</span>

---

<!-- _class: labstep lab -->

# Tickets 5 and 6

**Ticket 5** – `./scenario.sh start 5`, then run the `curl` from the ticket

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<span class="muted">Hint: what does podinfo log about the cache? Can it resolve the Redis name? Which networks are the two containers on?</span>

**Ticket 6** – `./scenario.sh start 6`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<span class="muted">Hint: one command tells you exactly what's missing. Then check the image's documentation on Docker Hub.</span>

---

<!-- _class: labstep lab -->

# Bonus · Tickets 7 and 8

**Ticket 7** – `./scenario.sh start 7`, then run the command from the ticket

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

**Ticket 8** – `./scenario.sh start 8`, wait 20 seconds, then `docker ps`

| Symptom | Evidence | Root cause | Fix |
|---|---|---|---|
| | | | |

<span class="muted">Hint for 8: the healthcheck keeps a log of its last runs. What does the check call, and what does the app answer? Compare the environment with a normal podinfo.</span>

---

<!-- _class: labstep lab -->

# Wrap up

```bash
./scenario.sh reset
docker ps -a --filter name=ts-        # nothing left
```

Discuss with your partner:

- Which tickets did the **logs** solve? Which needed **inspect**? Which only the **error message**?
- Ticket 2 and 4 had restart policies. Did they help or hide the problem?
- For each fix: did you change the **running container** or the **definition**? Which one survives the next deployment?

<div class="note">

In Part 3 you'll meet the Kubernetes version of every one of these tickets: `ImagePullBackOff`, `CrashLoopBackOff`, `OOMKilled`, failing probes.

</div>
