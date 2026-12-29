#!/usr/bin/env bash
# Test the blueprint on throwaway virtual machines on this computer.
#
#   server-test.sh checks      security, a broken deployment and a restart
#   server-test.sh recovery    destroy the server, rebuild it and check the data survived
#
# The two parts are independent, so they can run at the same time.

set -euo pipefail
cd "$(dirname "$(realpath "$0")")/.."

# Two tests started together must not share their input: Ansible refuses to run.
exec < /dev/null

IMAGE_SITE=https://cloud-images.ubuntu.com/releases/noble/release
IMAGE_NAME=ubuntu-24.04-server-cloudimg-amd64.img
CACHE=${XDG_CACHE_HOME:-$HOME/.cache}/server-blueprint

# Ports on this computer. Only this computer can reach them.
part=${1:-}
case $part in
    checks) first_port=28100 ;;
    recovery) first_port=28200 ;;
    *) echo "Usage: $0 checks|recovery" >&2; exit 2 ;;
esac
SSH_PORT=$first_port
HTTPS_PORT=$((first_port + 1))
BLOCKED_PORT=$((first_port + 2))
STORE_PORT=$((first_port + 3))
SETUP_PORT=$((first_port + 4))
SITE=https://localhost:$HTTPS_PORT

work=$(mktemp -d)
store=blueprint-test-store-$$
vm_pid=""
setup_pid=""

cleanup() {
    [[ -z $vm_pid ]] || kill "$vm_pid" 2> /dev/null || true
    [[ -z $setup_pid ]] || kill "$setup_pid" 2> /dev/null || true
    docker rm -fv "$store" > /dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT

step() { printf '\n== %s\n' "$1"; }
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1" >&2; exit 1; }

# Try a command once a second until it works, or give up after $1 seconds.
wait_for() {
    local deadline=$((SECONDS + $1))
    shift
    until "$@" > /dev/null 2>&1; do
        ((SECONDS < deadline)) || fail "timed out waiting for: $*"
        sleep 1
    done
}

on_server() {
    ssh -i "$work/key" -p "$SSH_PORT" -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 \
        -o ServerAliveInterval=5 -o ServerAliveCountMax=3 \
        "${login:-deploy}@127.0.0.1" "$@"
}

health() { curl -fsSk --max-time 5 "$SITE/health"; }
visits() { health | python3 -c 'import json, sys; print(json.load(sys.stdin)["visits"])'; }

start_server() {
    qemu-img create -q -f qcow2 -F qcow2 -b "$CACHE/$IMAGE_NAME" "$work/disk.qcow2" 12G
    qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 2048 -display none \
        -drive "file=$work/disk.qcow2,if=virtio" \
        -device virtio-net-pci,netdev=net \
        -netdev "user,id=net,hostfwd=tcp:127.0.0.1:$SSH_PORT-:22,hostfwd=tcp:127.0.0.1:$HTTPS_PORT-:443,hostfwd=tcp:127.0.0.1:$BLOCKED_PORT-:9999" \
        -smbios "type=1,serial=ds=nocloud;s=http://10.0.2.2:$SETUP_PORT/" &
    vm_pid=$!
    login=ubuntu wait_for 180 on_server true
    login=ubuntu on_server "cloud-init status --wait" > /dev/null || true
}

destroy_server() {
    kill "$vm_pid"
    wait "$vm_pid" 2> /dev/null || true
    vm_pid=""
    rm "$work/disk.qcow2"
}

# Usage: configure_server LOGIN_NAME
configure_server() {
    ANSIBLE_CONFIG=ansible/ansible.cfg ANSIBLE_HOST_KEY_CHECKING=False \
        ansible-playbook ansible/site.yml -i "$work/inventory.yml" -u "$1" | tee "$work/ansible.log"
}

step "Prepare"
mkdir -p "$CACHE"
if [[ ! -f $CACHE/$IMAGE_NAME ]]; then
    curl -fsSL "$IMAGE_SITE/$IMAGE_NAME" -o "$work/$IMAGE_NAME"
    curl -fsSL "$IMAGE_SITE/SHA256SUMS" -o "$work/SHA256SUMS"
    (cd "$work" && sha256sum --check --ignore-missing --quiet SHA256SUMS)
    mv "$work/$IMAGE_NAME" "$CACHE/"
fi

ssh-keygen -q -t ed25519 -N "" -C drill -f "$work/key"
mkdir "$work/setup"
echo "instance-id: drill" > "$work/setup/meta-data"
touch "$work/setup/vendor-data"
cat > "$work/setup/user-data" << YAML
#cloud-config
ssh_authorized_keys: ["$(cat "$work/key.pub")"]
YAML
python3 -m http.server "$SETUP_PORT" --bind 127.0.0.1 --directory "$work/setup" > /dev/null 2>&1 &
setup_pid=$!

cat > "$work/inventory.yml" << YAML
all:
  hosts:
    server:
      ansible_host: 127.0.0.1
      ansible_port: $SSH_PORT
      ansible_ssh_private_key_file: $work/key
      ansible_ssh_common_args: -o UserKnownHostsFile=/dev/null
      site_domain: localhost
      admin_public_key: "$(cat "$work/key.pub")"
YAML

# The backup store sits outside the server, and does not let it delete backups.
docker run -d --name "$store" -p "127.0.0.1:$STORE_PORT:8000" \
    -e DISABLE_AUTHENTICATION=1 -e OPTIONS=--append-only restic/rest-server:0.14.0 > /dev/null
export RESTIC_REPOSITORY=rest:http://10.0.2.2:$STORE_PORT/
RESTIC_PASSWORD=$(openssl rand -hex 16)
export RESTIC_PASSWORD

step "Build the first server"
start_server
configure_server ubuntu
wait_for 30 health
pass "a blank server became a working website"

run_checks() {
    configure_server deploy
    grep -Eq 'changed=0 .*failed=0' "$work/ansible.log" || fail "a second run changed something"
    pass "running the setup again changes nothing"

    step "Check security"
    ssh_settings=$(on_server sudo sshd -T)
    grep -qx "passwordauthentication no" <<< "$ssh_settings" || fail "SSH accepts passwords"
    grep -qx "permitrootlogin no" <<< "$ssh_settings" || fail "SSH accepts root"
    pass "SSH accepts keys only, and never root"

    on_server "sudo systemd-run --quiet python3 -m http.server 9999"
    wait_for 10 on_server curl -fsS http://127.0.0.1:9999
    if curl -fsS --max-time 4 "http://127.0.0.1:$BLOCKED_PORT" > /dev/null 2>&1; then
        fail "the firewall let a private port through"
    fi
    pass "the firewall blocks other ports"

    step "Deploy a broken version"
    version_before=$(health)
    on_server "echo 'process.exit(1);' | sudo tee /opt/blueprint/app/server.js > /dev/null"
    if on_server sudo /opt/blueprint/scripts/deploy.sh; then
        fail "a broken version was accepted"
    fi
    [[ $(health) == "$version_before" ]] || fail "the site did not go back to the earlier version"
    pass "a broken version was undone"

    step "Restart the server"
    boot_before=$(on_server cat /proc/sys/kernel/random/boot_id)
    on_server sudo systemctl reboot || true
    # shellcheck disable=SC2317,SC2329 # called through wait_for
    rebooted() {
        local boot_now
        boot_now=$(on_server cat /proc/sys/kernel/random/boot_id) || return 1
        [[ $boot_now != "$boot_before" ]]
    }
    wait_for 120 rebooted
    wait_for 90 health
    pass "the site came back after a restart"
}

run_recovery() {
    step "Back up, then destroy the server"
    on_server "sudo docker exec -i blueprint-db-1 psql -q -U app" \
        <<< "INSERT INTO visits VALUES ('2001-02-03', 4242);"
    visits_before=$(visits)
    [[ $visits_before -ge 4242 ]] || fail "the test data was not saved"
    on_server sudo systemctl start blueprint-backup.service
    # The store itself must refuse (403 Forbidden). Any other error proves nothing.
    refusal=$(on_server "cd / && sudo env RESTIC_PASSWORD_FILE=/etc/blueprint/restic-password \
        RESTIC_REPOSITORY_FILE=/etc/blueprint/restic-repository \
        RESTIC_CACHE_DIR=/var/cache/restic restic forget latest" 2>&1) || true
    grep -q "403 Forbidden" <<< "$refusal" || fail "the store did not refuse to delete a backup: $refusal"
    pass "the server cannot delete its own backups"
    destroy_server
    if health > /dev/null 2>&1; then fail "the old server is still answering"; fi
    pass "the server is gone"

    step "Rebuild from nothing"
    started=$SECONDS
    start_server
    configure_server ubuntu
    wait_for 30 health
    [[ $(visits) -lt 4242 ]] || fail "the new server was not empty"
    on_server sudo /opt/blueprint/scripts/restore.sh --replace-data
    visits_after=$(visits)
    elapsed=$((SECONDS - started))
    [[ $visits_after == "$visits_before" ]] || fail "expected $visits_before visits, found $visits_after"
    pass "all data is back"

    result="Recovered from a destroyed server in $((elapsed / 60)) min $((elapsed % 60)) s"
    step "$result"
    if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
        printf '## %s\n\nTested on %s. All checks passed.\n' "$result" "$(date -u +%F)" >> "$GITHUB_STEP_SUMMARY"
    fi
}

"run_$part"
