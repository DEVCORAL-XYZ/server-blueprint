#!/usr/bin/env bash
# Build the app and put it live. If it is not healthy, go back to the last version.

set -euo pipefail
# shellcheck source=scripts/common.sh
source /opt/blueprint/scripts/common.sh

exec 9> /run/lock/blueprint-deploy
flock -n 9 || fail "another deployment is running"

start() {
    echo "APP_VERSION=$1" > release.env
    compose up -d --wait --wait-timeout 90
}

# The version is a fingerprint of the code, so the same code is never deployed twice.
new_version=$(find app -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-12)
old_version=""
[[ ! -f release.env ]] || old_version=$(cut -d= -f2 release.env)

docker build --quiet --tag "blueprint-app:$new_version" app > /dev/null

if ! start "$new_version"; then
    echo "Version $new_version is not healthy. Its last messages were:" >&2
    compose logs --tail 20 app >&2

    if [[ -z $old_version || $old_version == "$new_version" ]]; then
        fail "there is no earlier version to go back to"
    fi
    start "$old_version" || fail "version $old_version did not start either"
    fail "went back to version $old_version"
fi

compose exec -T caddy caddy reload --config /etc/caddy/Caddyfile 2> /dev/null \
    || fail "the web server refused its new settings and kept the old ones"

if [[ $new_version == "$old_version" ]]; then
    echo "Unchanged: $new_version"
else
    echo "Deployed: $new_version"
fi
