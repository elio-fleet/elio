### Added

- *Settings → General → Connection delay*: how long a server has to answer (port check, diagnosis, SSH login), for a fleet behind a slow link.

### Changed

- The heavy commands run on the servers (packages, apt simulation, Trivy, Grype, packages of the images) give way to their services: lower processor and disk priority.
