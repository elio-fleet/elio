### Added

- **Access of AI assistants** (*Settings → AI assistant*, off by default): an assistant such as Claude Code connects to `/mcp` (Model Context Protocol) with an access token. It only reads what Elio has already collected. An administrator chooses what may be read, by category; keys, passwords and credentials never are. It can look for a domain, an address, a port, a commit or a name in everything Elio knows, and ask for the overview of the fleet, the list of the servers, a server in detail and the history of its load, memory and disk; the packages and pending updates, the systemd units, the scheduled tasks and the Docker containers; the vulnerabilities and how to fix them, the ports and the firewall of a server, the ports exposed by the whole fleet, the SSH keys and where they are; the journal, the notes, and what the extensions read (probes and what has none, DNS, hosting, Coolify). What looks like a password or a token in a command, a note or an address is hidden. The prompts of the server page (probes, firewall rules, updates, SSH) can be picked from the assistant. The administrators see what each assistant asked, with whose token (*Settings → AI assistant → Calls*).

### Upgrading

- Nothing is opened by the update: `/mcp` answers 404 until an administrator turns the access on.
