### Added

- **Problems seen or ignored**: from what is to handle on a server, a problem (a failed unit, a container, a scheduled task, the clock…) can be marked as seen for 1, 7 or 30 days, or ignored with a note. It no longer counts in the health of the server and is no longer notified; it comes back when its time is up, or if a warning turns critical. The list for the fleet is linked from the overview.
- **Vulnerabilities and images set aside**: a CVE on a server, from its details, or an image kept at its version on purpose, from the Docker tab, can be marked as seen or ignored the same way. It stays listed with a badge but no longer raises an alert, unless CISA lists the CVE as exploited since.

### Fixed

- The export entries of the "⋯" menus had lost their look.
