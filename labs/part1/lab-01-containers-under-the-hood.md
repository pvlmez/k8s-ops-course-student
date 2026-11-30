---
marp: true
theme: course
paginate: true
title: "Lab 1 · Containers under the hood"
footer: "Lab 1 · Containers under the hood · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 1 · Containers under the hood

### See namespaces, cgroups and layers for yourself

About 20 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Before you start

You need Lab 0 finished (`validate-environment.sh` says **READY**).

```bash
cd ~/course

# Start from a clean slate - ignore "No such container" messages
docker rm -f web limited hungry 2>/dev/null; true
```

| Step | You will see | Kernel feature |
|---|---|---|
| 1 | a container is a process | – |
| 2 | different views inside and outside | namespaces |
| 3 | a container built by hand | namespaces |
| 4 | memory and CPU limits, an OOM kill | cgroups |
| 5 | changes vanish with the container | layers |

Stuck? Put your hand up. Finished? Try the stretch goals on the last page.

---

<!-- _class: labstep lab -->

# Step 1 · A container is a process

```bash
docker run -d --name web nginx:1.28-alpine     # start nginx in the background
docker ps                                       # STATUS should be "Up"
docker top web                                  # its processes, with host PIDs
```

Now look for those processes from three places:

```bash
ps aux | grep '[n]ginx'                                  # 1. from Ubuntu
docker run --rm --pid=host alpine:3.22 ps | grep nginx   # 2. sharing Docker's PID namespace
docker exec web ps                                       # 3. from inside the container
```

<p class="check"><code>docker top</code> and place 2 show the same PIDs · place 1 shows nothing · place 3 shows nginx as PID 1</p>

**Think:** why does Ubuntu's `ps` show nothing? (Hint: Module 0's environment diagram.)

---

<!-- _class: labstep lab -->

# Step 2 · Inside vs outside – namespaces

Run each pair and compare the answers. Fill in the table as you go.

```bash
docker exec web hostname                         ;  hostname
docker exec web ip addr show eth0                ;  ip -brief addr
docker exec web cat /etc/os-release | head -n 2  ;  head -n 2 /etc/os-release
docker exec web uname -r                         ;  uname -r
```

| | Inside the container | Ubuntu | Namespace |
|---|---|---|---|
| hostname | | | uts |
| IP address of eth0 | | | net |
| distro | | | mnt |
| kernel version | | | *none – shared!* |

<p class="check">Everything differs except the kernel version</p>

---

<!-- _class: labstep lab -->

# Step 3 · Build a "container" by hand

No Docker this time – just the kernel, from your Ubuntu shell:

```bash
# Ask for new UTS and PID namespaces and start bash inside them
sudo unshare --uts --pid --fork --mount-proc bash
```

You are now root inside new namespaces. Try:

```bash
hostname my-first-container
hostname
ps aux          # how many processes can you see? what PID is bash?
echo $$         # this shell's PID
exit
```

Back in your normal shell:

```bash
hostname        # unchanged?
```

<p class="check">Inside, bash was PID 1 and only 2 processes were visible · outside, the hostname is unchanged</p>

---

<!-- _class: labstep lab -->

# Step 4a · cgroup limits are files

```bash
docker run -d --name limited --memory 64m --cpus 0.5 nginx:1.28-alpine

docker exec limited cat /sys/fs/cgroup/memory.max
docker exec limited cat /sys/fs/cgroup/cpu.max
docker exec limited cat /sys/fs/cgroup/pids.max
docker stats --no-stream limited
```

| File | Value | Meaning |
|---|---|---|
| `memory.max` | `67108864` | 64 MiB hard limit |
| `cpu.max` | `50000 100000` | 50 ms CPU per 100 ms = half a CPU |
| `pids.max` | `max` | no process limit set – try `--pids-limit 50` |

Compare with the `web` container, which has no limits:

```bash
docker exec web cat /sys/fs/cgroup/memory.max
```

<p class="check"><code>limited</code> shows 67108864 · <code>web</code> shows <code>max</code></p>

---

<!-- _class: labstep lab -->

# Step 4b · Hit the memory limit

`tail /dev/zero` keeps reading an endless line into memory until something stops it.

```bash
docker run --name hungry --memory 32m --memory-swap 32m \
  alpine:3.22 sh -c 'tail /dev/zero'

echo "exit code: $?"
docker inspect hungry --format 'OOMKilled={{.State.OOMKilled}} ExitCode={{.State.ExitCode}}'
docker ps -a --filter name=hungry
```

```text
exit code: 137
OOMKilled=true ExitCode=137
```

<p class="check">Exit code 137 and OOMKilled=true</p>

**Remember:** 137 = 128 + 9 → the process got signal 9 (SIGKILL). With `OOMKilled=true`, the kernel's out-of-memory killer did it because the cgroup limit was reached. You will see this again in Kubernetes.

---

<!-- _class: labstep lab -->

# Step 5 · The writable layer is temporary

```bash
# 1. Change something inside the running container
docker exec web sh -c 'echo "I was here" > /usr/share/nginx/html/note.txt'
docker exec web sh -c 'rm /usr/share/nginx/html/50x.html'

# 2. What differs from the image?  A = added, C = changed, D = deleted
docker diff web

# 3. Remove the container, start a new one from the same image
docker rm -f web
docker run --rm nginx:1.28-alpine ls /usr/share/nginx/html
```

<p class="check"><code>docker diff</code> shows your A and D lines · the new container still has <code>50x.html</code> and no <code>note.txt</code></p>

**Think:** if a database ran in this container, where would its data be after `docker rm`? (Part 2: volumes.)

---

<!-- _class: labstep lab -->

# Clean up

```bash
docker rm -f web limited hungry 2>/dev/null; true
docker ps -a        # nothing from this lab should be left
```

### What you proved

- A container is a process the host can see – with different PIDs
- Namespaces give it its own hostname, network, filesystem and PID numbering
- `unshare` does the same thing without Docker
- cgroup limits are visible as files – go over memory and you get **exit 137**
- Changes inside a container live in a writable layer that dies with it
- Every container shares **the same kernel**

---

<!-- _class: labstep lab -->

# Stretch goals

**1 · Which namespaces does a container have?** Look at the namespace links of a container's PID 1 from Docker's side:

```bash
docker run -d --name web nginx:1.28-alpine
pid=$(docker inspect web --format '{{.State.Pid}}')
docker run --rm --pid=host alpine:3.22 ls -l /proc/$pid/ns
docker run --rm --pid=host alpine:3.22 ls -l /proc/1/ns       # compare with PID 1 outside
```

Which namespace IDs differ between the two?

---

<!-- _class: labstep lab -->

# Stretch goals (continued)

**2 · Opt out of a namespace.** What changes with each of these?

```bash
docker run --rm --network host alpine:3.22 ip addr
docker run --rm --uts host alpine:3.22 hostname
```

**3 · Limit processes.** Start a container with `--pids-limit 5` and run `sh -c 'for i in 1 2 3 4 5 6 7 8; do sleep 60 & done; wait'`. What happens?

Clean up with `docker rm -f web` when you're done.
