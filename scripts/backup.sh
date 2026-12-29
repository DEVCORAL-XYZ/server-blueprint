#!/usr/bin/env bash
# Save the database to the off-server backup store. Runs every night.

set -euo pipefail
# shellcheck source=scripts/common.sh
source /opt/blueprint/scripts/common.sh

umask 077
mkdir -p "$(dirname "$DUMP_FILE")"
trap 'rm -f "$DUMP_FILE"' EXIT

# Dump to a file first, so a dump that fails halfway is never sent as a backup.
compose exec -T db pg_dump --username app --format custom app > "$DUMP_FILE"
restic backup --quiet --host blueprint --tag database "$DUMP_FILE"
echo "Backup finished"
