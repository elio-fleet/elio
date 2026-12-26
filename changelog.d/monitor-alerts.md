### Added

- **Uptime Kuma alerts**: a wait before the alert "monitor down", so that a short outage raises nothing.

### Changed

- The monitors of a server that go down together make a single event and a single notification, which says when the server itself is unreachable. A monitor is announced back only if it had been announced down.
