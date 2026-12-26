### Changed

- Changing a threshold or an alert of the settings (or of a group) no longer sends one notification per server that changes state: one message per kind of event, a minute later. Each server keeps its events in the journal.
- A notification that was waiting (grouping, channel failing) is not sent if its problem ended meanwhile: server back online, health, Docker, service, container or probe. Nor is the end of a problem the channel was never told about. Security events are always sent.
