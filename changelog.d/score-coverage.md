### Added

- **CVE scores**: each provider says how much of the fleet it covers and how many CVEs it was never asked about.
- Optional **NVD API key** (encrypted): ten times more requests, for fleets with many CVEs.

### Changed

- CVEs that can be fixed, then the most serious ones, are asked first.

### Fixed

- With Elio in English, a few CVEs in a row unknown to Red Hat or CVE.org stopped that provider for the whole run.
