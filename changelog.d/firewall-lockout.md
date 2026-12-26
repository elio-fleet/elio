### Added

- **Suggested firewall rules**: Elio now knows the address it connects from, as each server sees it. The rules add it when the SSH sources leave it out, so that applying them does not cut Elio off, and the settings offer to add it.
- What the suggested rules would change (ports still reachable, closed, or published by Docker), the rule that closes an unexpected Docker port, and a command to check the exposure in IPv6.
