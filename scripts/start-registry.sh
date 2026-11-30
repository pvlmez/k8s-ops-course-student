#!/usr/bin/env bash
# Start the local image registry on localhost:5001 (Module 3 onwards).
# create-cluster.sh also calls this, so you only need it before Part 2.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
need docker
info "Local registry"
start_registry
echo "    Push with:  docker tag <image> localhost:${REGISTRY_PORT}/<name>:<tag> && docker push localhost:${REGISTRY_PORT}/<name>:<tag>"
