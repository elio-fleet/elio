### Changed

- **Kamal**: `config/deploy.yml` now deploys the published image (amd64 and arm64, nothing to build) with a PostgreSQL next to it, waits for `/up` before moving the traffic, and gives a new version three minutes to start. `bin/elio-keys --kamal` creates all its secrets. A [guide](docs/kamal.md) covers the first deployment, updates, rollbacks and backups.
