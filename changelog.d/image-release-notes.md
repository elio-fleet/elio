### Added

- **Docker**: when a new version of an image is available, Elio says when it was built and links to its release notes (GitHub, GitLab) or to the page of the official image.

### Changed

- Registries get fewer requests: the tags of a repository are read once per check, and a full version such as `1.27.3` is checked once a day instead of every 6 hours.
