---
marp: true
theme: course
paginate: true
title: "Lab 5 · Keep the data"
footer: "Lab 5 · Keep the data · ~12 min"
---

<!-- _class: lead -->
<!-- _paginate: false -->
<!-- _footer: "" -->

# Lab 5 · Keep the data

### Which data survives – and how to serve files from the host

About 12 minutes · work in the **Ubuntu** terminal

---

<!-- _class: labstep lab -->

# Before you start

```bash
cd ~/course
docker rm -f db db2 site 2>/dev/null; docker volume rm pgdata pgdata-restored 2>/dev/null; true

# Waits until Postgres accepts connections (TCP, so not during its first-start init)
waitdb() { until docker exec "$1" pg_isready -q -h 127.0.0.1 -U postgres; do sleep 1; done; }
```

<div class="tip">

`waitdb` only exists in this terminal tab. Open a new tab? Paste the line again.

</div>

---

<!-- _class: labstep lab -->

# Step 1 · Postgres with a named volume

```bash
docker volume create pgdata
docker run -d --name db -e POSTGRES_PASSWORD=course \
  -v pgdata:/var/lib/postgresql/data postgres:17-alpine
waitdb db
docker exec db psql -U postgres -c "CREATE TABLE notes(t text);"
docker exec db psql -U postgres -c "INSERT INTO notes VALUES ('written by <your name>');"
```

Now "upgrade": throw the container away and start a new one on the same volume:

```bash
docker rm -f db
docker run -d --name db2 -e POSTGRES_PASSWORD=course \
  -v pgdata:/var/lib/postgresql/data postgres:17-alpine
waitdb db2
docker exec db2 psql -U postgres -c "SELECT * FROM notes;"
```

<p class="check">The new container <code>db2</code> returns your row</p>

---

<!-- _class: labstep lab -->

# Step 2 · Find the orphan

Run a Postgres container **without** `-v`, then remove it:

```bash
docker volume ls -q | sort > /tmp/before.txt
docker run -d --name tmpdb -e POSTGRES_PASSWORD=course postgres:17-alpine
waitdb tmpdb
docker rm -f tmpdb
docker volume ls -q | sort > /tmp/after.txt
comm -13 /tmp/before.txt /tmp/after.txt          # what's new?
```

**Think:** you never asked for a volume. Where did it come from?

```bash
docker image inspect postgres:17-alpine --format '{{json .Config.Volumes}}'
```

Remove the orphan (paste the name from `comm`), and note the better habit for next time:

```bash
docker volume rm <name-from-comm>
# next time: docker rm -f -v <container>   (removes its anonymous volumes too)
```

<p class="check">One new volume with a long random name appeared – declared by the image's <code>VOLUME</code></p>

---

<!-- _class: labstep lab -->

# Step 3 · Serve files from a bind mount

```bash
cd ~/course
docker run -d --name site -p 8090:80 \
  -v "$PWD/labs/files/part2/site:/usr/share/nginx/html:ro" nginx:1.28-alpine
curl -s localhost:8090 | grep Message
```

Open **http://localhost:8090** in your Windows browser.

Now edit the page **on the host** – change the `Message:` line – save, and refresh the browser:

```bash
code labs/files/part2/site/index.html               # or: nano
```

Try to change it from **inside** the container:

```bash
docker exec site sh -c 'echo hacked > /usr/share/nginx/html/index.html'
```

<p class="check">Host edits show up immediately · the write from inside fails: "Read-only file system"</p>

---

<!-- _class: labstep lab -->

# Step 4 · Back up and restore a volume

```bash
docker stop db2                                   # consistent copy: stop the database first
docker run --rm -v pgdata:/data:ro -v /tmp:/backup alpine:3.22 \
  tar czf /backup/pgdata.tgz -C /data .
ls -lh /tmp/pgdata.tgz

docker volume create pgdata-restored
docker run --rm -v pgdata-restored:/data -v /tmp:/backup alpine:3.22 \
  tar xzf /backup/pgdata.tgz -C /data

docker run -d --name db3 -e POSTGRES_PASSWORD=course \
  -v pgdata-restored:/var/lib/postgresql/data postgres:17-alpine
waitdb db3
docker exec db3 psql -U postgres -c "SELECT * FROM notes;"
```

<p class="check"><code>db3</code>, running on the restored copy, returns your row</p>

---

<!-- _class: labstep lab -->

# Clean up

```bash
docker rm -f db2 db3 site
docker volume rm pgdata pgdata-restored
rm -f /tmp/pgdata.tgz /tmp/before.txt /tmp/after.txt
cd ~/course && git checkout -- labs/files/part2/site/index.html   # undo your page edit
docker volume ls
```

### What you proved

- A **named volume** outlives any container that uses it
- Images can create **anonymous volumes** that are orphaned on `docker rm`
- A **bind mount** shows host files live; `:ro` stops the container changing them
- Volumes are backed up through a **helper container**

**Stretch:** run `docker run --rm --tmpfs /scratch alpine:3.22 sh -c 'echo hi > /scratch/f; df -h /scratch'`. What filesystem type is `/scratch`?
