### Added

- **Data retention in *Settings → General***: how many days the journal keeps its events (until now only `ELIO_ACTIVITY_RETENTION_DAYS`, still used when the field is empty), a longer time for the critical ones, and how long the health history is kept (30 days until now). The page shows the size of the journal.
- **Health charts over 90 days and 1 year**, once the history is kept that long.

### Changed

- The health history is purged in batches.
