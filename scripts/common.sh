# Settings shared by the server's scripts. Loaded with "source", not run.
# shellcheck shell=bash

cd /opt/blueprint || exit 1

export RESTIC_PASSWORD_FILE=/etc/blueprint/restic-password
export RESTIC_REPOSITORY_FILE=/etc/blueprint/restic-repository
export RESTIC_CACHE_DIR=/var/cache/restic

# shellcheck disable=SC2034 # Used by the backup and restore scripts.
DUMP_FILE=/var/backups/blueprint/app.dump

# secrets.env holds the settings, and release.env the version that is live.
compose() {
    docker compose --env-file secrets.env --env-file release.env "$@"
}

fail() {
    echo "Error: $1" >&2
    exit 1
}
