### Added

- **IPv6 by group** in the suggested firewall rules: a group can keep it open or block it, whatever the settings say. The ports to keep open in IPv6 can be listed, for a group or in the settings.
- The ports that listen in IPv6 only are marked in the ports and firewall tables.

### Changed

- The suggested ufw rules are shorter: the ports of one service make one rule (`80,443/tcp`).
