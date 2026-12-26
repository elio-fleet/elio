### Added

- **Right now**, at the top of the runs: the servers being handled and those that wait for their turn.
- The settings of the automations explain the job queues, with what runs and waits in each.
- The number of servers handled at the same time can be changed in the settings (`ELIO_PARALLEL_LIMIT` stays the default).
- A synchronization of an extension can be started again from its run. Starting a run again also removes its failed jobs from the job queue.

### Changed

- Inventories and downloads wait in queues of their own: an expired access is no longer removed after the inventory of a whole fleet.

### Fixed

- The error of a job that crashed on a server was in French whatever the language.
