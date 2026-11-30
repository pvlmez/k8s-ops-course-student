# Containers & Kubernetes for Operations

Instructor-led course materials: four parts, heavy on demos and follow-along labs, for operations teams who know Linux but are new to containers.

- **Docker** – what a container really is, running and troubleshooting containers, images, registries
- **Kubernetes** – architecture, workloads, Services, configuration, storage, Gateway API, security basics, troubleshooting
- **Helm** – installing, configuring, upgrading and rolling back third-party charts


## Attendee machines

Windows 11 with WSL2 (Ubuntu), Docker Desktop and VS Code. Everything else is installed in Lab 0:

```bash
curl -sLS https://get.arkade.dev | sudo sh   # arkade
./scripts/install-tools.sh                   # kind, kubectl, helm, k9s, stern, ... at pinned versions
                                             # (+ cloud-provider-kind from its GitHub release)
./scripts/prepull-images.sh                  # download course images once
./scripts/validate-environment.sh            # READY / NOT READY
```

After changing anything in `versions.env` – run the **full** check on an attendee-spec machine. It builds a throw-away cluster and tests every networking path the labs rely on, from both Ubuntu and Windows:

```bash
./scripts/validate-environment.sh --full
```

It takes 30–45 minutes (it runs every lab manifest, ticket and chart in a throw-away cluster) and writes `validation-report-<host>-<date>.txt`

| Script | Purpose |
|---|---|
| `install-tools.sh` | install pinned CLI tools with arkade (and cloud-provider-kind from GitHub), set up PATH, completion and `k` alias |
| `prepull-images.sh` | pull every image the course uses |
| `validate-environment.sh` | readiness check; `--full` exercises a real cluster |
| `start-registry.sh` | local registry on `localhost:5001` (Part 1) |
| `start-cloud-provider.sh` | cloud-provider-kind, so LoadBalancer Services get an EXTERNAL-IP (Module 13); `--background`, `--status`, `--stop` |
| `lb-url.sh <svc> [ns]` | the `http://localhost:PORT` URL for a LoadBalancer Service on Docker Desktop |
| `create-cluster.sh` | the course kind cluster with port mappings and registry (Part 2) |
| `reset-environment.sh` | delete clusters and lab containers; `--all` also prunes images |
| `install-gateway.sh` | catch-up for Lab 17: Gateway API CRDs + Traefik at the pinned versions |
