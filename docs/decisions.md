# Decisions

Why it is built this way, and what each choice costs.

**Docker Compose, not Kubernetes.** There is one server and one app. Kubernetes would add a lot to run and learn without making a single server more reliable.

**Docker from Ubuntu's own packages.** It gets security fixes through the same automatic updates as everything else. The cost is a slightly older version.

**The app is built on the server.** This needs no registry or extra account. The cost is that the server does the building. With several servers, images should be built once and pulled from a registry.

**Backups go to an append-only store.** The server can add backups but not delete them, so someone who breaks in cannot wipe them. The cost is that old backups must be cleared from the store's side.

**The database is dumped, not copied.** Copying a running database's files can give a broken backup.

**The drill destroys the whole server.** Restoring onto a working server would not show whether the setup itself can be repeated.

**Admin sudo has no password.** Ansible needs it, and login already needs an SSH key. The cost is that anyone with the key controls the server, so protect it with a passphrase.

**Automatic restarts at 05:00.** Some security updates only apply after a restart. The cost is about a minute offline on those nights.

**Docker and the firewall.** Ports published by Docker bypass `ufw`. Only the web server publishes any, and the database is on a network with no route to the internet.
