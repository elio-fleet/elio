# Changelog

All notable changes to Elio. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.7.0-beta] — 2026-12-28

### Upgrading from 0.6.0-beta

- **3 migrations**, run on start as usual (two new tables, two new settings). Back up the database first, as always (`pg_dump`, see *Backups* in the README).
- **Nothing is opened by the update**: `/mcp`, the address of the AI assistants, answers 404 until an administrator turns the access on in *Settings → AI assistant*.
- **Ports**: those that were shown as public by mistake (546/udp, below) disappear at the next inventory, without a *port closed* event.
- Elio runs no new command on the servers.

### Added

#### AI assistants

- **Access of AI assistants** (*Settings → AI assistant*, off by default): an assistant such as Claude Code connects to `/mcp` (Model Context Protocol) and questions the fleet. It only reads what Elio has already collected: it changes nothing and never connects to a server.
- **What it can answer**, with 22 tools: the overview of the fleet, a server and the history of its health; the packages and pending updates, systemd units, scheduled tasks and containers; the vulnerabilities and how to fix them; the exposed ports and the firewalls; the SSH keys and where they are; the journal and the notes; and what the extensions read (probes, DNS, hosting, Coolify). One of them looks for a domain, an address, a port, a commit or a name in everything Elio knows.
- **You choose what may be read**, by category. Private keys, passwords and credentials never are, and what looks like a secret in a command, a note or an event is hidden.
- **Access tokens** in *My account*: each person connects their assistant with a token of their own, valid 30, 90 or 365 days. It is shown once (Elio keeps only its SHA-256), its last use is listed, and it can be revoked by its owner or by an administrator (*Settings → Users*). A new password or a deactivation revokes the tokens of the account.
- **Calls of the assistants** (*Settings → AI assistant → Calls*): the administrators see what each assistant asked, when and with whose token; not the answers. Kept as long as the journal.
- **Ready-made prompts**: those of the server page (probes, firewall rules, updates, SSH) can be picked from the assistant.

### Fixed

- **Copy buttons**: they did nothing when Elio is served over plain HTTP on a local network, where browsers turn off the usual way to copy.
- **Ports**: a port listening only on a link-local IPv6 address (the DHCPv6 client, 546/udp) was shown as public, and often as unexpected. The next inventory corrects it.
- **OVHcloud network firewall**: a port could show *allowed* because of a rule for established connections or fragments only, which opens nothing; worse, a port could show *blocked* when the rule refused a single address or source port. The verdict now tells whether anyone can open a new connection, and the list of the rules shows these limits.
- **Sign in with a password manager** (1Password, Bitwarden…): once it has filled the email and password, then the two-factor code, Elio signs in without a click on the button. What is typed by hand still waits for the button, and nothing is sent by itself after a refused attempt or a sign out.

## [0.6.0-beta] — 2026-12-26

### Upgrading from 0.5.0-beta

- **51 migrations**, run on start as usual: back up the database first (`pg_dump`, see *Backups* in the README), since going back to 0.5.0-beta means restoring that backup. The health and the Docker state of every server are computed again on the first automation tick after the update.
- **Before updating, check `ELIO_ACTIVITY_RETENTION_DAYS`**, `ELIO_PARALLEL_LIMIT` and `SMTP_PORT`: a value that is not a whole number (`1y`) now stops Elio at start, with a message naming the variable (it was read as `0` before, keeping the activity log forever).
- **Your automations keep their settings.** The inventories, the reachability check and the key scan are on by default for new installations only: if yours were never turned on, enable them in *Settings → Automations*, otherwise the packages, and so the vulnerabilities, are only read when you run an inventory by hand.
- **Two servers with the same host, port and user**: the migration keeps them and skips the unique index, naming them in its output. Delete the duplicate, then run `bin/rails db:migrate:redo:primary VERSION=20261115100000` to add the index.
- **What fills in after the update**: the repository of each package after the next packages inventory; the ports, mounts, networks and host access of the containers after the next Docker inventory; why a monitor is attached to no server after the next Uptime Kuma synchronization; the advisories and fixes of a CVE once its NVD or CVE.org score is fetched again (within 30 days). The Debian feed is downloaded again in full once.
- **Notifications that change**: *Unknown key on root* is a new activity, sent to the channels that received *Unknown key detected*; a fixable vulnerability that CISA lists as exploited alerts whatever its severity, unless the alerts are set to “Never”; the daily digest leaves at 8:00 in the time zone of Elio, no longer on the clock of the container; a server is declared unreachable after two failed checks in a row.
- **Uptime Kuma 2.x**: a monitor tagged `server` may move to the server its tag names (turn *By a tag of the monitor* off in the settings of the extension to keep the previous attachment).
- **Commands on the servers**: the new ones only read (journal of a unit, firewalld, DOCKER-USER chain, package repositories, routes…), except one that writes, only when you extend a temporary access: it changes the `expiry-time` of that key's line. `inventory.trivy_scan` now uses `--format template`. See `config/ssh_commands.yml`, or *Commands run by Elio* on the page of a server.
- **Docker registries**: for a pinned version, Elio now also lists the tags of the repositories of your images (`GET /v2/<image>/tags/list`, read-only) on the registries it already asks.

### Added

#### Overview and health

- **Since when**: each problem of a server, in *To handle* on the overview and on the server page, shows when it started (read from the journal: unreachable, key refused, health and Docker alerts), with the exact date as tooltip.
- **Exploited vulnerabilities on the overview**: the fixable CVEs that CISA lists as exploited (KEV) have a critical line of their own in *To handle*, whatever their severity; those of the Docker images too, when the Docker alerts ask for them.
- **Vulnerabilities by CVE**: an EPSS column, which sorts the list from the most to the least likely to be exploited; the page of a CVE says in one sentence what the EPSS is.
- **Overview**: each group unfolds to show its servers, the most serious first with the reason (unreachable, critical, to watch), and a link to the group in the server list.
- **Overview**: the failed and partly failed runs of the last 24 hours, each linking to its run, with a link to every failed run in the journal.
- **Overview**: the serious vulnerabilities tile says how many more or fewer fixable CVEs there are than a week ago. Elio now keeps one count a day for 30 days to compare; the comparison appears after a week.
- **Problems seen or ignored**: from what is to handle on a server, a problem (a failed unit, a container, a scheduled task, the clock…) can be marked as seen for 1, 7 or 30 days, or ignored with a note. It no longer counts in the health of the server and is no longer notified; it comes back when its time is up, or if a warning turns critical. The list for the fleet is linked from the overview.
- **Vulnerabilities and images set aside**: a CVE on a server, from its details, or an image kept at its version on purpose, from the Docker tab, can be marked as seen or ignored the same way. It stays listed with a badge but no longer raises an alert, unless CISA lists the CVE as exploited since.
- **Health thresholds per group and per server**: a group (production stricter than staging) or a server can set its own disk, inodes, memory, swap and load thresholds in its edit form; blank fields keep the inherited ones, shown in grey. A server in several groups takes the strictest. Meters and charts follow the thresholds of each server.
- **Inodes and swap thresholds of their own** in *Settings → General*. The swap is a new health reason, not watched until you set its thresholds.
- **Minutes beyond a threshold before it counts** for the load and the memory (*Settings → General*, 0 by default: at once), so that a short peak raises nothing.
- **Out-of-memory kills** in the health: a server whose kernel killed processes for lack of memory in the last 24 hours needs attention ("3 processes killed for lack of memory in 24 h"). Read from the kernel's counter (`/proc/vmstat`), no root needed.
- **Health**: a server whose package lists have not been refreshed for 30 days is “to watch”. Its “0 updates” only meant that apt had not looked for a long time.
- **End of support of the systems**: announced (journal, notifications) 6 months, then 3 months before, and listed on the overview. The updates page has a table of the fleet's Debian and Ubuntu releases with their end of support and their servers.
- **Health charts over 7 and 30 days** on the server overview, next to the 24-hour ones (a period switch above the charts; the history Elio already keeps for 30 days, averaged per hour or per 6 hours).
- **Disk trend**: the fullest disk says when it will be full at the pace of the last 7 days ("full in about 12 days", orange under 30 days, red under 7), when it is filling up.
- **Latest events** card on the server overview: the five newest events of the server, with a link to its journal.
- **Reboots and deployments on the health charts**: a line at the time of each reboot, system upgrade and Coolify deployment (failed ones in red), with its details under the mouse and a legend.
- Over 90 days and a year, the health charts show the **average and the maximum of each day**.
- **Uptime Kuma**: the response time of each monitor over the last 24 hours, and the date its certificate expires.
- **Reboots**: the journal says why a server rebooted, as far as Elio knows: a new kernel, a reboot that was required, or one that was not. The last reboots and system upgrades are listed on the server's page.
- A server's page shows how available its SSH port was over 24 hours and 30 days, from the check made every 15 minutes.

#### Servers

- **Test the connection** in the server form: tries the host, port and user with Elio's key before saving, and shows how to install the key when it is refused.
- **Duplicate** in the menu of a server: a new server with the same port, user and groups.
- A new server gets its **first inventory in the background** as soon as Elio can log in to it, without a click.
- **Import from the extensions**: the import page offers the OVHcloud services and Coolify servers that no Elio server is attached to yet, as a preview to check and edit like a CSV file.
- **Correct a line in error in the import preview**: its name, address, port, user and groups are fields; *Check again* reads them back without starting over.
- **First inventory of the imported servers** in the same click (on by default), on those Elio can already log in to, like a server added by hand.
- **SSH diagnosis** on the server page: *Diagnose*, next to the SSH check, tests each step of the connection in place — name lookup, SSH port, SSH server banner, host key, login with Elio's key, root access through `sudo -n` — stops at the first one that fails and says what to fix (check the name, open the port, install Elio's key with the commands of the account, review a changed host key, give sudo without a password). Short delays: it answers in seconds even when the server is down.
- **Commands run by Elio** (server page, ⋯ menu): every command Elio may run on the server, read from `config/ssh_commands.yml`, with its description and the exact text of the variant for the server's distribution; the commands that may write (SSH keys only), need root, go through `sudo -n` or are sent as a script are marked.
- **Partial collection, explained**: the server overview lists what the inventory could not read, each cause once with the categories it affects (links to their tabs) and, without root access, how to get a full collection. The *Partial* badges of the tabs link to it.
- **Root access in the connection test**: "Test the connection" in the server form also says whether Elio will be root, use password-less sudo or have no root access (and what will then be partial).
- **Machine details** on the server page: the processor model with its physical cores (and sockets when there are several), the maker and model of the machine read from its firmware (DMI: "Dell Inc. PowerEdge R640", "VMware Virtual Platform"…; for a container, its host's), and a Proxmox VE host shown as such with its version.
- **Kernel waiting for a reboot** next to the running kernel: when a newer kernel is installed in `/boot`, the server page shows its version.
- **Network of a server**: MAC address and state of the interfaces, gateways, DNS servers and routes, the DNS names of each address, and the other servers that have the same address.
- *Settings → General → Time zone of the servers*: a server on another time zone than the expected one says so in its System card (no alert).
- **Fleet list: sort by a column.** A click on Server, Load, Memory, Disk or Updates sorts the list (the biggest first, a second click reverses it; servers without an inventory stay last). The order is kept by the filters and in the address.
- **Fleet list: choose your columns.** The "Columns" menu hides the system, load, memory, disk, updates or notes column. The choice is saved on your account, so it follows you to another browser.
- **Fleet list: export to CSV** (⋯ menu), following the filters and the order of the page, every server (not only the current page): address, groups, system, health state and its reasons, Docker state, load, memory, disk and updates. Available to every role; a cell that a spreadsheet would run as a formula is neutralised.
- **Actions on ticked servers**: operators tick servers in the fleet list (one by one or the whole page) to inventory them or scan their keys as one run.
- **Cancel a run**: the servers still waiting in an inventory, a keys scan or a key rotation check can be called off from the run's page; those being read finish.
- **Services tab**: filters (all, active, failed, inactive) and an instant search on the name or the description; the services that start at boot but are not running (one-shot tasks aside) are listed apart; each running service says since when it runs, each stopped one since when it is stopped.
- **Journal of a failed unit** on the Services tab: operators and admins can open a failed unit to read the last 50 lines of its journal (`journalctl -u`, read-only, read only when you open it), next to the command to restart it yourself, ready to copy (Elio never runs it).
- A unit that failed while the server was starting says so ("failed at server startup") instead of only since when it failed.
- **Output of a timer's runs** on the Scheduled tasks tab: operators and admins can open the last 50 lines of the journal of the service a systemd timer starts (`journalctl -u`, read-only, read only when opened).
- New event **Scheduled task removed**: an enabled systemd timer, a cron line or a `/etc/cron.*` script that is no longer on the server (a backup that stopped being scheduled, for instance). A users' crontab Elio could not read, or a timer list it could not get, is not taken for a removal.
- *Settings → General → Connection delay*: how long a server has to answer (port check, diagnosis, SSH login), for a fleet behind a slow link.
- **Prompt to harden SSH**, on the SSH keys tab of a server: its access, its accounts and their types of keys, never the keys themselves.
- **Notes for a group or the whole fleet** (Markdown): the note of a group is shown on each of its servers, the one of the fleet on the overview.
- **Instructions for an AI per server group**, added to the prompts of its servers.
- **Pinned notes**: a note of a server (a procedure, a warning) can be pinned at the top of its page, on every tab, by its author or an administrator.
- A note can be written from an event of a server ("Add a note" in the journal, then the page of the event): it says what it is about in the server's journal, and stays once the event is deleted.

#### Updates and vulnerabilities

- **Fix plan** on the Vulnerabilities tab of a server: every fixable package of the system in one `apt-get install --only-upgrade` command, then the steps most serious first — the system packages by severity, each Compose project (`docker compose pull` and `up -d` of its affected services, in its directory), each image used without Compose — and what to do after (`needrestart -r l` lists the services still running an old library, reboot for a new kernel). Commands to copy: Elio never runs them.
- **Update procedure**: the fix plan of a server offers a prompt to paste into an AI, with its pending updates, the vulnerabilities they fix (exploited ones first), its services and containers. Extra instructions can be set in the settings, like for the other prompts.
- **Updates page by server**: the pending security updates can be grouped by package or by server; each server comes with the `apt-get install --only-upgrade` command that installs all of them (with `sudo` when Elio logs in with another account than root), to copy — Elio never runs it.
- **Reboot flag on the Updates page**: kernel and CPU microcode updates are marked as only applying after a reboot.
- **CSV export of the security updates** (Updates page, actions menu): one line per server and package, with the installed and available versions, the repository and whether a reboot is needed.
- **Repository of each package** in the Packages tab of a server (from `apt-cache policy`): Debian / Ubuntu suites in grey, backports and third-party repositories (Docker, PPAs…) as a badge, packages no repository provides flagged “Not from a repository”, and a filter “Outside the distribution” to list only those.
- **Last package changes** of a server (installs, upgrades, removals read from `/var/log/dpkg.log`, the last 50) under its package list.
- **Compare a package across servers**: its name in the Packages tab opens the fleet search, which now shows the exact name first, the dpkg versions newest first and the repository of each version.
- **After an upgrade**: when a health check sees that packages changed on a server, its package inventory follows at once, so its fixed vulnerabilities leave within 15 minutes instead of up to 6 hours. A run that Elio started by itself says why.
- **Vulnerabilities page: more filters.** A server filter (combined with the group filter), "Exploited (KEV)" for the CVEs that CISA lists as actively exploited, and a minimum EPSS (1 %, 10 % or 50 % chance of exploitation within 30 days).
- **Vulnerabilities page: export to CSV or JSON** (⋯ menu), for an audit: one line per server, CVE and package, with the score, EPSS, KEV, installed and fixed versions, following the filters of the page. Available to every role that can see the page.
- **Vulnerabilities page: a package that holds most of the CVEs is pointed out** ("linux alone holds 95 % of these CVEs"), so the update that matters is obvious.
- **Vulnerability alerts per group**: a group of servers can alert from a severity of its own (a stricter production, a quieter test group); a server in several groups follows the strictest one. Settings → Vulnerabilities shows, next to each severity, how many servers it would make critical.
- **A CVE in detail: missing scores asked at once.** Opening a CVE of the fleet asks the enabled score providers that never answered for it, in the background, instead of showing "not asked yet" until the next scores run; the page reloads itself until they answered. Same providers and addresses as the scheduled run, one request at a time at each provider's pace, a CVE at most once an hour and at most 30 CVEs an hour.
- **A CVE in detail: advisories and fixes.** The Debian (DSA, DLA) and Ubuntu (USN) advisories and the fixes (commits, patches) found in the references that NVD and CVE.org already send with the scores. Nothing else is downloaded for them.
- **What matched a CVE**: the CVE page says, for the packages of the servers and for each Docker image, whether the Debian Security Tracker, Ubuntu's OSV feed, Trivy or Grype matched it.
- **CVEs Debian will not fix through an advisory** are shown apart from those still waiting for a fix: *Minor for Debian* (no advisory, maybe in a point release), *Postponed by Debian* or *Ignored by Debian*, with what it means on hover, on the server's CVE list, the fleet's CVE list and the CVE page.
- The page of a `TEMP-…` vulnerability (found by a scanner in a Debian image) says what this identifier is: an issue that has no CVE number yet.
- **CVE scores**: each provider says how much of the fleet it covers and how many CVEs it was never asked about.
- Optional **NVD API key** (encrypted): ten times more requests, for fleets with many CVEs.
- **Vulnerability feeds out of date are reported**: a feed the fleet needs that has not been updated for 3 days (downloads failing again and again, automation turned off, a closed network that no longer imports) shows "Out of date" in Settings → Vulnerabilities and logs a "Vulnerability feed not updated" activity once, sent to the notification channels that receive it.
- Settings → Vulnerabilities **explains why each release is downloaded**: the servers on it and the Docker images built on it, and the releases the feed does not hold.
- **Closed networks**: the files of EPSS, CISA KEV and the NVD can be imported by hand too, and a file can be read from the address of an internal mirror. A guide gives the whole procedure ([English](docs/closed-network.md), [French](docs/closed-network.fr.md)).
- The date of an imported file is shown: an old file no longer passes for a new one.

#### Docker

- **Expected containers** per server (server form): a container of this list that is stopped, paused or missing makes the server's Docker state critical, with its own notification.
- **Docker state details**: a problem about several containers names them ("3 containers unhealthy: api, db, worker"), and the tooltip of the Docker pill lists the problems one per line.
- **What each Docker container reaches of the host**, in the server's Docker tab: privileged containers and containers with the Docker socket mounted are flagged (both give root on the host), published ports show their exposure (every interface or local only), and each container lists its networks and mounts (volumes and host paths, read-only ones marked).
- **Containers tab** on the Docker page: every container of the fleet with its state, server, Compose project, published ports and host access; the tiles filter the ones to watch, those that are root on the host (privileged or Docker socket) and those with a port published on every interface; search by container, image or project.
- **Unused images** on the Docker page: by server, how many images no container uses, their size and the space `docker system df` says can be reclaimed.
- **Newer versions of a pinned Docker image**: for a tag like `redis:7.0.11`, Elio reads the tags of the repository and shows the last fix of its series (`7.0.15 available`, an update to make: Docker state, notification) and the newest version of its major (`newest 7.x: 7.4.12`, for information). Tags of the same shape only (`3.11.4-slim-bookworm` with `3.11.x-slim-bookworm`), never a pre-release nor a new major. Before, only a tag published again (same name, new digest) was seen.
- **Docker**: when a new version of an image is available, Elio says when it was built and links to its release notes (GitHub, GitLab) or to the page of the official image.
- **Update command per vulnerable image** on the vulnerabilities tab of the Docker page: for each server running an image with fixable CVEs, the commands to copy (each Compose project using it pulled and recreated in its directory, `docker pull` otherwise), instead of opening the window of one of its CVEs.

#### SSH keys and accesses

- **Installing Elio's key, for any account**: in *Settings → General*, pick root, an existing account with sudo (with the password-less sudoers line to copy) or a dedicated account without sudo (created by the command if missing), and optionally restrict the key to Elio's address (`from="…"`). Elio only shows the commands; it never runs them.
- **Where Elio's key is installed**: the same card lists, server by server, whether the last key scan found Elio's key in its account, whether the SSH login is failing, or whether the keys were not scanned yet.
- **Restrictions when adding a key** on a server: allowed source addresses (`from=`), a forced command (`command=`) and no port forwarding, checked strictly and written quoted (a value can never end its option or add another one). A key already on the account keeps its line as it was.
- **Add a key on several accounts** of a server at once: the accounts are checkboxes in the "Add a key" dialog, plus another account typed in; one result per account.
- **Remove a keyring key from every server** in one action (someone leaves, a lost key): its menu on the key page removes it from every account where the last key reads saw it, a few servers at a time, with the outcome of each account.
- **Retry only the failures** after adding a key to several servers or removing it everywhere: the results come with a button that runs the action again on the failed servers, with the same duration and account.
- The server picker of the key page says how many servers are checked, and each group button how many servers it has.
- **Extend a temporary access**: a *Temporary accesses* page per server (linked from the SSH keys tab and from the expiry of each key) lists the accesses in progress, each extendable by a chosen duration from its current end. Only the `expiry-time` option of the key's line changes on the server: its other options and comment stay as they are.
- **Reminder before the end** of a temporary access: a new *Temporary access ending soon* activity, recorded once 10 minutes before the end of accesses longer than 30 minutes, that notification channels can subscribe to. Extending an access is logged too (*Temporary access extended*).
- **History of temporary accesses** per server: the 50 most recent ended accesses, with their start, end, how they ended (expired, or removed / replaced before) and how many times they were extended.
- **My account → My SSH keys**: add a new key of one's own directly, with a yearly replacement date proposed; each key says on which servers and accounts it is installed.
- **“Add my key”**: a default account in *My account* (root, deploy…), picked first in the dialog on the servers where Elio read that account.
- **“Add my key”**: when one of your temporary accesses ends within 10 minutes, a banner on every page says so, with a link to its server to extend or remove it.
- **Restrictions of each key** in a server's keys tab: allowed source addresses (`from=`), forced command, `restrict` and expiry (`expiry-time`, "expired" once the server refuses it) as badges on the row; every option explained in the key details.
- **Accounts with a login shell and no key** (no `authorized_keys` file) listed under the keys of a server read with root, to spot dormant accounts.
- **Other key files read by the SSH server**: with root, the files named by `AuthorizedKeysFile` (`sshd -T`, OpenSSH's default `~/.ssh/authorized_keys2` otherwise) are read as their account and their keys shown under the account, with a warning. Elio does not change these files.
- **Outside the keyring**: a key is added to the keyring in one click, under the name of its comment (the form opens instead when it has none or the name is taken), or **tolerated with a reason**: it is no longer reported as unknown, and its reason, author and the servers where it is show in a *Tolerated keys* list, where it can be tolerated no longer. Each unknown key shows since when it is known and a *root* badge when it is on a root account.
- **Unknown key on root**: a new critical activity, *Unknown key on root*, replaces *Unknown key detected* for a key found on a root account, so it is notified right away.
- **Weak keys flagged**: a DSA key, or an RSA key under 3072 bits, shows a *Weak key* badge in the keyring, on "My account", in the SSH keys tab of a server, in the *Outside the keyring* list, with the reason and what to use instead on the key's page and in its details. The size of an RSA key is shown next to its type.
- **Expiry date of a keyring key**: an optional date on each key, shown as *Expires <date>* in the 14 days before it and *Expired* after. A new *Keyring key to rotate* activity is recorded once per date, 14 days before (or as soon as a past date is set), that notification channels can subscribe to.
- The SSH keys tab of a server says whether it also accepts passwords, and how root may log in (needs root access; no effect on the health).
- The overview reminds the administrators to rotate Elio's SSH key after a year; only the settings said so.
- **Dry run of a key rotation** (Settings → General → key menu → « Simulate a rotation »): checks every server read-only — reachable, Elio's key accepted, `~/.ssh/authorized_keys` writable by the login account — and lists, as a task, the servers where a rotation would fail. Nothing is written on the servers.
- **Reminder to rotate Elio's key** once it is more than a year old, on the settings page, with a link to the dry run.
- **Resume an interrupted rotation**: a rotation whose job was lost (Elio restarted) shows that it has stopped moving and can be resumed; it goes on with the servers not done yet instead of redoing them.
- **"Server fingerprint differs"** in the journal and the notifications (critical), as soon as a server presents another SSH host key than the one Elio knows (a reinstallation, or a machine in between): before, only its acceptance by an administrator was logged. Once per new fingerprint.
- **Changed host keys page** (Fleet → a server's SSH warning → "Review all changed host keys", admins only): every server whose host key changed, with the old and new fingerprints, to trust several new keys at once after a planned reinstall. Elio contacts each checked server again and accepts only the fingerprint shown; each acceptance is logged in the journal.
- The SSH warning of a server shows the type of each key next to its fingerprint and the exact `ssh-keygen -lf` command to read the new one on the server's console.
- **A key of a new type is told apart from a changed key**: when a server presents a key of a type Elio had not pinned (for instance RSA instead of Ed25519), the warning, the journal and the notifications say so. It stays blocked until an administrator accepts it.

#### Firewall and ports

- **firewalld** is read in the server's Firewall tab (zones, services as their ports, rich rules), after ufw and before nftables / iptables.
- **Docker's DOCKER-USER chain** is read and shown in the Firewall tab: Docker's published ports skip ufw and firewalld, so a port published by a container is flagged as such, or marked as filtered by DOCKER-USER rules when the chain has some. Ports published by containers are also taken from the Docker inventory.
- **IPv4 and IPv6 rules apart** in the Firewall tab, with a warning when the firewall filters only IPv4 (ufw with `IPV6=no`, iptables without ip6tables rules, an nftables `ip` table) while the server listens on a public IPv6 address. The firewall prompt carries the family of each rule and the DOCKER-USER rules.
- **Suggested firewall rules**: Elio now knows the address it connects from, as each server sees it. The rules add it when the SSH sources leave it out, so that applying them does not cut Elio off, and the settings offer to add it.
- What the suggested rules would change (ports still reachable, closed, or published by Docker), the rule that closes an unexpected Docker port, and a command to check the exposure in IPv6.
- **IPv6 by group** in the suggested firewall rules: a group can keep it open or block it, whatever the settings say. The ports to keep open in IPv6 can be listed, for a group or in the settings.
- The ports that listen in IPv6 only are marked in the ports and firewall tables.
- **Expected ports per server**, on top of those of its groups, in the server form: a single server can expose a port without opening it for the whole group.
- **Ignore** next to an unexpected port (Firewall tab, operators and admins): adds it to the server's expected ports in one click, logged in the journal, and the health is recomputed at once.
- **Default protocol of a group's expected ports**: a group can say that its ports written without a protocol (`22, 80, 8000-8100`) mean TCP only or UDP only, instead of both. The port summary of a server shows the ports as they are checked (`22/tcp`), and the group form mentions the ranges.

#### Extensions

- **Extensions**: each extension shows how long its last sync took, next to when it ran.
- **Extensions**: *Delete the data* (administrators, confirmed, logged) removes what a turned off extension read from its service (probes, OVHcloud resources, DNS records, Coolify resources); its settings stay, and its next sync counts as a first one (no alert for what is already there).
- **OVHcloud**: a consumer key created for a limited time shows its end date in the settings, and a new activity, *Extension key expiring*, announces it two weeks ahead (once per key; it can be sent by the notification channels).
- **Uptime Kuma**: a monitor can be attached to its server by a **tag** naming it (`server: vm-db1`; the tag name is a setting, `server` by default), before the other rules. Uptime Kuma 2.x only: version 1 does not publish the tags in `/metrics`. Tags now show their value (`server:vmdb1`).
- **Uptime Kuma**: a monitor attached to no server **says why** on the Monitors page: unknown IP, host name not resolved or resolving outside the fleet, rule turned off, no target, detached by hand.
- **Uptime Kuma alerts**: a wait before the alert "monitor down", so that a short outage raises nothing.
- **Coolify**: the vulnerabilities of an image name the resource that runs it, and each resource shows those of its images.
- **Coolify**: the deployment that put a container in place is shown on the container, and the deployments in place stand out.
- **Coolify**: the projects of a server are in the fleet list; the probes name the resource they watch, and the domains no probe checks are listed with the address to add in Uptime Kuma.
- **Manual DNS**: add, change or delete one record without pasting the whole CSV again, and download a source as CSV.
- **Coolify page**: filters by project, environment and state, kept when switching between the kind filters and the search.
- **Coolify tab**: each recent deployment links to its logs in Coolify.
- **Coolify domains watched by Uptime Kuma**: on the Coolify page and tab, a domain checked by a monitor shows it, coloured by its state, with a link to it on the Monitors page.
- **Coolify: databases inside a service** (the PostgreSQL of n8n…) are followed: engine, state, listed with the backups of the server, under the *Databases* filter of the Coolify page, and critical when made public, like a standalone database. Their backups are not given by Coolify's API: the tab says to check them in Coolify.
- **Coolify: teams not connected**: the Coolify page lists the servers of the fleet running Coolify's proxy that no connection attaches (a team or instance not connected yet, or a server Elio did not recognise), with a link to add a connection.
- **Keys page: the last keys scan summed up** (by hand or planned): when, servers read and failed, keys outside the keyring, with a link to the task.
- **Coolify links**: a failed backup, a failed or finished deployment in the journal links to the page to look at in Coolify (the database's backups, the deployment); databases and services get their Coolify page too, not only applications.
- **OVHcloud**: the steps to create the read-only API key are shown on the page while no key is saved, and the rights the key really has are listed after each synchronization (missing ones and those that can write stand out).
- **OVHcloud**: several resources can be attached to a server at once; services outside the fleet come first, with a link to add them; each service, IP block and disabled firewall links to its page in the OVHcloud control panel.
- **OVHcloud**: an alert when the anti-DDoS filters an attack on one of your addresses.
- **Gandi**: the expiry date of the token can be noted, and is reminded before it; each domain links to its page in the Gandi admin.
- **DNS page: search by IP.** Typing an IP in the search lists every name that leads to it, through CNAMEs and whatever the source, instead of every value that merely contains the text.
- **DNS page: attach in bulk.** Operators tick several records and attach their names at once to a server, to no server, or back to the automatic attachment.
- **DNS alerts**: known addresses outside the fleet (a CDN, a partner) that are never reported; an optional alert for a CNAME to a name that does not exist, with its filter on the DNS page; and, next to each alert, how many it would report now.
- **Gandi**: an optional alert when the automatic renewal of a domain is turned off.
- **Technitium DNS: zones not read** are named in the sync summary and listed in the extension settings with the reason: a zone chosen in the settings that the token does not see (a typo, a deleted zone, or no View permission on it), or a zone whose records were refused. Testing the connection also names the chosen zones the token does not see.

#### Journal, runs and automations

- **Journal**: filters by minimum severity and by kind, combined with the category, the server and the search, all kept in the address (a filtered journal can be bookmarked or shared).
- **Journal export** as CSV or JSON for an audit, with the filters and the search of the page (50,000 most recent events at most; the JSON says when it was cut). Cells a spreadsheet would run as formulas are neutralised.
- **A permanent link to each event** (`/journal/<id>`): its time in the list opens a page with its kind, severity, date, author, server, account and key, and a link to the same events.
- **Server journal**: two more filters, *Accesses and keys* (keys given, temporary accesses extended or expired, keys removed, unknown or vanished keys, SSH access lost) and *Deployments* (shown once the server had a Coolify deployment), next to *Notes* and *Events*.
- **Server journal search**: a text (notes, authors, servers, keys, accounts, kinds of event) and a period, like the fleet journal, kept in the address with the filter.
- **Server journal export** as CSV or JSON (its actions menu), with the filter and the search of the tab: its events and its notes on the same columns as the journal export (a note's kind is `server_note`, its Markdown is the summary, its link opens it on the server page).
- **Run again** from a run's page in *Journal → Runs*: on all its servers, or only on the servers that failed (an inventory or keys scan automation is run again as an inventory or keys scan of those servers). Operators for inventories and key scans, admins for automations and key rotation checks; servers already waiting for the same kind of run are left out.
- **Slow servers** of a run flagged ("slow": more than twice the usual duration of the run, at least 10 s), and a *Slowest first* sort of its servers.
- **Filter the runs by kind** (inventory, keys scan, automation…), together with the status filter and the search.
- **Right now**, at the top of the runs: the servers being handled and those that wait for their turn.
- The settings of the automations explain the job queues, with what runs and waits in each.
- The number of servers handled at the same time can be changed in the settings (`ELIO_PARALLEL_LIMIT` stays the default).
- A synchronization of an extension can be started again from its run. Starting a run again also removes its failed jobs from the job queue.
- **Hours for an automation** (*Settings → Automations*): a scheduled run starts only within them, for example the packages inventory from 22:00 to 06:00. *Run now* still works at any time.
- **Leave server groups out of an automation**: it runs on the whole fleet (or its groups) except the servers of the groups unchecked, for example no key scan on the lab.
- **Duration of the runs**: each automation shows how long its last run took and the trend of its last 20 runs.
- **Jobs failing in a loop**: when the same background job fails at least 5 times within an hour, the journal says so, with its last error, and the notifications too. A failed run links to the technical view of the queue for administrators.
- **Data retention in *Settings → General***: how many days the journal keeps its events (until now only `ELIO_ACTIVITY_RETENTION_DAYS`, still used when the field is empty), a longer time for the critical ones, and how long the health history is kept (30 days until now). The page shows the size of the journal.
- **Health charts over 90 days and 1 year**, once the history is kept that long.

#### Notifications

- **Group the notifications by server**: a channel may send one grouped message per type and per server instead of one per type for the whole fleet.
- **Servers affected** at the top of a grouped message ("3 servers affected: web, db, backup"); the signed webhook also gets them (`summary`, `servers`).
- **Signed webhook**: the channel card shows how to check a message (a short Python example next to the signing secret).
- **Mattermost and Rocket.Chat notifications**: a new "Slack-compatible" channel takes the address of an incoming webhook of these services (any HTTPS address) and sends the Slack message format, mentions included.
- **Webhooks on the internal network over plain HTTP**: a generic or Slack-compatible channel may use an `http://` address when the administrator ticks "Allow a plain HTTP address" on it (off by default; Slack and Discord stay HTTPS only).
- **Daily digest**: each channel chooses its hour and time zone, and can skip the days with nothing to report. The digest compares the events and the vulnerabilities that raise an alert with the day before.

#### Accounts and security

- **Backup codes can be downloaded** as a text file when two-factor authentication is turned on or the codes are regenerated.
- **Email when a backup code is used** to sign in (when outgoing emails are set up): date, IP address, codes left, what to do if it was not you.
- **Unlock an account** before the end of its lock: *Settings → Users* shows locked accounts and an *Unlock* action (logged in the journal).
- **Email on a sign in from a new browser**: when email is configured, the owner of an account is told (in their language, with the date, IP address and browser) the first time it signs in from a browser it never used. The browser is recognized by an encrypted cookie; nothing changes on the sign-in page, so it reveals nothing to whoever signs in.
- **Password changed email**: changing a password (My account, a reset by email, a change asked by an administrator) sends an email to the owner of the account, in their language, so a change they did not make is noticed at once. The other sessions and "remember me" cookies of the account are signed out.
- **My account**: change your email, with the current password. When emails are configured, the new address receives a link (valid 24 hours) and the email changes once it is followed while signed in; the current address is warned, and the change can be cancelled until then. Without emails, it changes at once. Every change is logged in the activity ("Email changed").
- **My account**: "My temporary accesses" lists your keys added for a while on servers and not ended yet, each with its server, account and end.
- **Settings → Users**: each account shows when it last did something in Elio, and its menu links to its actions in the Journal.
- **Ask for a new password**: an administrator can ask someone to choose a new password (an account that may have been exposed). Until a password different from the current one is chosen, every page leads to *My account*; the request is logged in the Journal.
- **Invite several people at once** in *Settings → Users*: up to 20 addresses separated by commas, with the same role and language; the addresses that cannot be invited are listed with the reason, the others are invited.
- **Resend an expired invitation in one click**: invitations not accepted in time are listed under the pending ones for 30 days, with their author and expiry; *Resend* emails a new link valid for 7 days (the old link stays invalid).
- **Roles at a glance** in Settings → Users: a table of what the admin, operator and read-only roles can do.

#### Interface

- **⌘K finds CVEs, packages and notes** while you type: a CVE id (or a part of it, `CVE-2024-91`, `2024-91`) lists the fleet's CVEs with their number of servers and opens the CVE page; a package name lists the matching packages, the exact name first; the server notes whose text matches open that server's journal. A last entry searches the text in the journal.
- **Actions in ⌘K** for operators and admins: "Inventory every server" (after a confirmation giving the number of servers) and "Inventory <server>" (type `inventory web`), followed on the runs page.
- **Recent entries first in ⌘K**: the pages, servers and tabs opened lately from it come first, under "Recent" (remembered in the browser only).
- **Pages that keep up**: the counts of the sidebar and the rows of the fleet list follow the inventories without reloading the page, and a message says when a run you started ends, wherever you are.
- Data read more than two days ago stands out on the cards of a server.
- **More contrast**: followed from the system's setting, or chosen in *My account* (texts at 7:1 or more, visible borders), in the light and dark themes.
- **On a phone, the lists are cards**: one per row, each value with its title, instead of a table to scroll sideways.
- Deleting a server, removing a key from every server and deleting the data of an extension ask to type the name first.
- **Sidebar**: the Servers entry counts the unreachable servers in red (the total when there is none), SSH keys counts the temporary accesses under way, and a tooltip says what each count is.

#### Installing and running Elio

- **First start page**: a choice of language (it becomes the language of the installation and of the first admin), a warning when `ELIO_HOST` is missing or is not the address the page is open at (links of the emails and notifications), and the problems that would break Elio right after the setup (missing secret, missing database), from `bin/elio-doctor`.
- **Password strength** shown while typing a new password (first start, invitation, password reset).
- Getting started: two more steps, turning on the automations and setting up a notification channel. An administrator can hide them; an installation already in use does not see them.
- Where a server refuses Elio's key, the command shown suits the account of the server: for an account other than root, the one that gives it sudo comes with it.
- **`bin/elio-doctor`**: checks an installation (secrets, databases and their migrations, encrypted data readable with the keys of `.env`, address, SMTP server without sending anything, vulnerability feeds of the fleet) and says what to fix: `docker compose exec elio bin/elio-doctor`.
- **Docker health check** in the image, on `/up`: `docker compose ps` shows whether Elio answers.
- **`docker-compose.caddy.yml`**: Elio behind Caddy, with a Let's Encrypt certificate renewed automatically.
- **Backups** in the README: the commands to save and restore the database and the `storage` volume.
- **Detailed health on `/up`** for a monitoring tool: with `ELIO_HEALTH_TOKEN` set, `/up` called with `Authorization: Bearer <token>` answers in JSON whether the database answers, a job worker runs and the automations ran lately (with Elio's version), and **503** when one of them fails, so a stopped job worker no longer goes unnoticed. Without the token, `/up` stays as before: 200 as soon as Elio runs, nothing else revealed. The README explains the Uptime Kuma monitor to create for Elio itself.
- **Configuration** in Settings → General: what Elio read from its environment variables (address, HTTPS, emails, limits, feed mirrors), with the checks of `bin/elio-doctor` that need no network. Secret values are never shown, only "set" or "not set"; a mirror URL is shown without its credentials.
- `SMTP_TLS=true`: emails through a server that only speaks SMTPS (port 465), which could not be used. `SMTP_PORT=465` alone turns it on too.

### Changed

#### Overview and health

- **The *To do* list of the overview is now named *To handle***, as on the server page. It shows the 8 most serious items first; "See all" lists the others.
- **Vulnerability actions open the fix commands**: a server's vulnerability reason, and the fleet item when a single server is concerned, open its packages to update, each one with the command to copy.
- The EPSS and CISA KEV files are downloaded again only when they changed.
- The health check runs the apt simulation (pending updates) only when the package database or the package lists changed since the last one, or after 6 hours: it was the costly part of a check that runs every 15 minutes.
- The health charts are averaged in the database (one point per 5 minutes over 24 hours), so the page stays light whatever the collection interval.
- The health history older than 30 days is kept as one line per day (averages and maxima): a year of history takes far less room.
- **Unreachable servers**: a server is declared unreachable (journal and notifications) after two failed checks in a row, not at the first lost connection. A server never seen answering (just added with a wrong port, address being changed) no longer logs "unreachable" or "back online"; its badge still shows the last check.
- **Overview**: a server that does not answer is counted once, with the servers online, no longer among the critical ones too (figures and groups). The recent activity is shorter and comes after the groups.
- Each problem opens the tab where it is handled: a reboot required opens the updates, a clock or a system no longer supported opens its card, whatever tab was read last.
- The notes of a server and of its groups stay open on its overview and are folded on its other tabs.

#### Servers

- The same user on the same host and port can no longer be added twice (the host name's case aside): the form refuses it, and a unique index backs it.
- The import page tells its limits (size and number of servers), lists the `Include` files of an `~/.ssh/config` it did not read, and flags `ProxyJump` / `ProxyCommand` (Elio connects straight to the host).
- **Server page**: a port check or SSH login from the last five minutes (a check, an inventory, a key scan) is shown as is instead of being run again on every visit; the refresh buttons still check at once. A failed SSH login is always checked again.
- **Server page**: a link to a server opens the tab you last opened on it (remembered in this browser for the 50 most recent servers); the *Overview* tab takes you back.
- Without access to Docker (neither root nor the docker group), Packages, Services and Docker now give the same short reason instead of three copies of Docker's error.
- A **private** address (local network, VPN) added to or removed from a server is now in the journal too, not only the public ones.
- Inventorying or scanning the keys of the whole fleet now asks for a confirmation first, with the number of servers and the duration expected after the past runs.
- A server already waiting or being read by an inventory (or a keys scan) is left out of a new one instead of being read twice at the same time; started alone, it leads to the run in progress.
- The services inventory reads the details of the loaded services only (`systemctl show`) instead of every unit file on disk (`systemctl list-unit-files`).
- A failed unit that recovers while others stay failed no longer sends a "new problem" event: only a unit that newly fails does.
- The heavy commands run on the servers (packages, apt simulation, Trivy, Grype, packages of the images) give way to their services: lower processor and disk priority.
- When the addresses of a server change, its DNS records, monitors and hosting resources are attached again within a minute or two, instead of at the next synchronization.
- The tunnel interfaces that are off and have no address are no longer kept in the network inventory.
- The journal of a server loads only the page shown, however old it is.
- ***Commands run by Elio*** says what each command does in the language of the reader, and shows the command itself when you open it.

#### Updates and vulnerabilities

- A fixable vulnerability that CISA lists as **exploited (KEV)** now alerts whatever its severity (critical health reason, “Fixable vulnerability” activity and notification), also when it is added to the KEV after it was found. Alerts set to “Never” stay silent.
- An inventory only looks for the CVEs of the packages that changed since the previous one, instead of matching every package of the server again.
- CVEs that can be fixed, then the most serious ones, are asked first.
- The feeds are **downloaded only when they have changed** (conditional requests with `ETag` / `Last-Modified`): an unchanged Debian or Ubuntu file is not fetched again.
- After a feed update, only the packages whose vulnerabilities changed are matched again on the servers, instead of every package of every server.
- A file that is not one of the expected ones is refused before it is read.

#### Docker

- **No Docker alarm just after a reboot**: for ten minutes after the host booted, containers still starting (restarting while waiting for their database, health check not passed yet) are neither looping, unhealthy nor missing. Elio reads the boot time with the Docker inventory (`/proc/uptime`, read-only).
- The Docker disk usage (`docker system df`, slow on hosts with many images and volumes) is read every 6 hours instead of at every collection; the last figures are kept in between.
- The images of the Docker page show their creation date and size, and sort by CVEs, age or size; an image no container uses names the servers that keep it.
- Registries get fewer requests: the tags of a repository are read once per check, and a full version such as `1.27.3` is checked once a day instead of every 6 hours.
- Without a scanner, Elio matches an image again only after an update of the vulnerability feed of its system, not at every inventory.
- *Settings → Docker*: the CVEs of the images have an alert severity of their own (the one of the servers by default), in place of a switch. A switch turned off becomes “Never”: these CVEs are then no longer notified either.
- **Private Docker registries**: each registry has its own account, added, tested and deleted apart, instead of a text field to fill in again as a whole. The saved ones are kept.

#### SSH keys and accesses

- Adding or removing a key from the server's keys tab now writes, checks and reads the list back **on a single SSH connection** (instead of a second one to reload the list); a key not found after its addition, or still there after its removal, is reported as an error.
- Two changes to the keys of the same server (two people, a request and the expiry of a temporary access) now **wait for each other** instead of rewriting `authorized_keys` at the same time.
- A key rotation opens two connections per server instead of three (the login check and the removal of the old key share the connection opened with the new key), and both hold the server's key lock, so a rotation never rewrites `authorized_keys` at the same time as another change of that server's keys.
- A rotation run only handles the servers it has not done yet: a job started again after a restart no longer redoes every server, and a server added during the rotation gets the new key before the old one is deleted.
- **Regenerating Elio's key** has its own page: what it cuts compared with a rotation, and a two-factor code (or the password) asked again. Every admin gets an email.
- After a regeneration, the settings list the servers that have not accepted the new key yet, with a button to check them; Elio tries those servers less and less often instead of on every pass.

#### Firewall and ports

- The suggested ufw rules are shorter: the ports of one service make one rule (`80,443/tcp`).
- The listen address of each port says what it means: `0.0.0.0` every IPv4 interface, `::` every interface, `127.0.0.1` this machine only.
- **Suggested ufw rules**: without expected ports for the server's groups, every port listening publicly got an "allow" rule, so copying the rules opened a database or an exporter to the whole Internet. Now only SSH, 80 and 443 are allowed; the other public ports are written as commented lines with the reason, and a line at the top invites you to list the expected ports of the group.

#### Extensions

- After an extension sync, the health of a server is computed again only when the reasons raised by the extensions changed for it, instead of for the whole fleet.
- The monitors of a server that go down together make a single event and a single notification, which says when the server itself is unreachable. A monitor is announced back only if it had been announced down.
- **OVHcloud**: one alert per kind of problem on a server (firewall off, missing reverse, wrong reverse), whatever the number of addresses.
- A DNS synchronization only writes what changed: unchanged records keep their row, changed ones are updated in place, the others inserted or deleted.
- **Technitium DNS**: a zone whose records cannot be read no longer fails the whole sync: its previous records are kept (no false "outside the fleet" or "without a DNS name" alerts), and the sync fails only when every zone is refused.

#### Journal, runs and automations

- **Journal**: the same event repeated in a row (same kind, server, author and text) shows once with its count ("× 10"); its earlier times unfold below it.
- Inventories and downloads wait in queues of their own: an expired access is no longer removed after the inventory of a whole fleet.
- **An unreachable server is no longer tried at every pass** by the inventories: after a failed connection, Elio waits about as long as the server has been down (an hour down, next try in an hour, at most a day). A reachability check that sees it answer again, or *Run now*, tries it right away.
- **A new installation collects everything on schedule**: the inventories (system, packages, services and Docker, ports), the reachability check and the key scan are now on by default, next to the health check. Before, they were off: the packages (so the vulnerabilities), Docker, the ports and the keys were only read again when someone asked.
- The health history is purged in batches.

#### Notifications

- The grouping delay of a notification channel is now **any number of minutes** from 0 (send right away) to a day, instead of a fixed list.
- **A failing notification channel backs off**: instead of every notification retrying on its own (dozens of attempts in a few minutes), the channel waits 1, 2, 4… minutes, an hour at most, between attempts; what it could not send waits and leaves as one grouped message once it works again. The card shows the next attempt.
- **A channel failing for a day is turned off**, and a new activity, “Notification channel turned off”, tells the other channels. Turning it back on or changing its destination tries again right away.
- Notifications have their own job queue and pass before the jobs already waiting, such as the inventories of a whole fleet.
- Changing a threshold or an alert of the settings (or of a group) no longer sends one notification per server that changes state: one message per kind of event, a minute later. Each server keeps its events in the journal.
- A notification that was waiting (grouping, channel failing) is not sent if its problem ended meanwhile: server back online, health, Docker, service, container or probe. Nor is the end of a problem the channel was never told about. Security events are always sent.
- The daily digest is sent at 8:00 in the time zone of Elio by default, no longer at 8:00 on the clock of the container (often UTC).

#### Accounts and security

- When two-factor authentication is mandatory for a role, its setup page opens at once (instead of *My account* and a message).
- The sign-in error states the lock rule (10 failed attempts in a row lock an account for 15 minutes), the same for every email; a wrong 2FA code shows the attempts left.
- The 30-minute session expiry after inactivity is now covered by tests (password, second factor, "remember me").
- **Forgot password without an email server**: the sign-in page says that no email server is configured and to ask an administrator, and the reset page sends back there instead of pretending to send a link.
- **Password reset email sent in the background**: the request no longer waits for the SMTP server, and answers in the same time whether the account exists or not.
- **Settings → Users**: *Deactivate* and *Reactivate* are now at the same place, the actions menu of the row.
- Invitations revoked or expired more than 30 days ago are deleted every day (accepted ones are kept).
- The **access denied** page names the role the action needs, and its button goes back to the page you came from (or to the overview).

#### Interface

- After an action, the page stays where you had scrolled.
- A page that follows a run (runs, key rotation, CVE scores) no longer reloads itself while its browser tab is hidden; it catches up as soon as the tab is shown.
- A refused field says why right below it, also to screen readers.
- Without a choice of theme, Elio follows the system when it goes from light to dark while a page is open.
- **The language of a new installation** is the one its first administrator set it up in (it was always English): emails, runs and channels without their own language follow it.
- **Runs and automation results in the reader's language** ("8/8 servers inventoried" showed in English in the French interface of an English installation): the label of a run and the result of the inventories, the reachability check and the key scan are written for each reader. Older runs keep their text.
- **The invitation page** is in the language chosen for the invitation (that of its email and of the account it creates), no longer in the browser's.
- The test suite checks that every translation key named by the code exists, and that every English text is still used; about 75 texts no longer shown anywhere were removed from both languages.

#### Installing and running Elio

- After the first account is created, Elio goes straight to the mandatory two-factor setup, then to the overview and its getting started list once the backup codes are kept (before: My account).
- The Docker image is about 100 MB lighter (296 → 194 MB): no test gems, no Tailwind CSS executable (only needed to build the stylesheet), and no duplicated layer for the files of the non-root user.
- A whole-number variable that cannot be read (`ELIO_PARALLEL_LIMIT`, `ELIO_ACTIVITY_RETENTION_DAYS`, `SMTP_PORT`) now stops Elio at start with a message naming the variable.
- **Kamal**: `config/deploy.yml` now deploys the published image (amd64 and arm64, nothing to build) with a PostgreSQL next to it, waits for `/up` before moving the traffic, and gives a new version three minutes to start. `bin/elio-keys --kamal` creates all its secrets. A [guide](docs/kamal.md) covers the first deployment, updates, rollbacks and backups.

### Deprecated

- The former addresses of the pages renamed in 0.4.0 (`/keys`, `/packages`, `/ovh`, `/activities`, `/tasks`) still redirect to the new ones (`/ssh-keys`, `/updates`, `/hosting`, `/journal`, `/journal/runs`), and will stop doing so two versions from now: update your bookmarks and your links.

### Fixed

#### Overview and health

- **Overview, *To handle***: the fixable vulnerabilities were listed twice, once for the fleet ("110 serious fixable vulnerabilities" with its servers) and again on the line of each server, the same for the Docker images. They now appear once, for the fleet; a server's line shows its other reasons, if any.
- The export entries of the "⋯" menus had lost their look.
- The files a container runtime mounts from the host (`/etc/hosts`, `/etc/resolv.conf`…) are no longer listed as disks: inside a container, the "fullest disk" could be `/etc/hosts`.
- **New problems on a server already to watch are notified**: a server to watch (or critical) that gains another reason — reboot required on top of a full disk, a second disk, a reason that becomes critical — logs a new “to watch” / “critical” event naming only the new problem (“New problem on “web”, still to watch: reboot required”). Before, nothing was logged until the state itself changed. A measure that moves (a disk from 91 to 92 %) is not a new problem; the same applies to the Docker state.
- Ubuntu 26.10 is known, and the ends of support of Ubuntu 22.04 (31 May 2027) and 25.10 (9 July 2026) are the official ones.
- **Repeated alerts**: fixing one of several problems no longer reports the remaining ones as new, and a problem whose count changes (failed services, unexpected ports) is not reported again. Another container, scheduled task or port with a problem is a new one, and is.

#### Servers

- Two lines of an import with the same address no longer cancel the whole import: the second one is shown as a duplicate.
- The import errors (empty, too big, not UTF-8, invalid CSV, too many lines) are translated in the interface language.
- **Fleet list: the table fits its card on a desktop screen.** At 1,400 px wide the last column (refresh and edit) was cut: the notes now take the room left and are shortened (the full text on hover), long addresses too, and the System column shows from 1,536 px.
- The state of a running service was shown in French in the English interface.
- The restart of an LXC or Docker container that shows its host's uptime is now seen, with its own start time.
- A firewall written by `iptables-nft`, or an nftables chain with another name than `input`, is no longer shown as no firewall at all.
- Handling many servers at once no longer runs out of database connections.

#### Updates and vulnerabilities

- **Vulnerabilities page** opened by a client other than a browser (`curl`, a monitoring tool): it answered an error 500.
- **Kernel waiting for a reboot** on the Vulnerabilities tab of a server: when the fixed kernel is already installed but the server still runs the old one, the kernel shows "installed, reboot needed" (with both versions) instead of "not in the repositories yet", and the fix plan and the CVE window ask for a reboot instead of an `apt-get update` and a reinstall that fixed nothing.
- Opening the CVEs of one package from the Vulnerabilities tab no longer switches the remembered view to "By CVE" for good: the package view stays the default until the toggle is used.
- With Elio in English, a few CVEs in a row unknown to Red Hat or CVE.org stopped that provider for the whole run.
- **CVEs of the Docker images on another release than the servers** (a Debian 12 image on a Debian 13 fleet): they waited for the next daily download of the feeds, then for a new Docker inventory (off by default), so they could stay unknown. The release of each image now triggers the download right after the inventory, and the images that waited for it are scanned again as soon as it arrives. A release the feed does not hold (an image older than the Debian tracker) is remembered, so it no longer triggers a download at every inventory.
- An error on one release no longer stops the download of the feeds of the others, and an outdated feed is tried again every hour, not at every check.

#### Docker

- **"Container restarting in a loop" after a reboot**: a container that restarted three times at boot while waiting for its database, then stayed up, was reported as looping (Docker critical, critical notification), and so was any old container after a `docker restart`. A loop is now at least three restarts since the previous collection on a container up for less than two minutes (or in the "restarting" state).
- **Trivy on real images**: its JSON report weighs 60 MB and more for common images (httpd, redis, python), above Elio's limit, so their vulnerabilities stayed unknown while the Docker inventory said "ok". Elio now asks Trivy for one line per CVE with only the fields it keeps (1.3 MB instead of 65 MB for `redis:7.0.11`), and a Docker inventory whose image scans failed is marked partial with the reason.

#### SSH keys and accesses

- **A changed server fingerprint was reported as "SSH access lost: the server refuses Elio's key"** (critical notification), and a closed SSH port showed "Key refused". Only a refused key now marks the access as lost.
- Trusting a new host key that the server no longer presented (or when the server did not answer) removed the old pin, so the next connection accepted any key. The old pin now stays and the server stays blocked.
- Adding or removing a key on several servers goes on when one of them fails, and says which one.
- A key line cut short in an `authorized_keys` file is told apart instead of breaking the page of the keys.
- The rotation of Elio's key no longer waits for a server deleted meanwhile.

#### Extensions

- **Uptime Kuma 1.23 and 2.0 do not publish the uptime** in `/metrics`: the "Uptime 24 h · 30 d" column only showed dashes and the uptime alert could never fire. The column is now hidden when the instance does not publish it, and the setting of the alert says so.
- **Coolify backups**: a database backed up weekly or monthly is no longer reported late a day after its backup; it is late after the time between two of its scheduled backups (plus 2 hours) when that is longer than the setting.
- **Coolify opened by an IP address**: the server that hosts it is attached to the one of the fleet with this address, with its applications and databases, and its own key is no longer reported as left on a server Coolify does not manage.
- **OVHcloud**: two labels of the resources to read were cut (“service”, “AAAA” in French).
- **A disabled DNS extension left its records behind**: the DNS page, the DNS tab of the servers, the attachments, the DNS alerts and the fleet search still used them (the page header no longer listed the source). Only the records of the enabled sources are read now; they are kept and come back when the extension is enabled again.

#### Journal, runs and automations

- The result of an automation run ("8/8 servers inventoried") is now shown in the reader's language on the run page, not in the language of the installation.
- The error of a job that crashed on a server was in French whatever the language.
- **Runs that stayed "in progress"**: a run whose job was lost (a container restarted) is closed within minutes instead of three hours, and one run again no longer lists its servers twice.
- **A daily automation keeps its hour**: it could drift a little later each day, and skip a day when the clocks change. One failing check no longer keeps the others from running.

#### Notifications

- The digest no longer says "Nothing to report" under a list of critical servers or vulnerabilities.
- **Notifications in English with French words** ("Role of ann@example.com: Lecture → Opérateur", "invited (Opérateur)"): roles, durations of temporary access and kinds of OVH services were stored in the language of the person who acted. They are now stored as keys and written in the language of each reader, journal, channel and digest alike. Activities recorded before keep their text.

#### Interface

- **Tables cut on a 1,400 px screen**: the *Run now* buttons of the automations, the read-only column of the roles and the server choice of the probes are visible without scrolling sideways.
- **My account** in English: the state of the two-factor authentication read "false" instead of "Off".
- The French placeholder of the ⌘K search read "key"; it now hints at what can be searched.
- On a phone, the vulnerability settings no longer scroll sideways: the buttons go under the title when there is no room.
- **English texts and formats**: the daily digest wrote its highlights with the French “ : ” and its CVE counts without thousands separators; the Uptime Kuma response times always used a decimal comma; the health chart tooltips over 7 and 30 days put the day before the month in English. Two error messages (custom score provider address, unreadable registry authentication) were only in French.
- An action the role does not allow is explained in the language of the reader.
- The page of a CVE, the packages, the keys left outside the fleet, the thresholds and the forms of the channels fit narrow screens and phones; the settings menu opens on the current page.
- Keyboard and screen readers: the current view and filter are announced, a dangerous confirmation starts on *Cancel*, menus open upwards with the arrow key, and fields repeated in a list have no duplicate id.

#### Installing and running Elio

- The command to install Elio's key on the overview and server pages named the account to log in with twice.
- **Emails through an SMTP relay without credentials** (a local relay, Postfix): every email failed with "SMTP-AUTH requested but missing user name", and "Forgot password" ended on an error page. Without `SMTP_USERNAME`, Elio no longer asks for authentication; an email that cannot be sent is logged and the page answers as usual.
- **Links in the emails of an installation tried over plain HTTP** (`ELIO_FORCE_SSL=false`): the password-reset and invitation links started with `https://` and led nowhere. They now follow the installation: `http://` when HTTPS is not forced.

### Security

- A line of an `authorized_keys` file can no longer pass for a section of the output Elio parses when it reads every account.
- Typing the right password again no longer resets the failed attempts of an account with two-factor authentication: wrong codes keep counting until a code is right, so the lock really limits the guesses of the code.
- **Password reset rate limit per email too**: at most 5 requests per email within 10 minutes, whatever the IP, on top of the 5 per IP.
- **Rotation of the database encryption key**: put the former key in `ACTIVE_RECORD_ENCRYPTION_PREVIOUS_PRIMARY_KEYS`, a new one in `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, then run `bin/rails elio:reencrypt` (procedure in the README, "Security" section).
- **Permissions-Policy** header (no camera, microphone, location, payment or device API on any page); HSTS documented (sent only when HTTPS is forced).
- **Content Security Policy violation reports** go to Elio itself (`/csp-reports`, rate-limited) and are written to the log; never to an external service.
- Administrators see a notice, which they can hide, when Elio is reached over plain HTTP in production.
- A test checks that the lists of users, extensions, servers and SSH keys never decrypt a secret.
- **Ruby 3.4.13** (3.4.12 has a critical remote code execution vulnerability, CVE-2026-132825) and updates of the gems with a known vulnerability: puma, rack, websocket-driver, websocket-extensions, net-ssh, action_text-trix, addressable, crass, rubyzip, bootsnap, kamal and rdoc.
- **What a server answers** is limited in size, cannot pass for a section of the output Elio parses, and the identifiers of its scans are checked. Each server scans its own images: a result is no longer copied from one server to another.
- With root, the `.ssh` folder of another account is created as that account, or by root only where nobody else can write.
- Checking a password or a two-factor code is also limited per user, the link of a password reset is never stored with the job that sends it, and giving an extension a new address asks for its secret again.
- Only an administrator can forget the fingerprint of a server that changed.

## [0.5.0-beta] — 2026-11-14

### Upgrading from 0.4.1-beta

- Three migrations (extension connections, Coolify resources, the owner of a keyring key), run on start as usual. The health of every server is computed again after the upgrade (new reasons: failed units named, Coolify).
- New commands that write, only when you add a key to another account than Elio's (they need root): `keys.append_to_account` and `keys.replace_in_account`. With `keys.read_accounts` and `keys.remove_from_account`, they now read and write the file **as that account** through `runuser` (util-linux, present on Debian and Ubuntu); see *Security* below. Nothing changes for Elio's own account.

### Added

- **Coolify extension** (read-only API tokens): the servers of each Coolify team and what runs on them (applications, services, databases, with their project, environment, domains and state), attached to the servers of the fleet. A Coolify token sees one team only: add one connection per team, for as many instances as needed. The connection test warns about a token that can read secrets.
  - **On the server page**: a Coolify tab on the servers Coolify manages (whether Coolify reaches the server, its Docker version and proxy, then each application, service and database with its project, domains, deployed version and state), and a **Coolify page** listing every resource of every team, what needs attention first. In the Docker tab, a container created by Coolify shows the name of its resource and project instead of its generated name.
  - **Deployments**: the last ones of each application (status, commit, message, how it started), in the server's journal as they end; each application links to its page in Coolify.
  - **Database backups**: the schedules, the last successful backup and the last 14 runs; a new failure is logged in the journal and can be notified.
  - **Health reasons** (each can be turned off in the extension): a server Coolify can no longer reach or use (critical), a resource stopped or unhealthy (except one stopped for more than 30 days, probably on purpose), a failed last deployment, a failed backup, none successful for too long (26 hours by default) or none scheduled, a database made public (critical), a domain whose DNS points to another server or has no record (with a DNS extension), a Coolify SSH key on a server Coolify does not manage, and, if chosen, an application without a health check.
  - **Ports, keys and prompts**: a port published by a Coolify container shows its resource on the Firewall tab, the Ports page and in the firewall prompt; the keys Coolify connects with are named in the keys tab and no longer counted as outside the keyring; the "monitors to create" prompt lists the domains Coolify serves, with their health check and the Uptime Kuma monitor that already watches each one.
- **Extensions with several connections**: an extension can now read several accounts or instances, each with its own address, token and sync state, listed and tested one by one in its settings (used by Coolify and by the manual DNS sources).
- **Manual DNS sources**: a new extension, *Manual DNS*, for a DNS that has no extension. Each source has a name and its records pasted as CSV (`name,type,value[,ttl]`, optional header, `,` `;` or tab; A, AAAA and CNAME). *Preview* shows what will be read and every refused line with its reason, without saving. Each save replaces the source's records, attached to the servers and checked like those of OVHcloud, Technitium or Gandi (DNS page and tab, conflicts between sources, alerts); deleting a source deletes its records. Changes are logged in the journal.
- **Add a key to any Unix account**: the "Add a key" dialog of a server lets you choose the account: Elio's own (the default), one Elio already read, or another existing account typed in. Another account needs root (or passwordless sudo); its `~/.ssh` and `authorized_keys` are created if missing (700 / 600). Elio never creates an account and never writes through a link nor in a file the account does not own. Temporary accesses work the same way and expire on that account. The keyring key page can add a key to an account of several servers at once.
- **My SSH keys**: on *My account*, each user says which keys of the keyring are theirs (a person's key nobody owns yet), or that one is not. An administrator can also choose the owner on the key's form; the key's page shows it. Logged in the journal.
- **Add my key temporarily**: a button in the server page header (operators) adds one of your keys to an account of the server for a limited time, one hour by default. While it is there, the button says until when, and lets you extend it or remove it now. Without a key of yours, it leads to *My SSH keys*.
- **Search in the Journal**: a search field on both tabs (Events and Runs), sent while typing, with a period (from / to). Events are found by server, key, user, Unix account, what they mention (service, package, CVE, container…) or their kind ("key added", accents ignored); runs by their label, author, servers and messages. It combines with the existing filters and stays in the links and the pagination.

### Changed

- **Failed services named**: the health reason names the failed units ("nginx, mnt-backup.mount and php-fpm failed", then "and 2 others" beyond three) instead of "3 services failed", on the server page, the dashboard and in the notifications.
- **Services tab**: each failed unit says since when it failed, and the failed units that are not services (mounts, sockets…) or that failed after the last services inventory are listed too (seen by the health reading, which runs more often). The tab's count includes them.
- **README in French**: the Coolify section, until now in the English README only.

### Fixed

- **Servers that are containers** (an LXC on Proxmox): their `eth0` is a veth, and it was left out of the network inventory with the host side of the veth pairs. The server had no address, so nothing could be attached to it by IP (Uptime Kuma, OVHcloud, DNS, Coolify). It is now kept as the server's ethernet card.
- **Docker tab**: a container that is not part of a Compose project showed "<no value> · <no value>" under its name on Docker 26 (what Docker prints for a missing label). Nothing is shown any more.

### Security

- **Keys of another account written as that account**: the `authorized_keys` of an account other than Elio's is now read and written as that account (`runuser`); root only finds it. Before, root removed a key from it (and read it) after checking it was not a link: in between, the account could have replaced its file by a link to a system file. Elio's own account was never concerned.

## [0.4.1-beta] — 2026-11-08

Three fixes after 0.4.0-beta: Docker older than 20.10, the OVHcloud firewall warning for IPv6 blocks, and the Network card of the server page.

### Upgrading from 0.4.0-beta

- No migration. The health of every server is recomputed at the first automation tick, which removes the "OVH network firewall disabled" warnings of IPv6 blocks.
- One command on the servers changes: the `docker ps` format no longer asks for `{{.State}}` (the state is read from `{{.Status}}`). Nothing to change if you did not override it in `config/ssh_commands.yml`.

### Changed

- **Server page, Network card**: the scope of each address is an icon (a globe for public, a lock for private), with its meaning on hover, so the card no longer overflows with long IPv6 addresses; long addresses wrap.
- **VPN interfaces** are shown as "VPN" (WireGuard, OpenVPN and other tun / tap interfaces, IP tunnels), the exact kind on hover; the Uptime Kuma probes say "via 10.8.0.100 · wg0 (VPN)".

### Fixed

- **Services**: the containers of a server running Docker older than 20.10 (e.g. 19.03) are read again instead of "Docker containers unreadable: Template parsing error … can't evaluate field State". Their state now comes from the status that every Docker version prints.
- **OVHcloud**: the "OVH network firewall disabled" health warning no longer shows for IPv6 blocks. OVHcloud has no network firewall for IPv6, so these blocks always came back without one; the health of every server is computed again after the upgrade, so the warning goes away by itself. The ports reachable in IPv6 are still reported by the optional "IPv6 not covered" warning.

## [0.4.0-beta] — 2026-11-08

A new interface, the same on every page, and Docker with a state of its own. From this version on, versions are numbered 0.4.0-beta, 0.5.0-beta… (a fix: 0.4.1-beta); the beta ends with 1.0.0.

### Upgrading from 0.1.0-beta.4.1

- Migrations run at start-up. The health of every server is recomputed at the first automation tick: the Docker reasons leave the health and become the Docker state. Notification channels that received the health changes also receive the Docker changes.
- Pages and menus are renamed (Fleet → Servers, Packages → Updates, Keyring → SSH keys, OVHcloud → Hosting, Activity and Tasks → Journal) and have new addresses: `/ssh-keys`, `/updates`, `/hosting`, `/journal`, `/journal/runs`. The former addresses (`/keys`, `/packages`, `/ovh`, `/activities`, `/tasks`) redirect to them, so bookmarks and links in past notifications keep working.
- Server page: the former tabs redirect (`?tab=ports` → Firewall, `?tab=notes` and `?tab=history` → Journal, `?tab=ovh` → the Hosting card of the overview).
- No new command on the servers.

### Added

- **Docker has its own state, apart from the server's health.** A server whose packages are up to date is no longer "to watch" because of its Docker images: unhealthy or looping containers make Docker critical; serious fixable CVEs in the images and images to update make it "to watch". The whale shows next to the health badge (red or orange with the number of Docker problems, grey when Docker is fine), on the server page and in the server list (filters "Docker to watch", "Docker critical"). Each change is logged and can be notified ("Docker to watch", "Docker in critical state", "Docker healthy again").
- Settings → Docker: an alert for the **vulnerabilities of the images** (on by default, same severity as the server's vulnerabilities).
- **Design system**: shared components for every page (page header with a "⋯" menu, clickable tiles, one-line filters, tabs, panels, "to handle" lists, journal entries, empty states, form sections, a single Save bar). The `/design` page (outside production) shows each of them with its rule; a system test checks the rules on every main page (one title, at most one primary action, no sideways scroll at 1024 and 1280 px).

### Changed

- **Sidebar in blocks**: Overview and Servers; "Across the fleet" (Vulnerabilities, Updates, Docker, Ports, Scheduled tasks); "Access" (SSH keys); "Extensions" (Probes, DNS, Hosting, only those enabled); Journal and Settings at the bottom. A count is coloured only when something needs attention. Server groups left the sidebar: they are a filter of the server list.
- **Overview**: the tiles open the matching list; "To handle" is grouped by gravity (Docker included), each line naming its action ("See the disks", "Test the connection", "See the fixes"…) and the servers concerned; on the right, the recent activity, the groups and their servers to handle, the temporary accesses while there are some. An empty fleet shows only the getting started guide.
- **Server list**: one line of filters (search, group, system, state chips with their count), clickable tiles, the group under the name, no probe column, long notes cut with the full text on hover; the fleet actions (inventory, key scan, import, groups) in the "⋯" menu.
- **Server page**: a compact overview (the machine, its addresses and its hosting on the left; what to handle, each reason with its action, and the health with 24-hour trends on the right); port, SSH and Docker on one line; Delete in the "⋯" menu. **Tabs by function, in the order of the menu**: Overview · Vulnerabilities (system only) · Updates · Services (systemd only) · Docker (Containers, Images and Vulnerabilities sections) · Firewall (with the ports) · Scheduled tasks · SSH keys · Probes (with their source) · DNS · Journal (notes and history on one timeline). The OVHcloud service and IP blocks are in a Hosting card of the overview.
- **Fleet pages** (Vulnerabilities, Updates, Docker, Ports, Scheduled tasks): the common header, tiles that filter, one filter bar, the same tabs. Vulnerabilities in two tabs, Systems and Docker images; the page of a CVE has a breadcrumb. Docker lists the images with fixable CVEs first, with their severity. Updates searches an installed package.
- **Extensions** (Probes, DNS, Hosting), **SSH keys** and **Journal** (events and runs as two tabs) on the same layout; one style of filter chips everywhere.
- **Settings**: a menu on the left, **one Save per page** (a bar that appears when a field changes): General (language, health thresholds, AI instructions together), Automations (every automation at once, as a table), Vulnerabilities (alerts and score colours). Dangerous actions (regenerating Elio's key, deactivating a user…) are in "⋯" menus, behind a confirmation. The role of a user saves when it is changed.
- **Forms, My account and the sign-in pages** use the same header, cards and sections; the sign-in pages show the logo and the version.
- The Docker icon is the Docker whale.

### Fixed

- The table of scheduled tasks fits the page (the state comes first, long schedules wrap, long commands are cut).
- An image without a tag is shown by its short digest (`sha256:` + 12 characters) instead of the whole digest overflowing the next column.
- Hosting without any OVHcloud service says the account has none, instead of "No resource matches".

## [0.1.0-beta.4.1] — 2026-11-07

### Upgrading from 0.1.0-beta.4

- Nothing to do: no migration, no new setting, the same commands on the servers. Replace the image and restart.

### Added

- For contributors: `bin/rails dev:demo` fills a development database with the fictitious fleet of the screenshots (7 servers, inventories, Docker, vulnerabilities, extensions, DNS), to try Elio without servers; it refuses a database that already has servers unless `FORCE=1`.

### Changed

- For contributors: each pull request describes its change in a file of `changelog.d/` instead of editing `CHANGELOG.md`; `bin/changelog` assembles them at release time (see `changelog.d/README.md`).
- Dependencies: `solid_queue` 1.7.1 (more resilient background jobs), `json` 3.1.0, `rack-test` 2.3.0 and small updates.

### Fixed

- **Confirmations**: a confirmation opened right after a cancelled one could take the answer of the cancelled one (the action was then not done).
- **Accents in server outputs**: the outputs of the commands are read as UTF-8 text (bytes that are not UTF-8 are replaced). With the updated `json` gem of this version, an accent in a scheduled task, a file or a message would otherwise have broken the collection of the server.
- **Uptime Kuma 1.x**: the probes were not read at all (Uptime Kuma 1.x gives them no id in `/metrics`); they are now identified by their name. A probe without answer no longer shows a response time of -1 ms.

### Security

- `net-ssh` 7.3.9: host keys marked `@revoked` in a known_hosts file are refused (Elio's own known_hosts file never holds such lines, so no change in practice).

## [0.1.0-beta.4] — 2026-11-06

### Upgrading from 0.1.0-beta.3.1

- Change the image tag to `0.1.0-beta.4` (or pull `beta`) and restart: the migrations run at start (instructions of the prompts, SSH sources, firewall options) and nothing changes until you use the new settings. The first background tick then computes the health of every server again.
- The image is now built on **Debian 13 (trixie) with Ruby 3.4.12** (it was Debian 12.10): same size, nothing to do. Keep the same `.env` (or environment variables) as before.
- The OVHcloud network firewall, its anti-DDoS and the firewall prompt moved from the **OVH** tab to the new **Firewall** tab; the suggested ufw rules moved from the **Ports** tab to it.
- New tab *Settings → Firewall*: the sources allowed to reach SSH (none by default: the suggested rules open SSH to everyone, as before) and two options, off by default.

### Added

- **Gandi extension** (DNS source): the A, AAAA and CNAME records of the domains served by Gandi LiveDNS go into the DNS of the fleet (attached to the servers, common DNS alerts, DNS page and tab), with a personal access token that has read rights only (`GET` only, `Authorization: Bearer`). The domains are listed with their expiry date and auto renewal, with an optional alert when one expires soon. Tested against a fake API built on the examples of the Gandi documentation only (no real account yet).
- **Firewall tab** on the server page: the server's own firewall (ufw, nftables or iptables, with its rules), the OVHcloud network firewall of its OVH IPs (rules, anti-DDoS), the public ports with the verdict of each firewall side by side, the ufw rules to copy and the prompt for an AI. The Ports and OVH tabs link to it.
- **SSH open only to some addresses** in the suggested firewall rules: a named list of sources (*Settings → Firewall*, e.g. "Elio → 203.0.113.5", "Coolify → …"), and each group of servers can choose some of them. The ufw rules then allow SSH only from them (with a reminder that Elio's own address must be among them), the firewall prompt asks to restrict SSH to them, and the Firewall tab says where SSH is open from. Without any source, nothing changes.
- **IPv6 and the OVHcloud network firewall**: it filters only IPv4, so the Firewall tab shows the public ports listening in IPv6 as "Not covered (IPv6)", with a warning, and the prompt says so. Optional health reason (*Settings → Firewall*, off by default).
- **Block all the incoming IPv6** in the suggested ufw rules (option, off by default): the ports are allowed from IPv4 only, so the default policy denies every incoming IPv6 connection.
- **Instructions for the prompts** (*Settings → General → Prompts for an AI*): your own text, added at the end of the prompt, e.g. "For the SSH port, always put the rules last". The firewall prompt now covers the server's firewall, and the OVHcloud one when the extension is on.

### Changed

- After an upgrade, the health of every server is computed again by the first background tick when its rules changed (instead of a migration that could run before the columns it needs).
- **The Docker image is built on Debian 13 (trixie) with Ruby 3.4.12, and takes the Debian security updates at every build.** The previous image (Debian 12.10, never updated) carried 89 CVEs that Debian had fixed (openssl, gnutls28, glibc, pcre2, systemd, pam, libcap2, apt, gnupg2, libgcrypt20…): none is left. The CI fails when a security update is pending in the image, and Dependabot proposes the new base images.

### Fixed

- **Faster vulnerability pages** on a big fleet: the vulnerabilities are aggregated in the database instead of being loaded one by one (by package: 1.4 s → 0.5 s on 69,000 rows; by CVE: 0.26 s → 0.16 s), and the *CVE* tab of the Docker page loads the packages of an image when it is unfolded (1.5 s and 18 MB of HTML → 0.1 s and 72 KB).
- The default section of the extension settings read “Connexion” in the English interface.

## [0.1.0-beta.3.1] — 2026-11-06

A fix for upgrades to 0.1.0-beta.3.

### Upgrading

Change the image tag to `0.1.0-beta.3.1` (or pull `beta`) and restart: a migration converts the health reasons of every server, from the inventory already stored (no SSH). Nothing else to do, from 0.1.0-beta.2 or 0.1.0-beta.3.

### Fixed

- Upgrading from 0.1.0-beta.2: the health reasons of the servers were not converted to the new format (the migration ran before the columns it needed, and failed for every server), so they stayed in French until the next health check. They are now converted by the last migration.

## [0.1.0-beta.3] — 2026-11-06

### Upgrading from 0.1.0-beta.2

- The database migrations run at start, as usual. They move the DNS records of the OVHcloud extension into the new DNS of the fleet, and turn its DNS alerts into the common ones of *Settings → Extensions → DNS*: an alert on in the extension stays on, and the records already reported are not reported again.
- Each notification channel now groups its non-critical notifications over 10 minutes. Set *Group the notifications* to *No* on a channel to keep the previous behaviour.
- To see the SSH keys of every account of a server, Elio needs root (log in as root, or password-less `sudo`); without it, nothing changes.

### Added

- The interface in **English and French**, and any other language by adding a folder of translations (`config/locales/<language>/`). Each user picks a language in My account; otherwise Elio follows the browser, then the default language of the installation (Settings → General: English on a new installation, French on an existing one). Notification channels have their own language, and an invitation is sent in the language chosen for it.

- **Commands to fix a vulnerability**, in the window of a CVE: the `apt-get` command for the installed packages (after `apt-get update` when the server had not seen the fixed version yet, then a reboot for the kernel), or for an image `docker pull` and the `docker compose pull` / `up -d` of the Compose services that use it; “no fix for now” otherwise. From the fleet page, the commands of each server. Elio never runs them.
- **One DNS for the fleet**: the DNS records of the OVHcloud and Technitium extensions are stored together and attached to the servers the same way (a CNAME of one source follows a name of the other; a manual attachment, by name, applies to every source). One DNS page (`/dns`, filter by source) and one DNS tab on the server page, with the source of each record; the OVH tab and the OVHcloud page link to them. A name whose records differ between sources (split horizon) is flagged “differs by source” and can be filtered; ⌘K finds who has a DNS name. The DNS alerts are common to every source, in *Settings → Extensions → DNS*: record pointing outside the fleet (once per name and IP, whatever the source), server without a DNS name (only if no source has one, with groups to ignore), and, optionally, a name that differs between sources. The checkboxes of the two extensions are carried over. The fleet search and ⌘K find a server by one of its DNS names.
- **Technitium DNS extension** (read-only API token): every hour, the A, AAAA and CNAME records of its zones, attached to the servers they point to (by IP, by the name a CNAME points to, or by hand). It adds a DNS tab on each server and a DNS page (records outside the fleet, not attached), plus optional alerts for a record pointing outside the fleet and a server without a DNS name. Uptime Kuma monitors are attached through these names too, and the prompt that proposes monitors lists them. Tried on a real Technitium DNS Server 15.6.
- **Grouped notifications**: on each channel, the activities of one type that occur within 10 minutes (adjustable, or 0 for right away) leave as a single message, e.g. “12 × Fixable vulnerability” with their summaries and a link to the activity page filtered on that type. Critical activities are always sent right away. Grouped messages exist for Slack, Discord, email and webhooks (event `activities`, with every activity in `events`). The waiting messages are kept in the database, so a restart loses nothing.
- **Prompts for an AI assistant**, to copy: on the Probes tab of a server (Uptime Kuma), which monitors to create; on its OVH tab, which rules to set in the OVHcloud network firewall. They are generated from the last inventory (system, addresses, services, containers, ports, existing monitors, the machine's firewall, the network firewall rules), in the reader's language, and contain no key, token or password.
- **Notes on a server** (Notes tab): every role leaves notes in Markdown (tables, code, links), with a preview. Their author edits or deletes them, an admin deletes any. The Markdown is rendered without raw HTML or images, and links open without a referrer. A note is logged as an activity (`server_note_added`, which can be notified).
- **SSH keys of every account**: with root (or sudo without a password), the SSH keys tab of a server lists the keys of every account that has a login shell and an `authorized_keys` file, one section per account, and a key can be removed from any of them (Elio's key stays protected). Keys are still added to Elio's login account. The key scan and the unknown keys cover every account; the activities name the account when it is not the login one.
- Keyring: an **Outside the keyring** tab with every key seen on the fleet that matches no keyring key, grouped by fingerprint, with the servers and accounts where it is and “Add to the keyring”.
- Docker page: a **CVE** tab with the vulnerabilities of the images of the fleet, by image then by package, with the servers and containers that run each image.

- Tasks left “queued” or “running” for more than 3 hours by a job that no longer exists (a killed worker, a reset queue) are finished every 15 minutes: their items fail with “Interrupted: the job no longer exists”. A task whose job still waits or runs is never touched.

### Changed

- Fleet page: the actions (refresh the statuses, inventory or scan the keys of the whole fleet, import servers) are in an **Actions** menu; “Add a server” stays a button.
- Server page: the tabs that don't fit go into a **More** menu (the current tab always stays visible), a drop-down list on a phone, in a new order (Overview, Vulnerabilities, Packages, Services, Docker, Ports, Scheduled tasks, SSH keys, extensions, History).
- The Vulnerabilities tab of a server shows the vulnerabilities of the server itself by default (“53 on the server · 12 in 3 Docker images”); a switch, remembered, adds those of its Docker images. Health, the to-do list, the notifications and the daily digest tell the two apart: serious vulnerabilities in images are a warning, fixed by updating the image.
- Health reasons are stored as translation keys and written in the reader's language; the reasons of an existing installation are computed again at the upgrade.

### Fixed

- Reading the keys of other accounts as root no longer follows a symbolic link nor reads a file the account does not own: a user could otherwise make Elio show (and remove keys from) another account's file, such as root's.
- A notification added while its batch was being sent could be lost; it now opens a new batch.
- The commands to fix a kernel vulnerability no longer include `reboot` in the block to copy (a note says when to reboot).
- Texts left in French in the English interface: “unexpected” ports, “fixable”, the OVH anti-DDoS mode, the sections of the extension settings, the vulnerability counts by severity.

- Signed packages (Secure Boot) were compared with the fixed versions under their own version: `grub-efi-amd64-signed` 1+2.12+9+deb13u2 looked older than grub2's fix 2.12-6, so fixed vulnerabilities were reported, and “not in the repositories yet”. The inventory now reads `Built-Using` and compares the code they sign (grub2, shim, linux, and fwupd-efi — `fwupd-amd64-signed` was wrongly matched with fwupd). Older inventories and the versions offered by apt are converted too.
- Instant searches (Fleet, Packages, Ports, Scheduled tasks, Vulnerabilities, Docker, Probes, OVHcloud, a server's packages and vulnerabilities) no longer lose the characters typed while the results load: only the results are reloaded, the search field keeps its focus.
- The two-factor QR code is black on white with a quiet zone in the dark theme too, so that phones can read it.

## [0.1.0-beta.2] — 2026-11-01

### Fixed

- The Docker image of 0.1.0-beta.1 did not start: production loads all the code at boot, and a file of `lib/` stopped it (`uninitialized constant Elio::Version`). The CI now checks the code loading (`zeitwerk:check`) and starts the built image with PostgreSQL before every release (`bin/smoke-image`).
- Two runs of the same automation could overlap (the run started by the first inventory and one started by hand): two downloads of the vulnerability feeds then replaced the same entries, and one failed. An automation now never runs twice at the same time, "Run now" opens the task already running, and a feed is updated by one download or import at a time.
- `docker-compose.yml`: PostgreSQL is checked over TCP, so that Elio does not start during the first initialization of the database.
- No more Active Storage warning (`image_processing`) when running a command in the image: Elio no longer loads the parts of Rails it does not use.
- A new installation showed no vulnerabilities for a day: the feeds were downloaded at the first start, before any server was added. Now the first inventory of a server on a release that the feeds don't hold yet downloads them at once, and new CVEs get their scores right after, instead of waiting for the next daily (or six-hourly) run.

## [0.1.0-beta.1] — 2026-11-01

The first public version of Elio, the self-hosted fleet manager for Linux servers: agentless, read-only, over SSH. Previously an internal tool named SSHM.

### Fleet and health

- Fleet list and grid, filters by group, system, state, address or host name; overview of what needs attention, most serious first.
- Health of each server: load, memory, swap, disks and inodes, reboot required, failed services, clock sync, pending (security) updates; thresholds in the settings; 30 days of history with 24-hour charts.
- Reachability and SSH checks, host keys pinned on first connection (a change waits for an administrator).
- Server groups (with expected public ports), import from CSV or `~/.ssh/config`.

### Inventory

- System (distribution, kernel, virtualization, end-of-support date), network addresses (WireGuard and other VPNs), host name.
- Packages (dpkg with their source package, snap), searchable across the fleet.
- systemd services; Docker containers grouped by Compose project.
- Docker: container health, restart loops, long-stopped containers, CPU and memory, images (age, size, unused, `latest`), new versions published on the registries (Docker Hub, GHCR, Quay, private ones with read-only tokens).
- Scheduled tasks: crontabs and systemd timers in plain words, failed or late timers.
- Listening ports with their process, service or container; firewall state (ufw, nftables, iptables); suggested ufw rules to copy (never applied).
- Every command run on the servers is in `config/ssh_commands.yml`, read-only except the SSH key ones.

### Vulnerabilities

- CVEs of the packages from the Debian Security Tracker and Ubuntu's OSV data, downloaded every day for the releases of the fleet (or imported by hand on a closed network), matched with the inventory with dpkg's version comparison; the running kernel counts.
- Grouped by package with the update to make, whether the server's repositories already offer it, and the apt command to copy; or listed by CVE, with search.
- Scores from NVD, Red Hat, CVE.org and CISA, or custom providers (JSON API or web page); exploitation from EPSS and CISA KEV; coloured scores; the score gives the severity of the CVEs the distribution did not rate.
- CVE detail: description, score and CVSS vector of each provider, packages and versions, other servers touched.
- Docker images: Trivy or Grype when installed, else the packages of the image matched by Elio.
- Fleet page by package or by CVE; alerts from a chosen severity.

### SSH keys

- Shared keyring (people and machines); add or remove a key on a server, for good or for a limited time (expiring on its own, even if Elio is down); unknown keys detected; keys found on servers added to the keyring in one click.
- Rotation of Elio's own key without downtime.

### Alerts, automation, team

- Activity log; notifications to Slack, Discord, email or signed webhooks, chosen per kind of activity; daily digest.
- Scheduled collections on the whole fleet or per group; background tasks followed live; Mission Control for administrators.
- Extensions, read-only: Uptime Kuma (monitors attached to servers) and OVHcloud (IPs, network firewall, DNS records, services).
- Roles (admin, operator, read-only), invitations, two-factor authentication (mandatory by default for admins and operators), session timeout and lockout, ⌘K search, light and dark themes, French interface.

### Installation

- Docker image `ghcr.io/elio-fleet/elio` (amd64, arm64) and `docker-compose.yml`; Kamal configuration.
- Secrets of an installation from environment variables, generated by `bin/elio-keys`.

### Upgrading from SSHM

- Rename the databases (`sshm_*` → `elio_*`) and the Kamal volume (`sshm_storage` → `elio_storage`); keep `RAILS_MASTER_KEY` if your secrets are in Rails credentials.

### Known limits

- Full inventory for Debian and Ubuntu only; Ubuntu not yet tried on a real server.
- Uptime Kuma and OVHcloud built on recorded API answers, not yet tried on real accounts.
- Image CVEs without Trivy or Grype: Debian and Ubuntu based images only.
- The interface is in French.

[Unreleased]: https://github.com/elio-fleet/elio/compare/v0.7.0-beta...HEAD
[0.7.0-beta]: https://github.com/elio-fleet/elio/compare/v0.6.0-beta...v0.7.0-beta
[0.6.0-beta]: https://github.com/elio-fleet/elio/compare/v0.5.0-beta...v0.6.0-beta
[0.5.0-beta]: https://github.com/elio-fleet/elio/compare/v0.4.1-beta...v0.5.0-beta
[0.4.1-beta]: https://github.com/elio-fleet/elio/compare/v0.4.0-beta...v0.4.1-beta
[0.4.0-beta]: https://github.com/elio-fleet/elio/compare/v0.1.0-beta.4.1...v0.4.0-beta
[0.1.0-beta.4.1]: https://github.com/elio-fleet/elio/compare/v0.1.0-beta.4...v0.1.0-beta.4.1
[0.1.0-beta.4]: https://github.com/elio-fleet/elio/compare/v0.1.0-beta.3.1...v0.1.0-beta.4
[0.1.0-beta.3.1]: https://github.com/elio-fleet/elio/compare/v0.1.0-beta.3...v0.1.0-beta.3.1
[0.1.0-beta.3]: https://github.com/elio-fleet/elio/compare/v0.1.0-beta.2...v0.1.0-beta.3
[0.1.0-beta.2]: https://github.com/elio-fleet/elio/releases/tag/v0.1.0-beta.2
[0.1.0-beta.1]: https://github.com/elio-fleet/elio/releases/tag/v0.1.0-beta.1
