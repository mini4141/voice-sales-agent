#!/usr/bin/env bash
# Stop the local stack. Pass -v to also delete the Postgres volume.
cd "$(dirname "$0")/.."
docker compose down "$@"
