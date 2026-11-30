#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Check that a laptop is ready for the course.
#
#   ./scripts/validate-environment.sh          quick checks (2 min) - Lab 0
#   ./scripts/validate-environment.sh --full   quick checks + every Docker lab
#                                              claim + a throw-away cluster that
#                                              runs every Kubernetes lab manifest
#                                              and networking path
#                                              (30-45 min) - instructor dry run
#   Options for --full:
#     --skip-lb    don't test LoadBalancer Services (cloud-provider-kind)
#     --keep       keep the test cluster afterwards for poking around
#
# Writes validation-report-<host>-<date>.txt in the course folder. After a
# dry run, send that file to the course maintainers.
# -----------------------------------------------------------------------------
set -uo pipefail
source "$(dirname "$0")/lib.sh"

MODE=quick; SKIP_LB=0; KEEP=0
for a in "$@"; do
  case "$a" in
    --full) MODE=full ;;
    --skip-lb) SKIP_LB=1 ;;
    --keep) KEEP=1 ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) die "unknown option: $a" ;;
  esac
done

REPORT="${COURSE_ROOT}/validation-report-$(hostname)-$(date +%Y%m%d-%H%M).txt"
N_PASS=0; N_WARN=0; N_FAIL=0
RESULTS=()
pass()  { ok "$*";   RESULTS+=("PASS  $*"); ((N_PASS++)); }
warnc() { warn "$*"; RESULTS+=("WARN  $*"); ((N_WARN++)); }
failc() { fail "$*"; RESULTS+=("FAIL  $*"); ((N_FAIL++)); }
note()  { RESULTS+=("INFO  $*"); }

have() { command -v "$1" >/dev/null 2>&1; }
# Windows-side curl (runs in the Windows network stack = what the browser sees)
have_win_curl() { have curl.exe; }
win_http_code() { curl.exe -s -m 8 -o NUL -w '%{http_code}' "$@" 2>/dev/null | tr -d '\r'; }
wsl_http_code() { curl -s -m 8 -o /dev/null -w '%{http_code}' "$@" 2>/dev/null; }

# ============================================================================
# Quick checks
# ============================================================================

info "Platform"
if is_wsl; then
  if grep -qi "wsl2" /proc/sys/kernel/osrelease; then pass "running inside WSL2 ($(uname -r))"
  else warnc "WSL detected but kernel string has no 'WSL2' ($(uname -r)) - check 'wsl -l -v' shows VERSION 2"; fi
else
  warnc "not running in WSL - the course is written for Windows + WSL2 (fine for authors on Linux)"
fi
if [[ -r /etc/os-release ]]; then . /etc/os-release; note "distro: ${PRETTY_NAME:-unknown}"; pass "distro ${PRETTY_NAME:-unknown}"; fi
case "${COURSE_ROOT}" in
  /mnt/*) warnc "course files are on the Windows drive (${COURSE_ROOT}) - clone into your Linux home (~/course) for speed and correct permissions" ;;
  *) pass "course files in the Linux filesystem (${COURSE_ROOT})" ;;
esac
if have_win_curl; then pass "Windows interop available (curl.exe) - can test what a Windows browser sees"
else warnc "curl.exe not reachable from WSL - Windows-side checks will be skipped"; fi
if have powershell.exe; then
  winver=$(powershell.exe -NoProfile -Command '[System.Environment]::OSVersion.Version.ToString()' 2>/dev/null | tr -d '\r')
  note "windows version: ${winver:-unknown}"
fi
if have wsl.exe; then note "wsl: $(wsl.exe --version 2>/dev/null | tr -d '\0\r' | head -n 1)"; fi

info "Docker"
if ! have docker; then
  failc "docker CLI not found - enable WSL integration for this distro in Docker Desktop > Settings > Resources > WSL integration"
elif ! docker info >/dev/null 2>&1; then
  failc "docker CLI found but the engine is not reachable - is Docker Desktop running? (try: wsl --shutdown, then restart Docker Desktop)"
else
  os=$(docker info --format '{{.OperatingSystem}}' 2>/dev/null)
  ver=$(docker version --format '{{.Server.Platform.Name}} / engine {{.Server.Version}}' 2>/dev/null)
  note "docker: ${ver} (${os})"
  if [[ "$os" == *"Docker Desktop"* ]]; then pass "Docker Desktop engine reachable (${ver})"
  else warnc "docker engine is '${os}', not Docker Desktop - labs may differ"; fi

  mem_b=$(docker info --format '{{.MemTotal}}' 2>/dev/null); mem_g=$(( mem_b / 1024 / 1024 / 1024 ))
  cpus=$(docker info --format '{{.NCPU}}' 2>/dev/null)
  note "docker VM: ${cpus} CPUs, ${mem_g} GiB"
  if (( mem_b >= 7500000000 )); then pass "Docker has ${mem_g} GiB memory"
  elif (( mem_b >= 5500000000 )); then warnc "Docker has only ${mem_g} GiB - Part 4 monitoring lab needs ~8 GiB (raise memory in %USERPROFILE%\\.wslconfig)"
  else failc "Docker has only ${mem_g} GiB - at least 8 GiB needed (set memory=8GB in %USERPROFILE%\\.wslconfig, then wsl --shutdown)"; fi
  if (( cpus >= 4 )); then pass "Docker has ${cpus} CPUs"; else warnc "Docker has ${cpus} CPUs - 4 recommended"; fi

  if docker ps --format '{{.Names}}' | grep -E '^(desktop-control-plane|desktop-worker|k8s_)' >/dev/null; then
    warnc "Docker Desktop's built-in Kubernetes appears to be running - disable it (Settings > Kubernetes) to avoid confusion"
  else pass "Docker Desktop's built-in Kubernetes is not running"; fi

  if out=$(docker run --rm hello-world 2>&1) && grep -q "Hello from Docker" <<<"$out"; then pass "can pull and run images (hello-world)"
  else failc "cannot run hello-world: $(tail -n 1 <<<"$out")"; fi

  missing=()
  for img in "${KIND_NODE_IMAGE}" "${PODINFO_IMAGE}:${PODINFO_VERSION}" "${REDIS_IMAGE}" "${NGINX_IMAGE}" "${ALPINE_IMAGE}" "${BUSYBOX_IMAGE}" "${POSTGRES_IMAGE}" "${REGISTRY_IMAGE}" "${PYTHON_GOOD_IMAGE}" "${PYTHON_BAD_IMAGE}"; do
    docker image inspect "$img" >/dev/null 2>&1 || missing+=("${img%@*}")
  done
  if ((${#missing[@]} == 0)); then pass "all course images pre-pulled"
  else warnc "${#missing[@]} course image(s) not pulled yet - run ./scripts/prepull-images.sh"; fi

  # Effective "docker stop" grace period. Modules 2 and 4 teach "SIGTERM, then
  # SIGKILL after 10 s". The engine's default can be changed (daemon setting
  # default-stop-timeout), so measure it: busybox sleep as PID 1 ignores SIGTERM.
  STOP_GRACE=""
  if docker run -d --name stop-probe --label course=k8s-ops "${BUSYBOX_IMAGE}" sleep 600 >/dev/null 2>&1; then
    sleep 1
    t0=$(date +%s%N); docker stop stop-probe >/dev/null 2>&1; t1=$(date +%s%N)
    STOP_GRACE=$(( (t1 - t0 + 500000000) / 1000000000 ))
    code=$(docker inspect stop-probe --format '{{.State.ExitCode}}' 2>/dev/null)
    docker rm -f stop-probe >/dev/null 2>&1
    note "docker stop grace period measured: ${STOP_GRACE}s (exit ${code})"
    want=${DOCKER_STOP_GRACE:-10}
    if (( STOP_GRACE >= want - 1 && STOP_GRACE <= want + 1 )); then pass "docker stop grace period is ${STOP_GRACE}s (versions.env and the slides say ${want}s)"
    else warnc "docker stop grace period is ~${STOP_GRACE}s but versions.env and the slides say ${want}s - update DOCKER_STOP_GRACE, Module 2 and Labs 2/4"; fi
  fi

  # Module 2 demo: podinfo drains for ~3 s and exits 0 when given a 10 s grace period
  if docker image inspect "${PODINFO_IMAGE}:${PODINFO_VERSION}" >/dev/null 2>&1 \
     && docker run -d --name stop-podinfo --label course=k8s-ops "${PODINFO_IMAGE}:${PODINFO_VERSION}" >/dev/null 2>&1; then
    sleep 2
    t0=$(date +%s%N); docker stop -t 10 stop-podinfo >/dev/null 2>&1; t1=$(date +%s%N)
    pt=$(( (t1 - t0 + 500000000) / 1000000000 )); pc=$(docker inspect stop-podinfo --format '{{.State.ExitCode}}' 2>/dev/null)
    docker rm -f stop-podinfo >/dev/null 2>&1
    [[ "$pc" == 0 ]] && pass "podinfo stops cleanly with 'docker stop -t 10': ${pt}s, exit 0 (Module 2 demo)" \
      || warnc "podinfo with 'docker stop -t 10' took ${pt}s and exited ${pc} - Module 2 expects ~3 s / exit 0"
  fi

  # Host ports the course cluster and registry will publish
  course_running=0; kind get clusters 2>/dev/null | grep -x "${CLUSTER_NAME}" >/dev/null && course_running=1
  if (( course_running )); then pass "course cluster exists - ports 80/443/30000-30002 are in use by it (expected)"
  else
    busy=()
    for p in 80 443 30000 30001 30002; do
      if ! docker run --rm -d --name "port-check-$p" --label course=k8s-ops -p "$p:$p" "${BUSYBOX_IMAGE}" sleep 2 >/dev/null 2>&1; then busy+=("$p"); fi
    done
    if ((${#busy[@]} == 0)); then pass "host ports 80, 443, 30000-30002 are free"
    else failc "host port(s) ${busy[*]} already in use on Windows - stop the program using them (often IIS, Skype, another web server) or tell the instructor"; fi
  fi
  if registry_running; then pass "local registry running on localhost:${REGISTRY_PORT}"
  elif docker run --rm -d --name port-check-reg --label course=k8s-ops -p "127.0.0.1:${REGISTRY_PORT}:${REGISTRY_PORT}" "${BUSYBOX_IMAGE}" sleep 2 >/dev/null 2>&1; then
    pass "registry port ${REGISTRY_PORT} is free"
  else failc "port ${REGISTRY_PORT} is in use - the local registry will not start"; fi
fi

info "Disk"
free_g=$(df -BG --output=avail "${HOME}" | tail -n 1 | tr -dc '0-9')
if (( free_g >= 20 )); then pass "${free_g} GiB free in WSL home"; else warnc "only ${free_g} GiB free in WSL home - 20 GiB recommended"; fi

info "Tools (pinned in versions.env)"
check_tool() { # name expected actual
  local name="$1" want="$2" got="$3"
  if [[ -z "$got" ]]; then failc "$name not installed - run ./scripts/install-tools.sh"
  elif [[ "$got" == *"${want#v}"* ]]; then pass "$name $got"
  else warnc "$name is '$got', course expects ${want} (run ./scripts/install-tools.sh)"; fi
}
ver_of() { have "$1" || return 0; shift; "$@" 2>/dev/null | head -n 1; }
have arkade && pass "arkade $(arkade version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)" || failc "arkade not installed: curl -sLS https://get.arkade.dev | sudo sh"
check_tool kind        "$KIND_VERSION"        "$(ver_of kind kind version -q)"
check_tool kubectl     "$KUBECTL_VERSION"     "$(ver_of kubectl sh -c "kubectl version --client -o json | jq -r .clientVersion.gitVersion" )"
check_tool helm        "$HELM_VERSION"        "$(ver_of helm helm version --template '{{.Version}}')"
check_tool k9s         "$K9S_VERSION"         "$(ver_of k9s sh -c "k9s version -s | awk '/Version/ {print \$2}'")"
check_tool stern       "$STERN_VERSION"       "$(ver_of stern sh -c "stern --version | awk '/version/ {print \$2}'")"
# kubectx/kubens have no reliable --version flag; check they exist and run
for t in kubectx kubens; do
  if have "$t" && "$t" --help >/dev/null 2>&1; then pass "$t installed"; else failc "$t not installed - run ./scripts/install-tools.sh"; fi
done
check_tool jq          "$JQ_VERSION"          "$(ver_of jq jq --version)"
check_tool yq          "$YQ_VERSION"          "$(ver_of yq yq --version)"
check_tool dive        "$DIVE_VERSION"        "$(ver_of dive dive --version)"
check_tool trivy       "$TRIVY_VERSION"       "$(ver_of trivy sh -c "trivy --version | head -n 1")"
check_tool hadolint    "$HADOLINT_VERSION"    "$(ver_of hadolint hadolint --version)"
check_tool kubeconform "$KUBECONFORM_VERSION" "$(ver_of kubeconform kubeconform -v)"
check_tool cloud-provider-kind "$CLOUD_PROVIDER_KIND_VERSION" "$(ver_of cloud-provider-kind cloud-provider-kind version)"
info "Part 1 tools work"
# NB: capture output first, then search it. hadolint and dive deliberately exit
# non-zero when they FIND problems, so "tool | grep -q" fails under pipefail.
first_err() { grep -m1 -iE 'error|fail|cannot|unable|denied' <<<"$1" | cut -c1-160; }
SAMPLE="${COURSE_ROOT}/labs/files/part1/sample-app"
if have hadolint; then
  out=$(hadolint --no-color "${SAMPLE}/Dockerfile.bad" 2>&1)
  n=$(grep -cE 'DL[0-9]{4}' <<<"$out")
  if (( n > 0 )); then pass "hadolint lints Dockerfile.bad: ${n} findings (Module 4)"
  else failc "hadolint produced no findings for Dockerfile.bad: $(head -n1 <<<"$out" | cut -c1-160)"; fi
fi
PODINFO_REF="${PODINFO_IMAGE}:${PODINFO_VERSION}"
if have dive && docker image inspect "$PODINFO_REF" >/dev/null 2>&1; then
  out=$(CI=true timeout 180 dive "$PODINFO_REF" 2>&1)
  if grep -qi 'efficiency' <<<"$out"; then pass "dive reads images from Docker (Module 3)"
  else
    note "dive (docker source) said: $(first_err "$out")"
    tmp_tar=$(mktemp --suffix=.tar)
    out2=""
    docker save "$PODINFO_REF" -o "$tmp_tar" 2>/dev/null && out2=$(CI=true timeout 180 dive --source docker-archive "$tmp_tar" 2>&1)
    if grep -qi 'efficiency' <<<"$out2"; then
      warnc "dive can't read images straight from Docker here - the 'docker save' + '--source docker-archive' fallback in Lab 3 works"
    else
      note "dive (archive source) said: $(first_err "$out2")"
      failc "dive cannot analyse images (Module 3) - see the INFO lines above"
    fi
    rm -f "$tmp_tar"
  fi
fi

if kubectl config get-contexts -o name 2>/dev/null | grep -x docker-desktop >/dev/null; then
  warnc "kubeconfig has a 'docker-desktop' context - harmless, but make sure you use kind-${CLUSTER_NAME} in labs"
fi

# ============================================================================
# Full checks - throw-away cluster
# ============================================================================
if [[ "$MODE" == "full" ]]; then
  VC=course-validate; CTX="kind-${VC}"
  K() { kubectl --context "$CTX" "$@"; }
  PREV_CTX=$(kubectl config current-context 2>/dev/null || true)
  WORK=$(mktemp -d)
  CPK_PID=""

  # Stop a background process without ever blocking: SIGTERM, wait up to 10 s, SIGKILL
  stop_pid() {
    local pid="$1"; [[ -z "$pid" ]] && return 0
    kill "$pid" 2>/dev/null
    for _ in $(seq 1 10); do ps -p "$pid" >/dev/null 2>&1 || return 0; sleep 1; done
    kill -9 "$pid" 2>/dev/null
    return 0
  }

  cleanup() {
    stop_pid "$CPK_PID"
    docker ps -aq --filter "label=io.x-k8s.cloud-provider-kind.cluster=${VC}" | xargs -r docker rm -f >/dev/null 2>&1
    if (( KEEP == 0 )); then kind delete cluster --name "$VC" >/dev/null 2>&1; fi
    [[ -n "$PREV_CTX" ]] && kubectl config use-context "$PREV_CTX" >/dev/null 2>&1
    rm -rf "$WORK"
  }
  trap cleanup EXIT
  # Ctrl+C stops the whole script (and runs cleanup), not just the current command
  trap 'echo; warn "interrupted - cleaning up (deleting the test cluster)"; exit 130' INT TERM

  info "Module 4: build and check the sample images"
  build_ok=1
  for v in bad good; do
    if out=$(docker build -q -f "${SAMPLE}/Dockerfile.${v}" -t "validate-sample:${v}" "${SAMPLE}" 2>&1); then pass "docker build Dockerfile.${v}"
    else failc "docker build Dockerfile.${v} failed: $(tail -n 2 <<<"$out" | tr '\n' ' ')"; build_ok=0; fi
  done
  if (( build_ok )); then
    sz() { docker image inspect "$1" --format '{{.Size}}' 2>/dev/null; }
    note "sample image sizes: bad $(( $(sz validate-sample:bad) / 1000000 )) MB, good $(( $(sz validate-sample:good) / 1000000 )) MB"
    [[ "$(docker run --rm validate-sample:good id -u)" == 10001 ]] && pass "sample:good runs as uid 10001" || failc "sample:good does not run as uid 10001"
    [[ "$(docker run --rm validate-sample:bad id -u)" == 0 ]] && pass "sample:bad runs as root (as the lesson expects)" || failc "sample:bad is not root"
    grep -q API_KEY <<<"$(docker history --no-trunc validate-sample:bad 2>/dev/null)" && pass "ENV secret visible in sample:bad history" || failc "ENV secret not found in history"
    leak="$WORK/leak"; mkdir -p "$leak"; found=0
    docker save validate-sample:bad | tar -x -C "$leak" 2>/dev/null
    for f in "$leak"/blobs/sha256/*; do grep -q DB_PASSWORD <<<"$(tar -xOf "$f" app/secrets.env 2>/dev/null)" && found=1; done
    (( found )) && pass "'deleted' secrets.env recovered from a layer (Lab 4 step 3 works)" || failc "Lab 4 layer search did not find secrets.env"
    rm -rf "$leak"
    for v in bad good; do
      docker run -d --name "validate-${v}" "validate-sample:${v}" >/dev/null 2>&1; sleep 2
      note "sample:${v} processes: $(docker top "validate-${v}" -o pid,comm 2>/dev/null | tail -n +2 | awk '{print $2}' | paste -sd' ')"
      t0=$(date +%s%N); docker stop "validate-${v}" >/dev/null 2>&1; t=$(( ($(date +%s%N) - t0 + 500000000) / 1000000000 ))
      code=$(docker inspect "validate-${v}" --format '{{.State.ExitCode}}' 2>/dev/null); docker rm "validate-${v}" >/dev/null 2>&1
      note "sample:${v} stopped in ${t}s with exit code ${code}"
      if [[ "$v" == bad ]]; then
        g=${STOP_GRACE:-10}
        if [[ "$code" == 137 ]] && (( t >= g - 1 )); then pass "sample:bad: SIGTERM ignored, killed after the ${t}s grace period, exit 137 (as Module 4 teaches)"
        elif [[ "$code" == 137 ]]; then warnc "sample:bad: exit 137 but after ${t}s - shorter than the ${g}s grace period measured above"
        else warnc "sample:bad: stopped in ${t}s with exit ${code} - Module 4 expects SIGKILL (137); the shell may be passing SIGTERM on"; fi
      else
        (( t <= 3 )) && [[ "$code" == 0 ]] && pass "sample:good: docker stop took ${t}s, exit 0 (as Module 4 teaches)" \
          || warnc "sample:good: docker stop took ${t}s, exit ${code} - Module 4 says <1 s / 0; check the slides"
      fi
    done
    if have trivy; then
      if trivy image --quiet --severity CRITICAL validate-sample:good >/dev/null 2>&1; then pass "trivy scans a local image (Module 4)"
      else failc "trivy could not scan validate-sample:good"; fi
    fi
  fi
  docker image rm validate-sample:bad validate-sample:good >/dev/null 2>&1

  # ==========================================================================
  # Part 2 (Docker) - every claim the slides and the Lab 8 answer key make
  # ==========================================================================
  info "Part 2: volumes, networks, Compose, troubleshooting tickets"
  docker rm -f v-db v-redis v-podinfo v-podinfo2 >/dev/null 2>&1; docker network rm v-net >/dev/null 2>&1

  # Module 5: postgres declares a VOLUME -> anonymous volume; waitdb over TCP works
  waitdb() { local i; for i in $(seq 1 60); do docker exec "$1" pg_isready -q -h 127.0.0.1 -U postgres 2>/dev/null && return 0; sleep 1; done; return 1; }
  if docker run -d --name v-db -e POSTGRES_PASSWORD=course "${POSTGRES_IMAGE}" >/dev/null 2>&1 && waitdb v-db; then
    if docker exec v-db psql -U postgres -qc "CREATE TABLE t(x int); INSERT INTO t VALUES (1);" >/dev/null 2>&1; then pass "Postgres ready via waitdb (TCP pg_isready) and writable (Module 5)"
    else failc "Postgres became 'ready' but psql failed - waitdb is not a safe wait"; fi
    mtype=$(docker inspect v-db --format '{{range .Mounts}}{{.Type}}:{{.Name}} {{end}}')
    [[ "$mtype" == volume:* && ${#mtype} -gt 60 ]] && pass "postgres without -v gets an anonymous volume (Module 5 demo)" || failc "expected an anonymous volume, got: ${mtype}"
  else failc "Postgres did not become ready within 60 s"; fi
  docker rm -f -v v-db >/dev/null 2>&1

  # Module 6: name resolution on default bridge vs user-defined network; podinfo + Redis
  docker run -d --name v-x "${ALPINE_IMAGE}" sleep 60 >/dev/null 2>&1
  if docker run --rm "${ALPINE_IMAGE}" ping -c 1 -W 2 v-x >/dev/null 2>&1; then warnc "a container name resolved on the default bridge - Module 6 says it can't"
  else pass "container names don't resolve on the default bridge (Module 6 demo)"; fi
  docker rm -f v-x >/dev/null 2>&1
  docker network create v-net >/dev/null 2>&1
  docker run -d --name v-redis --network v-net "${REDIS_IMAGE}" >/dev/null 2>&1
  docker run -d --name v-podinfo --network v-net -p 18090:9898 -e PODINFO_CACHE_SERVER=tcp://v-redis:6379 "${PODINFO_IMAGE}:${PODINFO_VERSION}" >/dev/null 2>&1
  docker run -d --name v-podinfo2 -p 18091:9898 -e PODINFO_CACHE_SERVER=tcp://v-redis:6379 "${PODINFO_IMAGE}:${PODINFO_VERSION}" >/dev/null 2>&1
  sleep 3
  c1=$(curl -s -o /dev/null -w '%{http_code}' -X POST -d hello localhost:18090/cache/k1)
  v1=$(curl -s localhost:18090/cache/k1)
  [[ "$c1" == 202 && "$v1" == hello ]] && pass "podinfo stores and reads via Redis by name on a user-defined network (Module 6)" || failc "podinfo+Redis on v-net: POST ${c1}, GET '${v1}'"
  # podinfo reports errors in a JSON body with HTTP status 200 - check the body, not the status
  b2=$(curl -s -X POST -d x localhost:18091/cache/k2)
  grep -q 'cache set failed' <<<"$b2" && pass "podinfo on the wrong network: 'cache set failed' in the body (Lab 6 step 4)" || failc "podinfo on default bridge: expected 'cache set failed', got: $(tr -d '\n' <<<"$b2" | cut -c1-80)"
  docker network connect v-net v-podinfo2 >/dev/null 2>&1; sleep 2
  c3=$(curl -s -o /dev/null -w '%{http_code}' -X POST -d x localhost:18091/cache/k2)
  [[ "$c3" == 202 ]] && pass "'docker network connect' fixes it without a restart (Lab 6 step 5)" || failc "after network connect: expected 202, got ${c3}"
  docker rm -f v-redis v-podinfo v-podinfo2 >/dev/null 2>&1; docker network rm v-net >/dev/null 2>&1

  # Module 7: the Compose stack
  CF="${COURSE_ROOT}/labs/files/part2/compose/compose.yaml"
  if docker compose version >/dev/null 2>&1; then
    export COMPOSE_PROJECT_NAME=validate-stack
    if out=$(docker compose -f "$CF" -p validate-stack up -d --wait 2>&1); then
      cc=$(curl -s -o /dev/null -w '%{http_code}' -X POST -d persisted localhost:8080/cache/k)
      docker compose -f "$CF" -p validate-stack down >/dev/null 2>&1
      docker compose -f "$CF" -p validate-stack up -d --wait >/dev/null 2>&1
      cv=$(docker compose -f "$CF" -p validate-stack exec -T redis redis-cli GET k 2>/dev/null | tr -d '\r')
      [[ "$cc" == 202 && "$cv" == persisted ]] && pass "Compose stack: healthy start, data survives down/up (Module 7)" || failc "Compose stack: POST ${cc}, after down/up GET '${cv}'"
    else failc "docker compose up failed: $(tail -n 2 <<<"$out" | tr '\n' ' ')"; fi
    docker compose -f "$CF" -p validate-stack down -v >/dev/null 2>&1
    unset COMPOSE_PROJECT_NAME
  else failc "docker compose not available"; fi

  # Module 8: every Lab 8 ticket produces the state the answer key describes
  SC="${COURSE_ROOT}/labs/files/part2/troubleshooting/scenario.sh"
  "$SC" reset >/dev/null 2>&1
  for n in 2 3 4 5 6 7 8; do "$SC" start "$n" >/dev/null 2>&1; done
  out1=$(docker run -d --name ts-one --label lab=8 "${PODINFO_IMAGE}:6.71.0" 2>&1); r1=$?
  # ticket 2's fix: provide the file -> the container keeps running
  tf=$(mktemp); echo "setting=1" >"$tf"
  docker run -d --name ts-two-fixed --label lab=8 -v "$tf:/etc/app/app.conf:ro" "${ALPINE_IMAGE}" \
    sh -c 'cat /etc/app/app.conf || exit 1; echo "config loaded"; exec sleep 86400' >/dev/null 2>&1
  sleep 35
  st() { docker inspect "$1" --format "$2" 2>/dev/null; }
  [[ "$(st ts-two-fixed '{{.State.Status}}')" == running ]] && pass "ticket 2 fix: with the config file mounted it keeps running" || failc "ticket 2 fix: ts-two-fixed is $(st ts-two-fixed '{{.State.Status}}')"
  docker rm -f ts-two-fixed >/dev/null 2>&1; rm -f "$tf"
  (( r1 == 125 )) && pass "ticket 1: missing tag -> docker run exit 125" || failc "ticket 1: expected exit 125, got ${r1}: $(tail -n1 <<<"$out1")"
  [[ "$(st ts-two '{{.State.ExitCode}}')" == 1 ]] && (( $(st ts-two '{{.RestartCount}}') >= 3 )) && pass "ticket 2: exit 1 and restarting (RestartCount $(st ts-two '{{.RestartCount}}'))" || failc "ticket 2: exit $(st ts-two '{{.State.ExitCode}}'), restarts $(st ts-two '{{.RestartCount}}')"
  [[ "$(st ts-three '{{.State.Status}}')" == created && "$(st ts-three '{{.State.ExitCode}}')" == 127 ]] && pass "ticket 3: Created, exit 127, never ran" || failc "ticket 3: status $(st ts-three '{{.State.Status}}'), exit $(st ts-three '{{.State.ExitCode}}')"
  [[ "$(st ts-four '{{.State.OOMKilled}}')" == true ]] && pass "ticket 4: OOMKilled=true, exit $(st ts-four '{{.State.ExitCode}}'), RestartCount $(st ts-four '{{.RestartCount}}')" || failc "ticket 4: OOMKilled=$(st ts-four '{{.State.OOMKilled}}') exit $(st ts-four '{{.State.ExitCode}}')"
  b5=$(curl -s -X POST -d test localhost:8086/cache/k)
  grep -q 'cache set failed' <<<"$b5" && pass "ticket 5: cache write fails ('cache set failed' in the body)" || failc "ticket 5: expected 'cache set failed', got: $(tr -d '\n' <<<"$b5" | cut -c1-80)"
  grep -qi 'password' <<<"$(docker logs ts-six 2>&1)" && [[ "$(st ts-six '{{.State.ExitCode}}')" == 1 ]] && pass "ticket 6: Postgres exits 1 and logs the missing password" || failc "ticket 6: exit $(st ts-six '{{.State.ExitCode}}')"
  out7=$(docker run -d --name ts-seven-b --label lab=8 -p 8087:9898 "${PODINFO_IMAGE}:${PODINFO_VERSION}" 2>&1)
  grep -qi 'allocated\|already in use\|bind' <<<"$out7" && pass "ticket 7: second container on 8087 -> port already allocated" || failc "ticket 7: unexpected: $(tail -n1 <<<"$out7")"
  [[ "$(st ts-eight '{{.State.Health.Status}}')" == unhealthy ]] && pass "ticket 8: unhealthy while the process runs" || failc "ticket 8: health $(st ts-eight '{{.State.Health.Status}}')"
  "$SC" reset >/dev/null 2>&1; docker rm -f ts-one ts-seven-b >/dev/null 2>&1

  info "Throw-away cluster '${VC}'"
  t0=$(date +%s)
  kind delete cluster --name "$VC" >/dev/null 2>&1
  if out=$(kind create cluster --name "$VC" --config "${COURSE_ROOT}/labs/files/kind/validate-cluster.yaml" --image "${KIND_NODE_IMAGE}" --wait 240s 2>&1); then
    pass "kind cluster created in $(( $(date +%s) - t0 ))s"
  else
    failc "kind create cluster failed: $(tail -n 2 <<<"$out" | tr '\n' ' ')"
    MODE=failed
  fi
fi

if [[ "$MODE" == "full" ]]; then
  # kind --wait only waits for the control plane; workers can take a little longer
  K wait --for=condition=Ready nodes --all --timeout=180s >/dev/null 2>&1
  ready=$(K get nodes --no-headers 2>/dev/null | grep -c ' Ready')
  (( ready == 3 )) && pass "3 nodes Ready" || failc "only ${ready}/3 nodes Ready after 3 minutes"

  # --- DNS -------------------------------------------------------------------
  if K run dns-test --image="${BUSYBOX_IMAGE}" --restart=Never --rm -i --quiet --command -- nslookup kubernetes.default.svc.cluster.local >/dev/null 2>&1; then
    pass "cluster DNS resolves kubernetes.default"
  else failc "cluster DNS lookup failed"; fi

  # --- Local registry ----------------------------------------------------------
  start_registry >/dev/null
  connect_registry_to_cluster "$VC" >/dev/null
  docker tag "${BUSYBOX_IMAGE}" "localhost:${REGISTRY_PORT}/validate/busybox:1" >/dev/null
  if docker push --quiet "localhost:${REGISTRY_PORT}/validate/busybox:1" >/dev/null 2>&1 \
     && K run reg-test --image="localhost:${REGISTRY_PORT}/validate/busybox:1" --restart=Never --rm -i --quiet --command -- true >/dev/null 2>&1; then
    pass "push to localhost:${REGISTRY_PORT} and pull from inside the cluster"
  else failc "local registry push/pull failed"; fi

  # --- App + NodePort ----------------------------------------------------------
  K create namespace validate >/dev/null
  K -n validate apply -f - >/dev/null <<EOF
apiVersion: apps/v1
kind: Deployment
metadata: { name: podinfo }
spec:
  replicas: 2
  selector: { matchLabels: { app: podinfo } }
  template:
    metadata: { labels: { app: podinfo } }
    spec:
      containers:
        - name: podinfo
          image: ${PODINFO_IMAGE}:${PODINFO_VERSION}
          ports: [ { containerPort: 9898 } ]
          readinessProbe: { httpGet: { path: /readyz, port: 9898 } }
---
apiVersion: v1
kind: Service
metadata: { name: podinfo }
spec:
  type: NodePort
  selector: { app: podinfo }
  ports: [ { port: 9898, targetPort: 9898, nodePort: 30000 } ]
EOF
  if K -n validate rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1; then pass "podinfo Deployment rolled out"
  else failc "podinfo Deployment did not become ready"; fi

  sleep 2
  c=$(wsl_http_code http://localhost:18000/)
  [[ "$c" == 200 ]] && pass "NodePort via localhost from WSL (HTTP $c)" || failc "NodePort via localhost from WSL failed (HTTP ${c:-none})"
  if have_win_curl; then
    c=$(win_http_code http://localhost:18000/)
    [[ "$c" == 200 ]] && pass "NodePort via localhost from WINDOWS (HTTP $c)" || failc "NodePort via localhost from Windows failed (HTTP ${c:-none})"
  fi

  # --- Storage -------------------------------------------------------------
  K -n validate apply -f - >/dev/null <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: data }
spec: { accessModes: [ReadWriteOnce], resources: { requests: { storage: 64Mi } } }
---
apiVersion: v1
kind: Pod
metadata: { name: writer }
spec:
  restartPolicy: Never
  containers:
    - name: w
      image: ${BUSYBOX_IMAGE}
      command: [sh, -c, "echo ok > /data/f && cat /data/f"]
      volumeMounts: [ { name: d, mountPath: /data } ]
  volumes: [ { name: d, persistentVolumeClaim: { claimName: data } } ]
EOF
  if K -n validate wait --for=jsonpath='{.status.phase}'=Succeeded pod/writer --timeout=120s >/dev/null 2>&1; then
    pass "PersistentVolumeClaim bound and writable (local-path storage)"
  else failc "PVC test failed ($(K -n validate get pvc data --no-headers 2>/dev/null | awk '{print $2}'))"; fi

  # --- NetworkPolicy -------------------------------------------------------
  probe() { K -n validate run "np-$1" --image="${BUSYBOX_IMAGE}" --restart=Never --rm -i --quiet --command -- wget -q -O- -T 4 http://podinfo:9898/healthz >/dev/null 2>&1; }
  if probe before; then
    K -n validate apply -f - >/dev/null <<EOF
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: deny-all-ingress }
spec: { podSelector: {}, policyTypes: [Ingress] }
EOF
    sleep 3
    if probe after; then failc "NetworkPolicy NOT enforced (traffic still allowed after deny-all)"
    else pass "NetworkPolicy enforced (deny-all blocks traffic)"; fi
    K -n validate delete networkpolicy deny-all-ingress >/dev/null
  else failc "Pod-to-Service traffic failed before any policy was applied"; fi

  # --- Part 3: every lab manifest, and the behaviour each lab teaches --------
  info "Part 3 lab manifests (this takes a few minutes)"
  D3="${COURSE_ROOT}/labs/files/part3"
  for n in 11 12 13 14 15 16; do K create namespace "lab$n" >/dev/null 2>&1; done
  # jp NS "RESOURCE [flags]" JSONPATH - a jsonpath query, empty on error (2nd arg is split on purpose)
  # shellcheck disable=SC2086
  jp() { K -n "$1" get $2 -o "jsonpath=$3" 2>/dev/null; }
  # until_true SECONDS FUNCTION [ARGS] - call a check function every 3 s until it succeeds
  # (a function, not an expression: arguments would be expanded only once)
  until_true() { local t=$1; shift; local end=$(( $(date +%s) + t )); until "$@"; do (( $(date +%s) > end )) && return 1; sleep 3; done; }
  num() { local v; v=$("$@"); echo "${v:-0}"; }

  # start the slow tickets first, so restarts and back-offs build up meanwhile
  K -n lab11 run typo --image="${PODINFO_IMAGE}:6.71.0" >/dev/null 2>&1
  K -n lab11 run crash --image="${BUSYBOX_IMAGE}" -- sh -c 'echo "starting..."; sleep 3; echo "fatal: no config" >&2; exit 1' >/dev/null 2>&1
  K -n lab15 apply -f "$D3/lab15-health/bad-liveness.yaml" -f "$D3/lab15-health/oom.yaml" -f "$D3/lab15-health/too-big.yaml" >/dev/null 2>&1

  # Lab 11 - Pods
  K -n lab11 apply -f "$D3/lab11-pods/pod.yaml" -f "$D3/lab11-pods/pod-phases.yaml" -f "$D3/lab11-pods/pod-init-sidecar.yaml" >/dev/null 2>&1
  if K -n lab11 wait --for=condition=Ready pod/podinfo pod/podinfo-plus --timeout=180s >/dev/null 2>&1; then
    rd=$(K -n lab11 get pod podinfo-plus --no-headers 2>/dev/null | awk '{print $2}')
    cf=$(K -n lab11 exec podinfo-plus -c podinfo -- curl -s localhost:9898/configs 2>/dev/null)
    hb_ok() { grep -q OK <<<"$(K -n lab11 logs podinfo-plus -c heartbeat 2>/dev/null)"; }
    until_true 30 hb_ok; hb=$?
    [[ "$rd" == 2/2 ]] && grep -q 'greeting.txt' <<<"$cf" && (( hb == 0 )) \
      && pass "Lab 11: init container wrote /config, sidecar reaches podinfo on localhost, READY 2/2" \
      || failc "Lab 11 init/sidecar Pod: READY '${rd}', configs '$(tr -d '\n' <<<"$cf" | cut -c1-60)', heartbeat ok=$((hb==0))"
  else failc "Lab 11: podinfo / podinfo-plus not Ready: $(K -n lab11 get pods --no-headers 2>/dev/null | tr '\n' ';')"; fi
  done_ok() { [[ "$(jp lab11 pod/done '{.status.phase}')" == Succeeded && "$(jp lab11 pod/broken '{.status.phase}')" == Failed ]]; }
  until_true 60 done_ok
  [[ "$(jp lab11 pod/done '{.status.phase}')" == Succeeded && "$(jp lab11 pod/broken '{.status.phase}')" == Failed \
     && "$(jp lab11 pod/broken '{.status.containerStatuses[0].state.terminated.exitCode}')" == 3 ]] \
    && pass "Lab 11: 'done' Succeeded, 'broken' Failed with exit 3" \
    || failc "Lab 11 phases: done=$(jp lab11 pod/done '{.status.phase}') broken=$(jp lab11 pod/broken '{.status.phase}')"

  # Lab 12 - Deployments
  K -n lab12 apply -f "$D3/lab12-deployments/deployment.yaml" >/dev/null 2>&1
  img() { jp lab12 deploy/podinfo '{.spec.template.spec.containers[0].image}'; }
  if K -n lab12 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1 \
     && K -n lab12 set image deploy/podinfo podinfo="${PODINFO_IMAGE}:${PODINFO_VERSION}" >/dev/null \
     && K -n lab12 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1; then
    nrs=$(K -n lab12 get rs --no-headers 2>/dev/null | wc -l)
    K -n lab12 rollout undo deploy/podinfo >/dev/null 2>&1; K -n lab12 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1
    [[ "$nrs" == 2 && "$(img)" == *":${PODINFO_PREVIOUS_VERSION}" ]] \
      && pass "Lab 12: ${PODINFO_PREVIOUS_VERSION} -> ${PODINFO_VERSION} rolling update (2 ReplicaSets), undo restores ${PODINFO_PREVIOUS_VERSION}" \
      || failc "Lab 12 rollout/undo: ReplicaSets ${nrs}, image after undo $(img)"
    K -n lab12 set image deploy/podinfo podinfo="${PODINFO_IMAGE}:6.71.0" >/dev/null
    out=$(K -n lab12 rollout status deploy/podinfo --timeout=150s 2>&1); rc=$?
    ready=$(jp lab12 deploy/podinfo '{.status.readyReplicas}')
    reason=$(jp lab12 deploy/podinfo '{.status.conditions[?(@.type=="Progressing")].reason}')
    (( rc != 0 )) && [[ "$ready" == 4 && "$reason" == ProgressDeadlineExceeded ]] \
      && pass "Lab 12: bad image stalls the rollout (ProgressDeadlineExceeded, exit ${rc}) while 4 old Pods stay ready" \
      || failc "Lab 12 bad release: rc=${rc} ready=${ready} reason=${reason} ($(tail -n1 <<<"$out"))"
    K -n lab12 rollout undo deploy/podinfo >/dev/null 2>&1
  else failc "Lab 12: deployment.yaml did not roll out"; fi

  # Lab 13 - Services (the LoadBalancer part is tested further down)
  K -n lab13 apply -f "$D3/lab13-services/redis.yaml" -f "$D3/lab13-services/podinfo.yaml" -f "$D3/lab13-services/broken-service.yaml" >/dev/null 2>&1
  if K -n lab13 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1 && K -n lab13 rollout status deploy/redis --timeout=120s >/dev/null 2>&1; then
    eps() { jp lab13 "endpointslices -l kubernetes.io/service-name=$1" '{range .items[*].endpoints[*]}{.conditions.ready}{"\n"}{end}' | grep -c true; }
    eps3() { [[ "$(eps podinfo)" == 3 ]]; }
    until_true 30 eps3
    out=$(K -n lab13 run v13 --image="${BUSYBOX_IMAGE}" --restart=Never --rm -i --quiet -- sh -c \
      'wget -qO- http://podinfo/ | grep -c hostname; wget -qO- --post-data=hi http://podinfo/cache/k >/dev/null; wget -qO- http://podinfo/cache/k; echo; nslookup podinfo.lab13.svc.cluster.local >/dev/null && echo dns-ok' 2>/dev/null)
    [[ "$(eps podinfo)" == 3 ]] && grep -q '^hi$' <<<"$out" && grep -q dns-ok <<<"$out" \
      && pass "Lab 13: ClusterIP + DNS + EndpointSlices (3 ready); podinfo stores in Redis via the 'redis' Service" \
      || failc "Lab 13 ClusterIP: ready endpoints $(eps podinfo), client said: $(tr '\n' ' ' <<<"$out" | cut -c1-80)"
    [[ "$(eps podinfo-v2)" == 0 ]] && pass "Lab 13: broken-service.yaml has no endpoints (selector typo, as the ticket needs)" \
      || failc "Lab 13: broken-service has $(eps podinfo-v2) endpoints - the ticket wouldn't work"
    # nodeport.yaml - 30000 is taken by the validation Service here, so test the manifest on 30001
    sed 's/nodePort: 30000/nodePort: 30001/' "$D3/lab13-services/nodeport.yaml" | K -n lab13 apply -f - >/dev/null 2>&1
    nip=$(K get node "${VC}-control-plane" -o jsonpath='{.status.addresses[?(@.type=="InternalIP")].address}' 2>/dev/null)
    out=$(K -n lab13 run v13n --image="${BUSYBOX_IMAGE}" --restart=Never --rm -i --quiet -- wget -qO- -T 5 "http://${nip}:30001/" 2>/dev/null)
    grep -q hostname <<<"$out" && pass "Lab 13: nodeport.yaml serves on a node port" || failc "Lab 13: nodeport.yaml not reachable on ${nip}:30001"
  else failc "Lab 13: podinfo/redis did not roll out"; fi

  # Lab 14 - ConfigMaps and Secrets
  K -n lab14 apply -f "$D3/lab14-config/configmap.yaml" -f "$D3/lab14-config/secret.yaml" -f "$D3/lab14-config/deployment.yaml" >/dev/null 2>&1
  if K -n lab14 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1; then
    pget() { K -n lab14 exec deploy/podinfo -- curl -s "localhost:9898$1" 2>/dev/null; }
    msg() { pget / | jq -r .message 2>/dev/null; }
    m1=$(msg); cf=$(pget /configs); ev=$(pget /env)
    [[ "$m1" == "Configured by a ConfigMap" ]] && grep -q 'maxItems: 50' <<<"$cf" && grep -q 'API_TOKEN=lab-token' <<<"$ev" \
      && pass "Lab 14: env from ConfigMap, files mounted, Secret visible in /env" \
      || failc "Lab 14 initial config: message '${m1}', configs/env not as expected"
    K -n lab14 patch configmap podinfo-files --type merge -p '{"data":{"settings.yaml":"featureFlags:\n  newCheckout: false\nmaxItems: 100\n"}}' >/dev/null
    K -n lab14 patch configmap podinfo-env --type merge -p '{"data":{"ui.message":"Changed in the ConfigMap"}}' >/dev/null
    t0=$(date +%s)
    cfg100() { grep -q 'maxItems: 100' <<<"$(pget /configs)"; }
    if until_true 180 cfg100; then
      pass "Lab 14: mounted ConfigMap file updated in the running Pod after $(( $(date +%s) - t0 ))s"
    else failc "Lab 14: mounted file not updated after 180s"; fi
    m2=$(msg)
    K -n lab14 rollout restart deploy/podinfo >/dev/null; K -n lab14 rollout status deploy/podinfo --timeout=120s >/dev/null 2>&1; sleep 4
    m3=$(msg)
    [[ "$m2" == "Configured by a ConfigMap" && "$m3" == "Changed in the ConfigMap" ]] \
      && pass "Lab 14: env value unchanged until 'rollout restart', then updated" \
      || failc "Lab 14 env: before restart '${m2}', after '${m3}'"
  else failc "Lab 14: deployment did not roll out"; fi

  # Lab 15 - probes and resources
  K -n lab15 apply -f "$D3/lab15-health/probes.yaml" -f "$D3/lab15-health/guaranteed.yaml" >/dev/null 2>&1
  if K -n lab15 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1 && K -n lab15 wait --for=condition=Ready pod/podinfo-guaranteed --timeout=120s >/dev/null 2>&1; then
    q1=$(jp lab15 "pods -l app=podinfo" '{.items[0].status.qosClass}'); q2=$(jp lab15 pod/podinfo-guaranteed '{.status.qosClass}')
    [[ "$q1" == Burstable && "$q2" == Guaranteed ]] && pass "Lab 15: QoS Burstable (probes.yaml) and Guaranteed (guaranteed.yaml)" || failc "Lab 15 QoS: ${q1} / ${q2}"
    P15=$(jp lab15 "pods -l app=podinfo" '{.items[0].metadata.name}')
    rdy() { jp lab15 "endpointslices -l kubernetes.io/service-name=podinfo" "{range .items[*].endpoints[?(@.targetRef.name==\"$P15\")]}{.conditions.ready}{end}"; }
    K -n lab15 exec "$P15" -- curl -s -X POST localhost:9898/readyz/disable >/dev/null 2>&1
    rdy_is() { [[ "$(rdy)" == "$1" ]]; }
    until_true 30 rdy_is false; r1=$(rdy); rc1=$(jp lab15 "pod/$P15" '{.status.containerStatuses[0].restartCount}')
    K -n lab15 exec "$P15" -- curl -s -X POST localhost:9898/readyz/enable >/dev/null 2>&1
    until_true 30 rdy_is true; r2=$(rdy)
    [[ "$r1" == false && "$r2" == true && "$rc1" == 0 ]] && pass "Lab 15: readiness off -> endpoint not ready, no restart; on -> ready again" \
      || failc "Lab 15 readiness: off=${r1} on=${r2} restarts=${rc1}"
  else failc "Lab 15: probes.yaml / guaranteed.yaml not ready"; fi
  live_rc() { jp lab15 "pods -l app=podinfo-live" '{.items[0].status.containerStatuses[0].restartCount}'; }
  live2() { (( $(num live_rc) >= 2 )); }
  until_true 120 live2
  rcl=$(jp lab15 "pods -l app=podinfo-live" '{.items[0].status.containerStatuses[0].restartCount}')
  grep -q 'Liveness probe failed' <<<"$(K -n lab15 describe pod -l app=podinfo-live 2>/dev/null)" && (( ${rcl:-0} >= 2 )) \
    && pass "Lab 15 ticket A: wrong liveness port -> restarts (${rcl}) and 'Liveness probe failed' events" || failc "Lab 15 ticket A: restarts ${rcl:-?}"
  oom_ok() { [[ "$(jp lab15 "pods -l app=podinfo-mem" '{.items[0].status.containerStatuses[0].lastState.terminated.reason}')" == OOMKilled ]]; }
  until_true 90 oom_ok
  rsn=$(jp lab15 "pods -l app=podinfo-mem" '{.items[0].status.containerStatuses[0].lastState.terminated.reason}')
  [[ "$rsn" == OOMKilled ]] && pass "Lab 15 ticket B: 256 MB with a 64Mi limit -> OOMKilled" || failc "Lab 15 ticket B: last termination reason '${rsn}'"
  ev=$(K -n lab15 describe pod -l app=podinfo-big 2>/dev/null)
  [[ "$(jp lab15 "pods -l app=podinfo-big" '{.items[0].status.phase}')" == Pending ]] && grep -q 'Insufficient cpu' <<<"$ev" \
    && pass "Lab 15 ticket C: cpu request 64 -> Pending, FailedScheduling 'Insufficient cpu'" || failc "Lab 15 ticket C: not Pending with Insufficient cpu"
  # the Lab 11 tickets had time to mature too
  w1=$(jp lab11 pod/typo '{.status.containerStatuses[0].state.waiting.reason}'); c1=$(jp lab11 pod/crash '{.status.containerStatuses[0].restartCount}')
  [[ "$w1" == ErrImagePull || "$w1" == ImagePullBackOff ]] && (( ${c1:-0} >= 1 )) \
    && pass "Lab 11 step 5: typo -> ${w1}, crash -> restarting (${c1})" || failc "Lab 11 step 5: typo '${w1}', crash restarts '${c1}'"

  # Lab 16 - storage
  K -n lab16 apply -f "$D3/lab16-storage/pvc.yaml" >/dev/null 2>&1; sleep 3
  p0=$(jp lab16 pvc/podinfo-data '{.status.phase}')
  K -n lab16 apply -f "$D3/lab16-storage/podinfo-pvc.yaml" >/dev/null 2>&1
  if K -n lab16 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1; then
    h=$(K -n lab16 exec deploy/podinfo -- curl -s -X POST -d 'kept on a PV' localhost:9898/store 2>/dev/null | jq -r .hash 2>/dev/null)
    K -n lab16 delete pod -l app=podinfo --wait=false >/dev/null 2>&1; sleep 2
    K -n lab16 rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1; sleep 3
    back=$(K -n lab16 exec deploy/podinfo -- curl -s "localhost:9898/store/${h}" 2>/dev/null)
    [[ "$p0" == Pending && "$back" == "kept on a PV" ]] && pass "Lab 16: PVC waits for its first consumer, data survives Pod replacement" \
      || failc "Lab 16 PVC: phase before Pod '${p0}', read back '${back}'"
  else failc "Lab 16: podinfo-pvc.yaml did not roll out ($(jp lab16 pvc/podinfo-data '{.status.phase}'))"; fi
  K -n lab16 apply -f "$D3/lab16-storage/redis-statefulset.yaml" >/dev/null 2>&1
  if K -n lab16 rollout status statefulset/redis --timeout=240s >/dev/null 2>&1; then
    K -n lab16 exec redis-0 -- redis-cli SET owner validate >/dev/null 2>&1
    K -n lab16 delete pod redis-0 >/dev/null 2>&1; sleep 2
    K -n lab16 rollout status statefulset/redis --timeout=180s >/dev/null 2>&1
    v=$(K -n lab16 exec redis-0 -- redis-cli GET owner 2>/dev/null)
    dns=$(K -n lab16 run v16 --image="${BUSYBOX_IMAGE}" --restart=Never --rm -i --quiet -- nslookup redis-0.redis 2>/dev/null)
    K -n lab16 delete statefulset redis >/dev/null 2>&1; sleep 3
    npvc=$(K -n lab16 get pvc --no-headers 2>/dev/null | wc -l)
    [[ "$v" == validate && "$npvc" == 3 ]] && grep -q 'Address' <<<"$dns" \
      && pass "Lab 16: StatefulSet - redis-0 keeps name, data and DNS; PVCs survive deleting the StatefulSet" \
      || failc "Lab 16 StatefulSet: value '${v}', PVCs left ${npvc}, dns '$(tr '\n' ' ' <<<"$dns" | cut -c1-60)'"
  else failc "Lab 16: redis StatefulSet not ready"; fi
  K delete namespace lab16 --wait=true --timeout=120s >/dev/null 2>&1
  pv16() { K get pv -o jsonpath='{range .items[*]}{.spec.claimRef.namespace}{"\n"}{end}' 2>/dev/null | grep -c '^lab16$'; }
  pv16_gone() { [[ "$(pv16)" == 0 ]]; }
  until_true 90 pv16_gone
  left=$(pv16)
  (( left == 0 )) && pass "Lab 16: deleting the namespace deleted its PVs (reclaimPolicy Delete)" || failc "Lab 16: ${left} PVs of lab16 still exist"
  K delete namespace lab11 lab12 lab13 lab14 lab15 --wait=false >/dev/null 2>&1

  # --- Helm + OCI chart -----------------------------------------------------
  if helm --kube-context "$CTX" install hello oci://ghcr.io/stefanprodan/charts/podinfo --version "${PODINFO_CHART_VERSION}" \
       -n helm-test --create-namespace --wait --timeout 3m >/dev/null 2>&1; then
    pass "helm install from an OCI registry (podinfo chart ${PODINFO_CHART_VERSION})"
  else failc "helm install of the podinfo chart failed"; fi

  # --- Gateway API with Traefik --------------------------------------------
  gw_ok=1
  K apply --server-side -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/${GATEWAY_API_VERSION}/standard-install.yaml" >/dev/null 2>&1 \
    || { failc "could not install Gateway API CRDs ${GATEWAY_API_VERSION}"; gw_ok=0; }
  if (( gw_ok )); then
    helm repo add traefik https://traefik.github.io/charts --force-update >/dev/null 2>&1
    if helm --kube-context "$CTX" upgrade --install traefik traefik/traefik --version "${TRAEFIK_CHART_VERSION}" \
         -n traefik --create-namespace -f "${COURSE_ROOT}/labs/files/traefik/values.yaml" --wait --timeout 4m >/dev/null 2>&1; then
      pass "Traefik ${TRAEFIK_CHART_VERSION} installed with Helm"
    else failc "Traefik Helm install failed"; gw_ok=0; fi
  fi
  if (( gw_ok )); then
    K -n validate apply -f - >/dev/null <<EOF
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata: { name: podinfo }
spec:
  parentRefs: [ { name: traefik-gateway, namespace: traefik } ]
  rules: [ { backendRefs: [ { name: podinfo, port: 9898 } ] } ]
EOF
    for _ in $(seq 1 20); do [[ "$(wsl_http_code http://localhost:18080/)" == 200 ]] && break; sleep 3; done
    c=$(wsl_http_code http://localhost:18080/)
    [[ "$c" == 200 ]] && pass "Gateway + HTTPRoute via localhost from WSL (HTTP $c)" || failc "Gateway route via localhost from WSL failed (HTTP ${c:-none})"
    if have_win_curl; then
      c=$(win_http_code http://localhost:18080/)
      [[ "$c" == 200 ]] && pass "Gateway + HTTPRoute via localhost from WINDOWS (HTTP $c)" || failc "Gateway route from Windows failed (HTTP ${c:-none})"
    fi
  fi

  # --- Part 4: every lab manifest, and what each lab teaches -----------------
  if (( gw_ok )); then
    info "Part 4 lab manifests (this takes several minutes)"
    D4="${COURSE_ROOT}/labs/files/part4"
    GW=http://localhost:18080
    viagw() { curl -s -m 8 -H "Host: $1" "${GW}${2:-/}" 2>/dev/null; }
    for n in 17 18 20; do K create namespace "lab$n" >/dev/null 2>&1; done

    # Lab 17 - Gateway API
    K -n lab17 apply -f "$D4/lab17-gateway/podinfo-blue-green.yaml" -f "$D4/lab17-gateway/route-hosts.yaml" >/dev/null 2>&1
    if K -n lab17 rollout status deploy/podinfo-blue --timeout=180s >/dev/null 2>&1 && K -n lab17 rollout status deploy/podinfo-green --timeout=180s >/dev/null 2>&1; then
      hosts_ok() { grep -q blue <<<"$(viagw blue.localhost | jq -r .message 2>/dev/null)" && grep -q green <<<"$(viagw green.localhost | jq -r .message 2>/dev/null)"; }
      until_true 60 hosts_ok && pass "Lab 17: host routing blue.localhost / green.localhost through the Gateway" || failc "Lab 17: host routing failed (blue: $(viagw blue.localhost | jq -r .message 2>/dev/null))"
      grep -q blue <<<"$(curl -s -m 8 http://blue.localhost:18080/ 2>/dev/null)" && pass "Lab 17: WSL curl resolves *.localhost by itself (no hosts file)" || warnc "WSL curl didn't resolve blue.localhost - use -H 'Host: …' in the labs"
      if have_win_curl; then
        grep -q blue <<<"$(curl.exe -s -m 8 http://blue.localhost:18080/ 2>/dev/null)" && pass "Lab 17: Windows curl.exe reaches http://blue.localhost (browsers resolve *.localhost the same way)" \
          || warnc "Windows curl.exe couldn't reach http://blue.localhost:18080 - check *.localhost resolution on this machine"
      fi
      K -n lab17 apply -f "$D4/lab17-gateway/route-canary.yaml" >/dev/null 2>&1; sleep 3
      ng=0; for _ in $(seq 1 40); do grep -q green <<<"$(viagw podinfo.localhost | jq -r .message 2>/dev/null)" && ((ng++)); done
      hc=$(viagw podinfo.localhost / | jq -r .message 2>/dev/null; curl -s -m 8 -H 'Host: podinfo.localhost' -H 'X-Canary: always' "$GW/" | jq -r .message 2>/dev/null)
      (( ng >= 2 && ng <= 18 )) && grep -q green <<<"$(tail -n1 <<<"$hc")" \
        && pass "Lab 17: canary 80/20 (${ng}/40 green) and X-Canary header opt-in" || failc "Lab 17 canary: ${ng}/40 green, header -> '$(tail -n1 <<<"$hc")'"
      K -n lab17 patch httproute green --type json -p '[{"op":"replace","path":"/spec/rules/0/backendRefs/0/name","value":"podinfo-grean"}]' >/dev/null 2>&1
      rr() { [[ "$(jp lab17 httproute/green '{.status.parents[0].conditions[?(@.type=="ResolvedRefs")].reason}')" == BackendNotFound ]]; }
      g_code() { curl -s -m 5 -o /dev/null -w '%{http_code}' -H 'Host: green.localhost' "$GW/"; }
      g_not200() { [[ "$(g_code)" != 200 ]]; }
      until_true 30 rr && { until_true 30 g_not200; true; } && pass "Lab 17: backend typo -> ResolvedRefs False, BackendNotFound (green.localhost now answers HTTP $(g_code))" \
        || failc "Lab 17: route status after backend typo: '$(jp lab17 httproute/green '{.status.parents[0].conditions[*].reason}')'"
      K -n lab17 apply -f "$D4/lab17-gateway/ingress-for-comparison.yaml" >/dev/null 2>&1
      ing_ok() { grep -q blue <<<"$(viagw blue-ingress.localhost | jq -r .message 2>/dev/null)"; }
      until_true 45 ing_ok && pass "Lab 17: the same route as a classic Ingress (Traefik serves both)" || failc "Lab 17: ingress-for-comparison.yaml not served"
    else failc "Lab 17: podinfo blue/green did not roll out"; fi

    # Lab 18 - security
    K -n lab18 apply -f "$D4/lab18-security/rbac.yaml" >/dev/null 2>&1
    SA=system:serviceaccount:lab18:log-reader
    a1=$(K -n lab18 auth can-i list pods --as=$SA 2>/dev/null); a2=$(K -n lab18 auth can-i get pods/log --as=$SA 2>/dev/null)
    a3=$(K -n lab18 auth can-i delete pods --as=$SA 2>/dev/null); a4=$(K -n lab18 auth can-i get secrets --as=$SA 2>/dev/null); a5=$(K -n default auth can-i list pods --as=$SA 2>/dev/null)
    [[ "$a1 $a2 $a3 $a4 $a5" == "yes yes no no no" ]] && pass "Lab 18: RBAC - log-reader may list pods and read logs in lab18, nothing else" || failc "Lab 18 RBAC: can-i answers '$a1 $a2 $a3 $a4 $a5'"
    K apply -f "$D4/lab18-security/restricted-namespace.yaml" >/dev/null 2>&1
    out=$(K -n lab18-restricted apply -f "$D4/lab18-security/insecure-pod.yaml" 2>&1); rc=$?
    (( rc != 0 )) && grep -qi 'PodSecurity' <<<"$out" && pass "Lab 18: restricted namespace rejects insecure-pod.yaml (PodSecurity)" || failc "Lab 18: insecure Pod not rejected: $(tail -n1 <<<"$out")"
    K -n lab18-restricted apply -f "$D4/lab18-security/secure-deployment.yaml" >/dev/null 2>&1
    if K -n lab18-restricted rollout status deploy/podinfo --timeout=180s >/dev/null 2>&1; then
      idv=$(K -n lab18-restricted exec deploy/podinfo -- id 2>/dev/null)
      K -n lab18-restricted exec deploy/podinfo -- touch /home/app/x >/dev/null 2>&1; trc=$?
      cap=$(K -n lab18-restricted exec deploy/podinfo -- grep CapEff /proc/1/status 2>/dev/null | awk '{print $2}')
      grep -q 'uid=10001' <<<"$idv" && (( trc != 0 )) && [[ "$cap" =~ ^0+$ ]] && pass "Lab 18: hardened podinfo runs as 10001, read-only, no capabilities - under 'restricted'" \
        || failc "Lab 18 hardened podinfo: id '${idv}', touch rc ${trc}, CapEff '${cap}'"
    else failc "Lab 18: secure-deployment.yaml did not start in the restricted namespace: $(K -n lab18-restricted get events --sort-by=.lastTimestamp 2>/dev/null | tail -n1)"; fi
    K -n lab18 create deployment podinfo --image="${PODINFO_IMAGE}:${PODINFO_VERSION}" >/dev/null 2>&1
    K -n lab18 expose deployment podinfo --port=9898 >/dev/null 2>&1
    K -n lab18 rollout status deploy/podinfo --timeout=120s >/dev/null 2>&1
    np() { K -n lab18 run "np$RANDOM" --rm -i --quiet --restart=Never --image="${BUSYBOX_IMAGE}" "$@" -- wget -qO- -T 4 http://podinfo:9898/healthz >/dev/null 2>&1 && echo A || echo B; }
    r1=$(np); K -n lab18 apply -f "$D4/lab18-security/netpol-default-deny.yaml" >/dev/null; sleep 3; r2=$(np)
    K -n lab18 apply -f "$D4/lab18-security/netpol-allow-client.yaml" >/dev/null; sleep 3; r3=$(np); r4=$(np --labels=role=client)
    [[ "$r1$r2$r3$r4" == ABBA ]] && pass "Lab 18: NetworkPolicy allowed / denied / denied / allowed-for-role=client" || failc "Lab 18 NetworkPolicy sequence: ${r1}${r2}${r3}${r4} (want ABBA)"

    # Lab 19 - tickets: each one breaks as described, and the answer-key fix passes 'check'
    TK="$D4/lab19-troubleshooting/tickets.sh"
    KW=$(mktemp -d); printf '#!/usr/bin/env bash\nexec %s --context %s "$@"\n' "$(command -v kubectl)" "$CTX" >"$KW/kubectl"; chmod +x "$KW/kubectl"
    T() { PATH="$KW:$PATH" GATEWAY_URL="$GW" "$TK" "$@"; }
    for n in 1 2 3 4 5 6 7 8; do T start "$n" >/dev/null 2>&1; done
    sleep 45
    tp() { jp "ticket-$1" "pods -l app=$2" "$3"; }
    w1=$(tp 1 shop '{.items[0].status.containerStatuses[0].state.waiting.reason}')
    w2=$(tp 2 shop '{.items[0].status.containerStatuses[0].state.waiting.reason}')
    r3=$(jp ticket-3 httproute/shop '{.status.parents[0].conditions[?(@.type=="ResolvedRefs")].reason}')
    p4=$(tp 4 shop '{.items[*].status.phase}'); rd4=$(tp 4 shop '{.items[*].status.containerStatuses[0].ready}')
    # NetworkPolicy drops packets: podinfo's Redis dial has no timeout, so the cache write hangs (curl -m 15 gives up)
    t5=$(date +%s); timeout 40 kubectl --context "$CTX" -n ticket-5 exec deploy/shop -- curl -s -m 15 -o /dev/null -w '%{http_code}' -X POST -d x localhost:9898/cache/k >/tmp/b5.$$ 2>/dev/null
    b5="$(cat /tmp/b5.$$) after $(( $(date +%s) - t5 ))s"; rm -f /tmp/b5.$$
    p6=$(jp ticket-6 pvc/shop-db '{.status.phase}'); e6=$(K -n ticket-6 describe pvc shop-db 2>/dev/null)
    e7=$(K -n ticket-7 describe pod -l app=shop 2>/dev/null)
    s8=$(K -n ticket-8 describe pod -l app=shop 2>/dev/null)
    bad=""
    [[ "$w1" == ErrImagePull || "$w1" == ImagePullBackOff ]] || bad+=" 1:${w1:-?}"
    [[ "$w2" == CreateContainerConfigError ]] || bad+=" 2:${w2:-?}"
    [[ "$r3" == BackendNotFound ]] || bad+=" 3:${r3:-?}"
    [[ "$p4" == "Running Running" && "$rd4" == "false false" ]] || bad+=" 4:${p4}/${rd4}"
    [[ "${b5%% after*}" == 000 && "${b5##* after }" =~ ^(1[4-9]|[2-9][0-9])s$ ]] || bad+=" 5:${b5}"
    [[ "$p6" == Pending ]] && grep -q 'fast-ssd' <<<"$e6" || bad+=" 6:${p6}"
    grep -q "node affinity" <<<"$e7" || bad+=" 7"
    grep -qE 'StartError|RunContainerError|CrashLoopBackOff' <<<"$s8" || bad+=" 8"
    [[ -z "$bad" ]] && pass "Lab 19: all 8 tickets show the documented symptoms (ticket 5: cache write hangs, ${b5})" || failc "Lab 19 tickets not as documented:${bad}"
    # apply the answer-key fixes
    K -n ticket-1 set image deploy/shop shop="${PODINFO_IMAGE}:${PODINFO_VERSION}" >/dev/null 2>&1
    K -n ticket-2 patch deploy shop --type json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/env/0/valueFrom/configMapKeyRef/name","value":"shop-settings"}]' >/dev/null 2>&1
    K -n ticket-3 patch httproute shop --type json -p '[{"op":"replace","path":"/spec/rules/0/backendRefs/0/name","value":"shop"}]' >/dev/null 2>&1
    K -n ticket-4 patch deploy shop --type json -p '[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path","value":"/readyz"}]' >/dev/null 2>&1
    K -n ticket-5 apply -f - >/dev/null 2>&1 <<'EOF'
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: { name: allow-shop-to-redis }
spec:
  podSelector: { matchLabels: { app: redis } }
  policyTypes: [Ingress]
  ingress:
    - from: [ { podSelector: { matchLabels: { app: shop } } } ]
      ports: [ { protocol: TCP, port: 6379 } ]
EOF
    # a Pending Pod still holds the PVC (pvc-protection finalizer): scale to 0 first
    K -n ticket-6 scale deploy shop-db --replicas=0 >/dev/null 2>&1
    K -n ticket-6 delete pvc shop-db --wait=true --timeout=60s >/dev/null 2>&1
    K -n ticket-6 apply -f - >/dev/null 2>&1 <<'EOF'
apiVersion: v1
kind: PersistentVolumeClaim
metadata: { name: shop-db }
spec:
  accessModes: [ReadWriteOnce]
  resources: { requests: { storage: 100Mi } }
EOF
    K -n ticket-6 scale deploy shop-db --replicas=1 >/dev/null 2>&1
    p7=$(K -n ticket-7 patch deploy shop --type json -p '[{"op":"remove","path":"/spec/template/spec/nodeSelector"}]' 2>&1)
    p8=$(K -n ticket-8 patch deploy shop --type json -p '[{"op":"remove","path":"/spec/template/spec/containers/0/command"}]' 2>&1)
    sleep 20
    notfixed=""
    # </dev/null: a command under 'timeout' runs in the background and is stopped if it reads the terminal
    fixed() { timeout 100 bash -c 'PATH="$1:$PATH" GATEWAY_URL="$2" "$3" check "$4"' _ "$KW" "$GW" "$TK" "$1" </dev/null >/dev/null 2>&1; }
    for n in 1 2 3 4 5 6 7 8; do
      info "  ticket $n: applying the answer-key fix and running './tickets.sh check $n'"
      until_true 150 fixed "$n" || notfixed+=" $n"
    done
    if [[ -z "$notfixed" ]]; then pass "Lab 19: every answer-key fix makes './tickets.sh check' pass"
    else
      failc "Lab 19: still failing 'check' after the documented fix:${notfixed}"
      # evidence for the maintainers (goes into the report)
      for n in $notfixed; do
        RESULTS+=("INFO    ticket $n deploy: $(K -n "ticket-$n" get deploy -o wide --no-headers 2>&1 | tr -s ' ' | head -n2 | tr '\n' ';')")
        RESULTS+=("INFO    ticket $n pods:   $(K -n "ticket-$n" get pods -o wide --no-headers 2>&1 | tr -s ' ' | cut -d' ' -f1-7 | tr '\n' ';')")
        RESULTS+=("INFO    ticket $n events: $(K -n "ticket-$n" get events --sort-by=.lastTimestamp --no-headers 2>&1 | tail -n 3 | tr -s ' ' | cut -c1-160 | tr '\n' ';')")
        RESULTS+=("INFO    ticket $n check:  $(timeout 100 bash -c 'PATH="$1:$PATH" GATEWAY_URL="$2" bash -x "$3" check "$4"' _ "$KW" "$GW" "$TK" "$n" </dev/null 2>&1 | tail -n 4 | cut -c1-200 | tr '\n' ';')")
      done
      RESULTS+=("INFO    ticket 7 patch: ${p7}")
      RESULTS+=("INFO    ticket 8 patch: ${p8}")
    fi
    T reset >/dev/null 2>&1; rm -rf "$KW"

    # Lab 20 - Helm
    CH=oci://ghcr.io/stefanprodan/charts/podinfo
    H() { helm --kube-context "$CTX" -n lab20 "$@"; }
    if H install shop "$CH" --version "${PODINFO_PREVIOUS_VERSION}" -f "$D4/lab20-helm/shop-values.yaml" --wait --timeout 4m >/dev/null 2>&1; then
      shop_v() { viagw shop.localhost | jq -r '.version + "|" + .message' 2>/dev/null; }
      sv_is() { [[ "$(shop_v)" == "$1" ]]; }
      until_true 45 sv_is "${PODINFO_PREVIOUS_VERSION}|Installed with Helm"; v1=$(shop_v)
      K -n lab20 exec deploy/shop-podinfo -- curl -s -X POST -d 'kept by redis' localhost:9898/cache/note >/dev/null 2>&1
      [[ "$v1" == "${PODINFO_PREVIOUS_VERSION}|Installed with Helm" ]] && pass "Lab 20: chart ${PODINFO_PREVIOUS_VERSION} installed with shop-values.yaml, served on shop.localhost" || failc "Lab 20 install: shop.localhost says '${v1}'"
      H upgrade shop "$CH" --version "${PODINFO_VERSION}" -f "$D4/lab20-helm/shop-values.yaml" -f "$D4/lab20-helm/shop-values-v2.yaml" --wait --timeout 4m >/dev/null 2>&1
      until_true 45 sv_is "${PODINFO_VERSION}|Upgraded with Helm"; v2=$(shop_v)
      note=$(K -n lab20 exec deploy/shop-podinfo -- curl -s localhost:9898/cache/note 2>/dev/null); rep=$(jp lab20 deploy/shop-podinfo '{.spec.replicas}')
      [[ "$v2" == "${PODINFO_VERSION}|Upgraded with Helm" && "$rep" == 3 && "$note" == "kept by redis" ]] && pass "Lab 20: upgrade to chart ${PODINFO_VERSION} with stacked values (3 replicas, cache kept)" \
        || failc "Lab 20 upgrade: '${v2}', replicas ${rep}, note '${note}'"
      H upgrade shop "$CH" --version "${PODINFO_VERSION}" --set replicaCount=4 --wait --timeout 4m >/dev/null 2>&1
      gv=$(H get values shop -o json 2>/dev/null | jq -c . 2>/dev/null); rt=$(K -n lab20 get httproute --no-headers 2>/dev/null | wc -l)
      [[ "$gv" == '{"replicaCount":4}' && "$rt" == 0 ]] && pass "Lab 20: upgrade with only --set resets the other values (HTTPRoute and Redis gone) - the lesson holds" \
        || failc "Lab 20 '--set only' upgrade: values ${gv}, HTTPRoutes ${rt}"
      H rollback shop 2 --wait --timeout 4m >/dev/null 2>&1
      until_true 60 sv_is "${PODINFO_VERSION}|Upgraded with Helm"; v4=$(shop_v); nrev=$(H history shop -o json 2>/dev/null | jq length)
      nsec=$(K -n lab20 get secrets -l owner=helm,name=shop --no-headers 2>/dev/null | wc -l)
      [[ "$v4" == "${PODINFO_VERSION}|Upgraded with Helm" && "$nrev" == 4 && "$nsec" == 4 ]] && pass "Lab 20: rollback to revision 2 = revision 4; one release Secret per revision" \
        || failc "Lab 20 rollback: '${v4}', revisions ${nrev}, secrets ${nsec}"
      if helm template shop "$CH" --version "${PODINFO_VERSION}" -f "$D4/lab20-helm/shop-values.yaml" -f "$D4/lab20-helm/shop-values-v2.yaml" 2>/dev/null \
           | kubeconform -summary -ignore-missing-schemas >/tmp/kc.$$ 2>&1; then
        pass "Lab 20: helm template | kubeconform - $(tail -n1 /tmp/kc.$$)"
      else failc "Lab 20 kubeconform: $(tail -n1 /tmp/kc.$$)"; fi
      rm -f /tmp/kc.$$
      H uninstall shop >/dev/null 2>&1
    else failc "Lab 20: helm install of chart ${PODINFO_PREVIOUS_VERSION} from ${CH} failed"; fi

    # Lab 20 step 6 + Module 21 - kube-prometheus-stack, Grafana route, metrics-server
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null 2>&1
    t0=$(date +%s)
    if helm --kube-context "$CTX" install monitoring prometheus-community/kube-prometheus-stack --version "${KPS_CHART_VERSION}" \
         -n monitoring --create-namespace -f "$D4/lab20-helm/monitoring-values.yaml" --wait --timeout 12m >/dev/null 2>&1; then
      pass "kube-prometheus-stack ${KPS_CHART_VERSION} installed in $(( $(date +%s) - t0 ))s with monitoring-values.yaml"
      K apply -f "$D4/lab20-helm/grafana-route.yaml" >/dev/null 2>&1
      gpw=$(K -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' 2>/dev/null | base64 -d)
      gr_ok() { [[ "$(curl -s -m 8 -u "admin:${gpw}" -H 'Host: grafana.localhost' "$GW/api/search?type=dash-db" 2>/dev/null | jq length 2>/dev/null)" -gt 5 ]]; }
      until_true 60 gr_ok && pass "Grafana on grafana.localhost: admin password from the Secret works, dashboards loaded" || failc "Grafana via grafana.localhost / admin login failed"
      ne=$(K -n monitoring get ds -l app.kubernetes.io/name=prometheus-node-exporter -o jsonpath='{.items[0].status.numberReady}' 2>/dev/null)
      [[ "$ne" == 3 ]] && pass "node-exporter running on all 3 nodes (hostRootFsMount disabled for Docker Desktop)" || failc "node-exporter ready on ${ne:-0}/3 nodes"
      # ask Prometheus through the API server's service proxy - no tools needed inside its image
      PQ=/api/v1/namespaces/monitoring/services/prometheus-operated:9090/proxy/api/v1/query
      down() { K get --raw "${PQ}?query=up%3D%3D0" 2>/dev/null | jq -r '[.data.result[].metric.job] | unique | join(",")' 2>/dev/null; }
      upn() { K get --raw "${PQ}?query=up" 2>/dev/null | jq '.data.result | length' 2>/dev/null; }
      sc_ok() { (( $(num upn) >= 10 )) && [[ -z "$(down)" ]]; }
      until_true 120 sc_ok && pass "Prometheus: $(upn) targets up, none down (kind-specific targets disabled)" \
        || failc "Prometheus targets down: '$(down)' (targets: $(upn); raw: $(K get --raw "${PQ}?query=up" 2>&1 | head -c 120))"
    else failc "kube-prometheus-stack ${KPS_CHART_VERSION} did not become ready in 12 minutes: $(K -n monitoring get pods --no-headers 2>/dev/null | grep -v Running | head -n3 | tr '\n' ';')"; fi
    if helm --kube-context "$CTX" install metrics-server metrics-server --repo https://kubernetes-sigs.github.io/metrics-server/ \
         --version "${METRICS_SERVER_CHART_VERSION}" -n kube-system -f "$D4/lab20-helm/metrics-server-values.yaml" --wait --timeout 4m >/dev/null 2>&1; then
      top_ok() { K top nodes >/dev/null 2>&1; }
      until_true 120 top_ok && pass "metrics-server ${METRICS_SERVER_CHART_VERSION}: 'kubectl top nodes' works" || failc "metrics-server installed but 'kubectl top' has no data"
    else failc "metrics-server chart ${METRICS_SERVER_CHART_VERSION} install failed"; fi
    helm --kube-context "$CTX" uninstall monitoring -n monitoring --wait >/dev/null 2>&1
    K delete namespace lab17 lab18 lab18-restricted lab20 monitoring --wait=false >/dev/null 2>&1
  fi

  # --- LoadBalancer with cloud-provider-kind (Module 13) ----------------------
  if (( SKIP_LB == 0 )); then
    info "LoadBalancer Services with cloud-provider-kind ${CLOUD_PROVIDER_KIND_VERSION}"
    lb_svc() {
      K -n validate apply -f - >/dev/null <<EOF
apiVersion: v1
kind: Service
metadata: { name: podinfo-lb }
spec:
  type: LoadBalancer
  selector: { app: podinfo }
  ports: [ { port: 80, targetPort: 9898 } ]
EOF
    }
    lb_ip() { K -n validate get svc podinfo-lb -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null; }

    if ! have cloud-provider-kind; then
      failc "cloud-provider-kind not installed - run ./scripts/install-tools.sh"
    else
      # Reuse a copy that's already running (it watches every kind cluster);
      # otherwise start our own, exactly as start-cloud-provider.sh does.
      if pgrep -f '^(\S*/)?cloud-provider-kind( |$)' >/dev/null; then
        note "using the cloud-provider-kind that is already running"
      else
        cloud-provider-kind --enable-lb-port-mapping --gateway-channel disabled >"$WORK/cpk.log" 2>&1 &
        CPK_PID=$!
      fi
      lb_svc; ip=""
      for _ in $(seq 1 45); do ip=$(lb_ip); [[ -n "$ip" ]] && break; sleep 2; done
      if [[ -n "$ip" ]]; then
        pass "LoadBalancer Service got EXTERNAL-IP ${ip}"
        url=""
        for _ in $(seq 1 10); do
          url=$(kubectl config use-context "$CTX" >/dev/null 2>&1; "${COURSE_ROOT}/scripts/lb-url.sh" podinfo-lb validate 2>/dev/null | grep -oE 'http://localhost:[0-9]+' | head -n 1)
          [[ -n "$url" ]] && break; sleep 2
        done
        if [[ -n "$url" ]]; then
          pass "scripts/lb-url.sh found the published port (${url})"
          c=""; for _ in $(seq 1 10); do c=$(wsl_http_code "$url/"); [[ "$c" == 200 ]] && break; sleep 2; done
          [[ "$c" == 200 ]] && pass "LoadBalancer via ${url} from WSL" || failc "LoadBalancer via ${url} from WSL failed (HTTP ${c:-none})"
          if have_win_curl; then
            c=$(win_http_code "$url/"); [[ "$c" == 200 ]] && pass "LoadBalancer via ${url} from WINDOWS" || failc "LoadBalancer via ${url} from Windows failed (HTTP ${c:-none})"
          fi
        else failc "LoadBalancer has an IP but scripts/lb-url.sh found no published localhost port"; fi
      else failc "LoadBalancer Service never got an EXTERNAL-IP"; fi

      # Delete the Service while cloud-provider-kind still runs: it adds a
      # cleanup finalizer that only it can remove. Never wait forever.
      if ! K -n validate delete svc podinfo-lb --wait=true --timeout=45s >/dev/null 2>&1; then
        K -n validate patch svc podinfo-lb --type=merge -p '{"metadata":{"finalizers":null}}' >/dev/null 2>&1
        warnc "LoadBalancer Service was slow to delete (finalizer removed by hand)"
      else pass "LoadBalancer Service deleted cleanly"; fi
      [[ -f "$WORK/cpk.log" ]] && cp "$WORK/cpk.log" "${REPORT%.txt}-cloud-provider-kind.log"
      stop_pid "$CPK_PID"; CPK_PID=""
    fi
  fi

  if (( KEEP )); then info "Keeping cluster '${VC}' (delete with: kind delete cluster --name ${VC})"; fi
fi

# ============================================================================
# Report
# ============================================================================
{
  echo "Course environment validation - $(date -Is)"
  echo "Mode: ${MODE}   Host: $(hostname)   Course root: ${COURSE_ROOT}"
  echo "Result: ${N_PASS} pass, ${N_WARN} warn, ${N_FAIL} fail"
  echo
  printf '%s\n' "${RESULTS[@]}"
  echo
  echo "--- versions.env ---"
  grep -E '^[A-Z0-9_]+=' "${COURSE_ROOT}/versions.env"
} > "$REPORT"

echo
if (( N_FAIL > 0 )); then
  printf '%sNOT READY:%s %d failed, %d warnings, %d passed\n' "${C_RED}${C_BOLD}" "${C_RESET}" "$N_FAIL" "$N_WARN" "$N_PASS"
elif (( N_WARN > 0 )); then
  printf '%sREADY (with warnings):%s %d warnings, %d passed\n' "${C_YELLOW}${C_BOLD}" "${C_RESET}" "$N_WARN" "$N_PASS"
else
  printf '%sREADY:%s all %d checks passed\n' "${C_GREEN}${C_BOLD}" "${C_RESET}" "$N_PASS"
fi
echo "Report: ${REPORT}"
(( N_FAIL == 0 ))
