# server-blueprint

Turns a blank Ubuntu server into a secured, backed-up website with one command, and regularly proves it can be rebuilt from nothing.

```mermaid
flowchart LR
    visitor([Visitor]) -->|HTTPS| caddy
    admin([Admin]) -->|Ansible over SSH| server
    subgraph server [Ubuntu server]
        caddy[Caddy web server] --> app[Demo app]
        app --> db[(PostgreSQL)]
        db --> backup[Nightly backup]
    end
    backup -->|encrypted, add-only| store[(Off-server backup store)]
```

## The recovery drill

Backups only count if they can be restored. [The drill](tests/server-test.sh) uses real virtual machines:

1. Build a server from a blank Ubuntu image.
2. Save data, and back it up to a store outside the server.
3. Destroy the server and its disk.
4. Build a new one, restore the backup and check that the data matches.

**Latest result on a desktop PC (29 December 2026): 3 min 33 s**, from starting the new server to having the data back. This doesn't include ordering a server or waiting for DNS changes.

A second test checks that:

- running the setup twice changes nothing
- SSH refuses passwords and root
- the firewall blocks other ports
- a broken deployment is undone automatically
- the site comes back after a restart

Both run on every change and every Monday.

## What you get

| Part | How |
| --- | --- |
| Server setup | Ansible, safe to run again at any time |
| Security | SSH keys only, firewall, automatic updates, app container with no special permissions |
| HTTPS | Caddy requests and renews the certificates |
| Deployment | Health-checked, and returns to the last version if the new one fails |
| Backups | Encrypted, every night, to a store the server cannot delete from |
| Code checks | ShellCheck, ansible-lint and a scan for known vulnerabilities |

## Set up a server

You need Ansible (the full `ansible` package), a fresh Ubuntu 24.04 server that accepts your SSH key, a domain pointing at it, and a [restic](https://restic.net) backup store that the server can reach. A [rest-server](https://github.com/restic/rest-server) in append-only mode, on another machine, stops the server deleting its own backups.

```sh
cd ansible
cp inventory.example.yml inventory.yml    # then fill in your details

export RESTIC_REPOSITORY=rest:https://user:password@backups.example.com/
export RESTIC_PASSWORD=...                # keep a copy: backups cannot be read without it

ansible-playbook site.yml -u ubuntu       # the first run, with your provider's login
ansible-playbook site.yml                 # later runs, to update or deploy
```

The first run creates the `deploy` account and turns off root login. Before you log out, check that `ssh deploy@your-server` works.

To use your own app, replace the `app` folder. It needs a Dockerfile with a health check, and must listen on port 3000.

## Run the tests

You need Linux with KVM, plus QEMU, Docker and Ansible. Each part uses about 2 GB of memory.

```sh
./tests/server-test.sh checks
./tests/server-test.sh recovery
```

## Not included yet

- Monitoring and alerts, including a warning when a backup fails
- Clearing out old backups, which has to be done from the store
- Deploying to a live server from GitHub

## More

- [Recovery guide](docs/recovery.md): what to do when something breaks
- [Decisions](docs/decisions.md): why it is built this way, and what each choice costs
