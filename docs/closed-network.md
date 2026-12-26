# Elio in a closed network

Elio needs no Internet access to watch servers: it only talks to them over SSH. What it normally downloads are the lists of vulnerabilities and the scores of the CVEs. Without Internet, give them to it in one of these two ways.

## With an internal mirror (updated every day)

Copy the files on a web server that Elio reaches over **HTTPS**, then set their addresses and restart Elio:

| Variable | File to copy |
|---|---|
| `ELIO_DEBIAN_TRACKER_URL` | `https://security-tracker.debian.org/tracker/data/json` |
| `ELIO_UBUNTU_OSV_URL` | `https://osv-vulnerabilities.storage.googleapis.com/%{ecosystem}/all.zip`, one per release: `Ubuntu:24.04:LTS`, `Ubuntu:22.04:LTS`… Keep `%{ecosystem}` in your address: Elio replaces it, URL-encoded (`Ubuntu%3A24.04%3ALTS`). |
| `ELIO_EPSS_URL` | `https://epss.empiricalsecurity.com/epss_scores-current.csv.gz` |
| `ELIO_KEV_URL` | `https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json` |
| `ELIO_NVD_FEED_URL` | `https://nvd.nist.gov/feeds/json/cve/2.0/nvdcve-2.0-%{name}.json.gz`, one per year (`2026`, `2025`…) and `modified`. Keep `%{name}` in your address. |

Only the files of your fleet are needed: no Ubuntu server, no Ubuntu file.

The certificate of the mirror must be known by the container. For a private authority, mount its bundle and set `SSL_CERT_FILE` to its path.

`bin/elio-doctor` tells whether the Debian and Ubuntu addresses answer.

## By hand (no mirror)

1. In **Settings → Automations**, turn off *Vulnerabilities update* and *CVE severity scores*: they would fail at each run.
2. On a computer with Internet access, download the files of the table above.
3. In **Settings → Vulnerabilities → Import a file by hand**, send them one after the other. Elio recognizes each one from its content and shows its date. The Debian and Ubuntu files first: the scores are only kept for the CVEs of your fleet.
4. Start again regularly. After 3 days without an import, Elio reports that the vulnerabilities may be out of date.

A file already on an internal server can also be read from its address, without going through your computer.

## In both cases

- In **Settings → Vulnerabilities**, turn off **Red Hat** and **CVE.org**: they are asked CVE by CVE on the Internet and have no file to import. The CVE page asks the enabled providers too.
- The check of **new versions of Docker images** asks the registries. Turn off its automation in **Settings → Automations**, or keep it if your images come from an internal registry.
- The NVD API is asked for the years with few CVEs on the fleet: importing the files of those years by hand gives their scores.

Nothing else leaves Elio, except the notifications and extensions you set up yourself.
