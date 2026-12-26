# Deploying Elio with Kamal

[Kamal](https://kamal-deploy.org) deploys Elio on your server over SSH: HTTPS with a Let's Encrypt certificate, and no interruption during updates. The configuration of this repository ([`config/deploy.yml`](../config/deploy.yml)) uses the **published image** (nothing to build) and starts a **PostgreSQL** next to Elio.

On your computer: a clone of this repository, Ruby and `bundle install`. On the server: SSH as root (Kamal installs Docker if it is missing), ports 80 and 443 open, and a domain that points to it.

## First deployment

1. In `config/deploy.yml`, replace `192.168.0.1` (twice: the server and the database), `elio.example.com` (twice) and `your-github-user`.
2. Create the secrets, once:

   ```sh
   bin/elio-keys --kamal > .env.kamal
   ```

   Fill in `KAMAL_REGISTRY_PASSWORD`: a GitHub token with the `read:packages` scope only (Kamal always logs in to the registry, even for a public image). git ignores this file. **Keep a copy of it apart**: without its keys, the encrypted data cannot be read back.
3. Deploy the version you want ([releases](https://github.com/elio-fleet/elio/releases)), written without the `v`:

   ```sh
   set -a; . ./.env.kamal; set +a
   bin/kamal setup --skip-push --version <version>
   ```

4. Open your domain and create the first account, with the `ELIO_SETUP_TOKEN` of `.env.kamal`. `bin/kamal doctor --version <version>` checks the installation.

The image must carry the label Kamal looks for: the versions up to 0.5.0-beta do not have it, and Kamal refuses them.

## Updating

Back up first (below), then:

```sh
git pull                                    # the configuration of the new version; keep your changes
set -a; . ./.env.kamal; set +a
bin/kamal deploy --skip-push --version <new version>
```

The new version starts beside the old one and migrates the database. The traffic moves to it once `/up` answers; if it does not within `deploy_timeout`, the old version keeps running and Kamal shows the logs.

## Going back

```sh
bin/kamal app containers                    # the versions still on the server
bin/kamal rollback <old version>
```

This changes the code, **not the database**: the migrations of the newer version stay. If the changelog of the version you leave says that it changes existing data, or if the old version shows errors, restore the backup made before the update.

## Backups

On the server, the database and the `elio_storage` volume (the host keys of your servers):

```sh
docker exec elio-db pg_dump -U elio -Fc elio_production > elio_production.dump
docker run --rm -v elio_storage:/storage alpine tar czf - -C / storage > elio-storage.tgz
```

To restore, with Elio stopped (`bin/kamal app stop --version <version>`):

```sh
docker exec -i elio-db pg_restore -U elio -d postgres --create --clean --if-exists < elio_production.dump
docker run --rm -i -v elio_storage:/storage alpine tar xzf - -C / < elio-storage.tgz
```

Then `bin/kamal app start --version <version>`. The database (`elio_db`) and the storage are Docker volumes of the server: neither a deployment nor `bin/kamal remove` deletes them.

## Your own PostgreSQL, your own image

- **PostgreSQL elsewhere**: remove `accessories` and set `PGHOST` to its address. The `elio` user must be allowed to create databases (Elio uses four).
- **Your own changes to Elio**: set `image` and `registry` to yours, `builder.arch` to the architecture of the server, and deploy without `--skip-push` nor `--version`.
