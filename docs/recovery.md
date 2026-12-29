# Recovery guide

What to do when something goes wrong. Run the server commands with `sudo`.

## The server is gone

You need this repository, your `inventory.yml`, the backup store's address and its password.

1. Create a new Ubuntu 24.04 server with your SSH key on it.
2. Put its address in `ansible/inventory.yml`.
3. Build it, using the login name your provider gives you:

   ```sh
   cd ansible
   export RESTIC_REPOSITORY=... RESTIC_PASSWORD=...
   ansible-playbook site.yml -u ubuntu
   ```

4. On the server, bring the data back:

   ```sh
   sudo /opt/blueprint/scripts/restore.sh --replace-data
   ```

5. Point the domain's DNS at the new address and open the site. The HTTPS certificate is issued once DNS has changed.

Do step 4 before 03:00. After that, the nightly backup saves the new, empty database, and it becomes the newest snapshot. The older ones are still there, so if this happens, choose one by name as shown below.

## The data is wrong

List the snapshots, then restore one by its ID:

```sh
sudo /opt/blueprint/scripts/restore.sh
sudo /opt/blueprint/scripts/restore.sh --replace-data 1a2b3c4d
```

Anything saved since that snapshot is lost. To keep a copy first, run `sudo /opt/blueprint/scripts/backup.sh`.

## A deployment failed

The last version is put back automatically, and the reason is printed. Fix the code and run the playbook again.

## The site is down

```sh
cd /opt/blueprint
sudo docker compose --env-file secrets.env --env-file release.env ps
sudo docker compose --env-file secrets.env --env-file release.env logs --tail 50
```

## Did last night's backup work?

```sh
systemctl list-timers blueprint-backup.timer
sudo journalctl -u blueprint-backup.service --since yesterday
```
