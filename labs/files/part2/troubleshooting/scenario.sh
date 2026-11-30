#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Lab 8 break-and-fix tickets. Each scenario starts something broken (or hands
# you a command that fails) and prints a "ticket" - your job is to diagnose it.
#
#   ./scenario.sh list            show the tickets
#   ./scenario.sh start <n>       start scenario n (1-8)
#   ./scenario.sh ticket <n>      print a ticket again
#   ./scenario.sh reset           remove everything the scenarios created
#
# Instructors: answers are in instructor/lab-answers-part2.md
# -----------------------------------------------------------------------------
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../../../.." && pwd)"
source "${ROOT}/scripts/lib.sh"
need docker

P="${PODINFO_IMAGE}:${PODINFO_VERSION}"
L=(--label course=k8s-ops --label lab=8)

ticket() {
  local n="$1"; echo
  printf '%s─── Ticket %s ───────────────────────────────────────────%s\n' "${C_BOLD}" "$n" "${C_RESET}"
  case "$n" in
    1) cat <<EOF
From: web team
"Please start podinfo 6.71.0 for our test – this is the command from the
release notes. It doesn't work and we don't know why:"

  docker run -d --name ts-one -p 8085:9898 ${PODINFO_IMAGE}:6.71.0
EOF
    ;;
    2) cat <<EOF
From: monitoring
"Container ts-two keeps restarting. It was deployed an hour ago and has
never served anything."
EOF
    ;;
    3) cat <<EOF
From: a colleague
"I started ts-three with a custom command, but it never shows up in
'docker ps'. Did it even start?"
EOF
    ;;
    4) cat <<EOF
From: monitoring
"ts-four restarted several times overnight and has now stopped for good.
The app logs look normal – it just disappears."
EOF
    ;;
    5) cat <<EOF
From: web team
"podinfo ts-five is up and the page loads on http://localhost:8086, but
storing anything in the cache fails:

  curl -s -X POST -d test localhost:8086/cache/k -w '  (HTTP %{http_code})\n'

Redis (ts-five-redis) is definitely running."
EOF
    ;;
    6) cat <<EOF
From: DBA
"The new Postgres container ts-six exits right after it starts.
Same image works fine for the other team."
EOF
    ;;
    7) cat <<EOF
From: web team
"ts-seven-a is serving on port 8087. We need a second instance for a demo,
on the same port please:"

  docker run -d --name ts-seven-b -p 8087:9898 ${P}
EOF
    ;;
    8) cat <<EOF
From: monitoring
"ts-eight shows as 'unhealthy' in docker ps, but the process is running
and the logs show no errors. Is the healthcheck broken, or the app?"
EOF
    ;;
    *) die "no such ticket: $n (1-8)";;
  esac
  echo
}

start() {
  local n="$1"
  docker rm -f $(docker ps -aq --filter "label=lab=8" --filter "name=ts-$(word "$n")") >/dev/null 2>&1
  case "$n" in
    1) : ;;   # nothing to start - the ticket's own command is the problem
    2) docker run -d --name ts-two "${L[@]}" --restart on-failure:5 "${ALPINE_IMAGE}" \
         sh -c 'echo "starting app, loading /etc/app/app.conf"; cat /etc/app/app.conf || exit 1; echo "config loaded"; exec sleep 86400' >/dev/null ;;
    3) docker run -d --name ts-three "${L[@]}" "$P" ./podinfo-server >/dev/null 2>&1 ;;
    4) docker run -d --name ts-four "${L[@]}" --memory 32m --memory-swap 32m --restart on-failure:3 "${ALPINE_IMAGE}" \
         sh -c 'echo "warming up the cache..."; sleep 2; tail /dev/zero' >/dev/null ;;
    5) docker network create ts-net >/dev/null 2>&1
       docker run -d --name ts-five-redis "${L[@]}" --network ts-net "${REDIS_IMAGE}" >/dev/null
       docker run -d --name ts-five "${L[@]}" -p 8086:9898 -e PODINFO_CACHE_SERVER=tcp://ts-five-redis:6379 "$P" >/dev/null ;;
    6) docker run -d --name ts-six "${L[@]}" "${POSTGRES_IMAGE}" >/dev/null ;;
    7) docker run -d --name ts-seven-a "${L[@]}" -p 8087:9898 "$P" >/dev/null ;;
    8) docker run -d --name ts-eight "${L[@]}" -e PODINFO_UNREADY=true \
         --health-cmd 'curl -fs http://localhost:9898/readyz || exit 1' \
         --health-interval 5s --health-retries 2 --health-start-period 3s "$P" >/dev/null ;;
    *) die "no such scenario: $n (1-8)";;
  esac
  ok "scenario $n started"
  ticket "$n"
}

word() { case "$1" in 1) echo one;; 2) echo two;; 3) echo three;; 4) echo four;; 5) echo five;; 6) echo six;; 7) echo seven;; 8) echo eight;; esac; }

case "${1:-list}" in
  list)
    cat <<EOF
Lab 8 tickets - start one with: ./scenario.sh start <n>

  1  "This command from the release notes doesn't work"
  2  "ts-two keeps restarting"
  3  "ts-three never shows up in docker ps"
  4  "ts-four keeps disappearing"
  5  "podinfo can't store anything in Redis"
  6  "Postgres exits right after it starts"
  7  "We need a second instance on the same port"  (bonus)
  8  "Unhealthy, but the process is running"       (bonus)
EOF
    ;;
  start)  start "${2:?usage: $0 start <n>}" ;;
  ticket) ticket "${2:?usage: $0 ticket <n>}" ;;
  reset)
    ids=$(docker ps -aq --filter "label=lab=8"; docker ps -aq --filter "name=^ts-")
    [[ -n "$ids" ]] && docker rm -f $ids >/dev/null
    docker network rm ts-net >/dev/null 2>&1
    ok "all Lab 8 containers and networks removed" ;;
  *) die "usage: $0 list | start <n> | ticket <n> | reset" ;;
esac
