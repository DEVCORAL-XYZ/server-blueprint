#!/usr/bin/env bash
# Replace the live database with a backup.

set -euo pipefail
# shellcheck source=scripts/common.sh
source /opt/blueprint/scripts/common.sh

if [[ ${1:-} != --replace-data ]]; then
    echo "This replaces the live database. To go ahead:"
    echo "  $0 --replace-data [SNAPSHOT]    (the newest snapshot, unless you name one)"
    echo
    restic snapshots --host blueprint --tag database
    exit 2
fi
snapshot=${2:-latest}

folder=$(mktemp -d)
trap 'rm -rf "$folder"; compose start app > /dev/null 2>&1' EXIT

restic restore "$snapshot" --quiet --host blueprint --tag database --target "$folder"
dump=$folder$DUMP_FILE
[[ -s $dump ]] || fail "the snapshot has no database in it"

# One transaction: if any part fails, the current data is left as it was.
compose stop app
compose exec -T db pg_restore --username app --dbname app \
    --clean --if-exists --no-owner --single-transaction --exit-on-error < "$dump"
compose up -d --wait --wait-timeout 90
echo "Restored snapshot: $snapshot"
