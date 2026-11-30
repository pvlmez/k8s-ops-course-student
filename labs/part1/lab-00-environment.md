---
marp: true
theme: course
paginate: true
title: "Lab 0 · Environment check"
footer: "Lab 0 · Environment check · ~20 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 0 · Environment check

### Get a working environment before we start

About 20 minutes · each step is one page

---

<!-- _class: labstep lab -->

# What you will do

<div class="columns">
<div>

1. Open Ubuntu and check WSL2
2. Check Docker Desktop settings
3. Run your first container
4. Get the course files
5. Install arkade
6. Install the course tools
7. Open VS Code in Ubuntu
8. Pre-pull the course images
9. Run the validation script

</div>
<div>

**Already on the laptop**

- Windows 11
- WSL2 with Ubuntu
- Docker Desktop
- VS Code

**You need**

- internet access
- your Ubuntu password (for `sudo`)

</div>
</div>

---

<!-- _class: labstep lab -->

# Step 1 · Open Ubuntu and check WSL2

Start **Windows Terminal** and open an **Ubuntu** tab (the ⌄ arrow next to the tab bar).

```bash
# Which WSL version is each distro using? (runs the Windows wsl.exe from Linux)
wsl.exe -l -v

# The kernel you are running - it is the WSL2 kernel
uname -r

# How much memory and CPU does Linux see?
free -h
nproc
```

<p class="check">Ubuntu shows VERSION 2 and <code>uname -r</code> contains <code>microsoft-standard-WSL2</code></p>

<div class="tip">

You are now in a normal Ubuntu shell. Everything you type for the rest of the course goes here – not in PowerShell.

</div>

---

<!-- _class: labstep lab -->

# Step 2 · Check Docker Desktop settings

Open **Docker Desktop** → ⚙ **Settings** and check:

| Setting | Where | Should be |
|---|---|---|
| WSL 2 based engine | General | **on** |
| WSL integration | Resources → WSL integration | **on** for *Ubuntu* |
| Kubernetes | Kubernetes | **off** – we use kind instead |

Click **Apply & restart** if you changed anything.

<div class="note">

Docker Desktop can run its own single-node Kubernetes. We switch it off so there is only one cluster on your machine – the kind cluster you build in Part 2.

</div>

Docs: [Docker Desktop WSL 2 backend](https://docs.docker.com/desktop/features/wsl/)

---

<!-- _class: labstep lab -->

# Step 3 · Run your first container

Back in Ubuntu:

```bash
# Client AND server sections should both appear
docker version

# Run a tiny test container, then remove it (--rm)
docker run --rm hello-world
```

```text
Hello from Docker!
This message shows that your installation appears to be working correctly.
...
```

<p class="check">You see "Hello from Docker!"</p>

---

<!-- _class: labstep lab -->

# Step 3 · If it didn't work

| If you see | Try |
|---|---|
| `docker: command not found` | Step 2: WSL integration for Ubuntu, then reopen the terminal |
| `permission denied ... docker.sock` | Quit and restart Docker Desktop. Still failing? In PowerShell: `wsl --shutdown` |
| `Cannot connect to the Docker daemon` | Docker Desktop isn't running – start it and wait for "Engine running" |
| `toomanyrequests` / rate limit | Docker Hub limits anonymous pulls – tell the instructor |
| a long pause, then `timeout` | network or proxy – check `curl -I https://registry-1.docker.io` |

Still stuck after one try? Put your hand up – don't lose 10 minutes here.

---

<!-- _class: labstep lab -->

# Step 4 · Get the course files

Your instructor will give you the repository URL.

```bash
# Keep the files in your Linux home, NOT under /mnt/c
cd ~
git clone <COURSE_REPO_URL> course
cd ~/course
ls
```

```text
README.md  diagrams  labs  scripts  slides  versions.env ...
```

<p class="check"><code>ls</code> shows the folders above</p>

<div class="warn">

Why not `C:\Users\...`? Files under `/mnt/c` live on the Windows file system. Linux tools are much slower there, and file permissions don't behave like Linux. Always work in `~`.

</div>

---

<!-- _class: labstep lab -->

# Step 5 · Install arkade

**arkade** downloads the right binary for your system for 100+ cloud-native CLI tools.

```bash
curl -sLS https://get.arkade.dev | sudo sh
arkade version
```

```text
            _             _
  __ _ _ __| | ____ _  __| | ___
 ...
Version: 0.11.134
```

Try it:

```bash
arkade get --help | head -n 5     # what can it do?
arkade get -o list | wc -l        # how many tools does it know?
```

<p class="check"><code>arkade version</code> prints a version</p>

Docs: [github.com/alexellis/arkade](https://github.com/alexellis/arkade)

---

<!-- _class: labstep lab -->

# Step 6 · Install the course tools

The course pins every version in `versions.env`. One script installs them all:

```bash
cat versions.env | head -n 25      # see what we use
./scripts/install-tools.sh
```

The script runs `arkade get <tool>@<version>` for each tool, downloads **cloud-provider-kind** (the one tool arkade doesn't carry) from GitHub, and adds this to `~/.bashrc`:
`~/.arkade/bin` on your `PATH`, kubectl tab completion, and the alias **`k`** for `kubectl`.

**Open a new terminal tab** (or `source ~/.bashrc`), then:

```bash
kind version
kubectl version --client
helm version --short
k version --client           # the alias works too
```

<p class="check">All four print a version (kubectl will say it can't reach a server – that's fine for now)</p>

---

<!-- _class: labstep lab -->

# Step 7 · Open VS Code in Ubuntu

```bash
cd ~/course
code .
```

The first time, VS Code installs a small server inside Ubuntu (≈30 s). The bottom-left corner then shows **WSL: Ubuntu**.

Install the recommended extensions when VS Code offers them (or Extensions → search):

| Extension | Why |
|---|---|
| **WSL** | edit Linux files from Windows |
| **Marp for VS Code** | view the slides and labs as slides |
| **YAML** | validation and completion for Kubernetes files |

<p class="check">VS Code shows the course folder and "WSL: Ubuntu" bottom-left</p>

<div class="tip">

Open any file in `slides/` or `labs/` and click the preview icon (top right) to see it as slides.

</div>

---

<!-- _class: labstep lab -->

# Step 8 · Pre-pull the course images

Downloading images takes time. Do it once now so demos and labs start instantly.

```bash
./scripts/prepull-images.sh
```

```text
==> Pulling 9 images (the kind node image is ~500 MB - be patient)
  ✔ kindest/node:v1.37.0
  ✔ registry:3
  ✔ ghcr.io/stefanprodan/podinfo:6.17.0
  ...
```

While it runs, look around:

```bash
docker images          # images downloaded so far
docker system df       # how much disk Docker is using
```

<p class="check">Every line has a ✔</p>

---

<!-- _class: labstep lab -->

# Step 9 · Run the validation script

```bash
./scripts/validate-environment.sh
```

```text
==> Platform
  ✔ running inside WSL2 (6.6.x-microsoft-standard-WSL2)
==> Docker
  ✔ Docker Desktop engine reachable
  ✔ Docker has 8 GiB memory
  ...
READY: all 31 checks passed
```

<p class="check">The last line says <b>READY</b> (warnings are OK – read them)</p>

**Not ready?** Each ✘ line says what to do. Fix it, run the script again, and put your hand up if you are stuck.

---

<!-- _class: labstep lab -->

# Finished early?

```bash
# How much CPU and memory does the Docker engine have? Which storage driver?
docker info | grep -E 'CPUs|Total Memory|Storage Driver|Operating System'

# Compare two kernels
uname -r                              # the kernel Ubuntu runs on
docker run --rm alpine:3.22 uname -r  # the kernel an Alpine container runs on
```

Questions to think about – we answer both in Module 1:

- The Operating System line says *Docker Desktop*, not *Ubuntu*. Where do containers run?
- Alpine and Ubuntu are different distros – so why is the kernel version identical?
