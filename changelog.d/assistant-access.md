### Added

- **Access of AI assistants** (*Settings → AI assistant*, off by default): an assistant such as Claude Code connects to `/mcp` (Model Context Protocol) with an access token. It only reads what Elio has already collected. An administrator chooses what may be read, by category; keys, passwords and credentials never are. It can ask for the overview of the fleet, the list of the servers, a server in detail and the history of its load, memory and disk.

### Upgrading

- Nothing is opened by the update: `/mcp` answers 404 until an administrator turns the access on.
