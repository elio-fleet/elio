### Added

- **Prompt to harden SSH**, on the SSH keys tab of a server: its access, its accounts and their types of keys, never the keys themselves.

### Changed

- When the addresses of a server change, its DNS records, monitors and hosting resources are attached again within a minute or two, instead of at the next synchronization.
- The tunnel interfaces that are off and have no address are no longer kept in the network inventory.
- The journal of a server loads only the page shown, however old it is.

### Fixed

- The restart of an LXC or Docker container that shows its host's uptime is now seen, with its own start time.
