<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/logo-dark.svg">
    <img src="docs/brand/logo-light.svg" alt="Elio" height="64">
  </picture>
</p>

<p align="center">
  <strong>Le gestionnaire auto-hébergé de votre parc de serveurs Linux.</strong><br>
  Santé, inventaire, vulnérabilités, Docker et clés SSH — sans agent, en lecture seule, par SSH.
</p>

<p align="center">
  <a href="https://github.com/elio-fleet/elio/actions/workflows/ci.yml"><img src="https://github.com/elio-fleet/elio/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/elio-fleet/elio/releases"><img src="https://img.shields.io/github/v/release/elio-fleet/elio?include_prereleases&label=version" alt="Version"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-AGPL--3.0-blue" alt="Licence : AGPL-3.0"></a>
  <a href="https://github.com/elio-fleet/elio/pkgs/container/elio"><img src="https://img.shields.io/badge/image-ghcr.io%2Felio--fleet%2Felio-4f46e5" alt="Image Docker"></a>
</p>

<p align="center">
  <a href="https://elio-fleet.github.io/elio/fr/">Site</a> ·
  <a href="#démarrage-rapide">Démarrage rapide</a> ·
  <a href="#fonctionnalités">Fonctionnalités</a> ·
  <a href="#extensions">Extensions</a> ·
  <a href="#sécurité">Sécurité</a> ·
  <a href="README.md">English</a>
</p>

![Le parc dans Elio](docs/screenshots/fr/fleet.png)

Elio suit un parc de serveurs Debian et Ubuntu depuis un seul endroit : lesquels vont bien, ce qui tourne dessus, quels paquets sont vulnérables et comment les corriger, qui a une clé SSH dessus. Rien à installer sur les serveurs : Elio s'y connecte avec sa propre clé SSH et lance une courte liste de **commandes en lecture seule**, toutes écrites dans un seul fichier à relire — [`config/ssh_commands.yml`](config/ssh_commands.yml).

> **Bêta.** Elio est jeune (`v0.7.0-beta`). Il tourne sur de vrais serveurs, mais attendez-vous à quelques aspérités, et lisez les [limites connues](#limites-connues).

## Fonctionnalités

| | |
|---|---|
| **Santé** | Charge, mémoire, swap, disques et inodes, redémarrage requis, unités en échec (par leur nom, depuis quand), horloge, mises à jour en attente (et listes de paquets que plus rien n'actualise), processus tués faute de mémoire — avec vos seuils (par groupe ou par serveur au besoin, après quelques minutes au-delà si vous le souhaitez) et un historique de 30 jours ou plus, sur des courbes qui marquent les redémarrages et les déploiements, jusqu'à un an. Un problème connu peut être marqué **vu pour un temps ou ignoré**, avec une note. |
| **Inventaire** | Système et date de fin de support (annoncée 6 et 3 mois avant), adresses réseau (WireGuard compris), paquets (dpkg, snap), services systemd, **Docker** (conteneurs, images, projets Compose), **tâches planifiées** (cron, timers systemd), ports en écoute, et un onglet **Firewall** : le firewall du serveur (ufw, firewalld, nftables, iptables) et celui d'OVHcloud côte à côte pour chaque port public, avec des règles ufw à copier — SSH ouvert seulement aux sources que vous listez, IPv6 entrant bloqué si vous le voulez. |
| **Vulnérabilités** | Les CVE de chaque paquet, d'après le Debian Security Tracker et les données OSV d'Ubuntu, rapprochées de l'inventaire — aucune commande de plus sur les serveurs ; les paquets signés (grub, shim, noyau, fwupd) comparés au code qu'ils signent. Regroupées **par paquet, avec la mise à jour à faire**, celles du serveur à part de celles de ses images Docker, et **les commandes pour corriger une CVE** (`apt-get install --only-upgrade …`, ou `docker compose pull` et `up -d` pour une image), et sur chaque serveur un **plan de correction** : tous les paquets en une commande, puis étape par étape, le plus grave d'abord (paquets du système, chaque projet Compose, chaque image) — à copier, jamais lancées par Elio. Notes de NVD, Red Hat et CVE.org (ou de vos propres fournisseurs), exploitation d'après EPSS et le catalogue CISA KEV. La page du parc filtre par serveur et groupe, gravité, CVE exploitées (KEV) ou EPSS, et **s'exporte en CSV ou JSON** pour un audit. |
| **Docker** | Conteneurs en mauvaise santé ou qui redémarrent en boucle, **conteneurs attendus** (listés sur le serveur) arrêtés ou absents, sans alerte pendant que les conteneurs démarrent juste après un redémarrage, un **état Docker** par serveur, à part de sa santé, ce que chaque conteneur atteint de l'hôte : **conteneurs privilégiés et socket Docker monté** signalés, volumes, réseaux, ports publiés et leur exposition (toutes les interfaces ou local seulement), images par serveur, **nouvelles versions publiées sur les registres** (Docker Hub, GHCR, Quay, registres privés : un tag republié, et pour une version figée comme `redis:7.0.11` le dernier correctif de sa série et la plus récente de son majeur), vulnérabilités des images (Trivy ou Grype s'ils sont installés, sinon le rapprochement d'Elio) dans un onglet **CVE** : par image, avec les serveurs et conteneurs qui l'utilisent et la commande qui la met à jour sur chacun. La page Docker liste aussi **tous les conteneurs du parc** (à surveiller, root sur l'hôte, ports publics), trie les images par CVE, ancienneté ou taille, et montre les **images inutilisées et la place à récupérer** sur chaque serveur. |
| **Clés SSH** | Un trousseau commun (personnes et machines ; **clés faibles** signalées, une **date d'expiration** avec un rappel de renouvellement), des clés ajoutées ou retirées d'un serveur en un clic — sur le compte d'Elio ou, avec root, **n'importe quel compte** —, des **accès temporaires** qui expirent tout seuls (prolongés en un clic, un rappel avant la fin, un historique par serveur), **« Ajouter ma clé »** : votre propre clé sur un serveur pour une heure en un clic, **les clés de tous les comptes** d'un serveur (avec root), les clés inconnues signalées (tout de suite sur un compte root) et réunies dans une liste **Hors trousseau**, où chacune s'ajoute au trousseau en un clic ou est **tolérée avec une raison**, la rotation de la clé d'Elio sans coupure. |
| **Alertes** | Ce qui demande votre attention, par gravité, sur la vue d'ensemble, chacun avec quoi faire ; un **journal des événements avec une recherche** (texte, période, gravité, type ; un lien par événement ; export CSV / JSON pour un audit) ; notifications Slack, Discord, Mattermost ou Rocket.Chat, email ou webhook signé (HTTP simple autorisé par canal pour un service interne), regroupées par type, et par serveur si besoin, sur un délai au choix (les critiques tout de suite), non envoyées si le problème a pris fin entre-temps ; résumé quotidien à l'heure de votre choix. |
| **Automatisations** | Chaque collecte tourne à la fréquence et aux heures voulues, sur tout le parc ou par groupe (en laissant de côté certains groupes si besoin), suivie en direct dans l'onglet *Exécutions* du *Journal*. |
| **Extensions** | **Uptime Kuma** (sondes rattachées à chaque serveur), **OVHcloud** (IP, firewall réseau, enregistrements DNS, services), **Technitium DNS** (zones et enregistrements), **Gandi** (enregistrements LiveDNS, domaines et leur expiration), **Coolify** (ce qu'il fait tourner sur chaque serveur, déploiements, sauvegardes ; une connexion par équipe) et des **sources DNS manuelles** (enregistrements collés en CSV), en lecture seule, avec **un DNS du parc** et des **prompts pour une IA** (sondes à créer, règles de firewall) qui se terminent par vos propres consignes. |
| **Assistant IA** | Un assistant (Claude Code…) peut **interroger le parc** par le Model Context Protocol : en lecture seule, désactivé par défaut, avec un jeton par personne et les catégories de votre choix — voir [Assistants IA](#assistants-ia). |
| **Équipe** | Rôles (admin, opérateur, lecture), invitations, double authentification obligatoire, **des notes sur chaque serveur** (Markdown) dans son journal, recherche ⌘K partout, thèmes clair et sombre, la même mise en page partout (un seul Enregistrer par page de paramètres, les actions dangereuses derrière un menu et une confirmation). |

| | |
|:---:|:---:|
| ![Vulnérabilités par paquet](docs/screenshots/fr/vulnerabilities-by-package.png) | ![Une CVE en détail](docs/screenshots/fr/vulnerability-detail.png) |
| **Vulnérabilités par paquet**, avec la mise à jour à faire | **Une CVE en détail** : notes par fournisseur (demandées tout de suite si elles manquent), vecteur CVSS en clair, avis Debian / Ubuntu et correctifs |
| ![Un serveur](docs/screenshots/fr/server.png) | ![Docker](docs/screenshots/fr/docker.png) |
| **Un serveur** : santé, courbes sur 24 h, système | **Docker** : conteneurs, images, mises à jour, CVE |
| ![Vue d'ensemble](docs/screenshots/fr/overview.png) | ![Thème sombre](docs/screenshots/fr/fleet-dark.png) |
| **Ce qui est à traiter**, le plus grave d'abord | **Thème sombre** |
| ![Clés SSH de tous les comptes](docs/screenshots/fr/ssh-keys.png) | ![Notes](docs/screenshots/fr/notes.png) |
| **Clés SSH** de tous les comptes d'un serveur | **Journal** d'un serveur : les notes de l'équipe et son historique |
| ![Sondes Uptime Kuma](docs/screenshots/fr/uptime-kuma-monitors.png) | ![OVHcloud](docs/screenshots/fr/ovh.png) |
| **Sondes** : les sondes Uptime Kuma rattachées à chaque serveur | **Hébergement** : le service OVHcloud, les IP et reverse d'un serveur |
| ![DNS du parc](docs/screenshots/fr/dns.png) | ![CVE des images Docker](docs/screenshots/fr/docker-cves.png) |
| **DNS du parc** : OVHcloud, Technitium, Gandi et les sources manuelles ensemble | **CVE des images Docker**, par image |
| ![Onglet Coolify](docs/screenshots/fr/coolify.png) | ![Recherche dans le Journal](docs/screenshots/fr/journal-search.png) |
| **Coolify** : ressources, déploiements et sauvegardes d'un serveur | **Recherche dans le Journal** : texte et période |
| ![Onglet Firewall](docs/screenshots/fr/firewall.png) | ![Réglages du firewall](docs/screenshots/fr/firewall-settings.png) |
| **Firewall** : celui du serveur et celui d'OVH, port par port, IPv6 compris | **Règles proposées** : sources SSH, IPv6 entrant |
| ![Conteneurs du parc](docs/screenshots/fr/docker-containers.png) | ![Commandes lancées par Elio](docs/screenshots/fr/server-commands.png) |
| **Tous les conteneurs du parc** : root sur l'hôte, ports publics | **Commandes lancées par Elio** sur un serveur, mot pour mot |
| ![Réglages de l'assistant IA](docs/screenshots/fr/assistant.png) | ![Appels des assistants](docs/screenshots/fr/assistant-calls.png) |
| **Assistant IA** : désactivé par défaut, vous choisissez ce qu'il peut lire | **Appels des assistants** : qui a demandé quoi, et quand |

L'interface existe en **anglais et en français**. Chaque utilisateur choisit sa langue dans *Mon compte* ; sinon Elio suit le navigateur, puis la langue par défaut de l'installation (*Paramètres → Général*). Les canaux de notification et les invitations ont leur propre langue. Ajouter une langue, c'est ajouter un dossier de traductions : voir [CONTRIBUTING.md](CONTRIBUTING.md#translating-elio).

## Démarrage rapide

Avec Docker :

```sh
mkdir elio && cd elio
curl -fsSLO https://raw.githubusercontent.com/elio-fleet/elio/main/docker-compose.yml
docker run --rm ghcr.io/elio-fleet/elio:beta bin/elio-keys > .env    # les secrets de votre installation
echo "ELIO_DATABASE_PASSWORD=$(openssl rand -hex 24)" >> .env
docker compose up -d
```

Ouvrez <http://localhost:8080> et créez le premier compte : c'est l'administrateur. Puis, dans *Paramètres → Général*, générez la clé SSH d'Elio, ajoutez-la au `~/.ssh/authorized_keys` d'un serveur, et ajoutez le serveur.

**Gardez `.env` en lieu sûr** : sans ses clés, les données chiffrées (clé SSH d'Elio, clés d'API, webhooks) ne peuvent plus être relues.

## Installation en production

Elio est une application Rails avec PostgreSQL. Placez-la derrière un reverse proxy en HTTPS (Caddy, Traefik, nginx).

- **Docker Compose** : le [`docker-compose.yml`](docker-compose.yml) ci-dessus. Derrière votre proxy HTTPS, définissez `ELIO_HOST` (votre domaine) et retirez `ELIO_FORCE_SSL: "false"`.
- **Docker Compose avec Caddy** : [`docker-compose.caddy.yml`](docker-compose.caddy.yml) ajoute Caddy devant Elio, avec un certificat Let's Encrypt qu'il renouvelle tout seul. Faites pointer votre domaine vers la machine, ouvrez ses ports 80 et 443, mettez `ELIO_HOST=<votre domaine>` dans `.env`, puis `docker compose -f docker-compose.yml -f docker-compose.caddy.yml up -d`.
- **Kamal** : [`config/deploy.yml`](config/deploy.yml) déploie l'image publiée avec son PostgreSQL et le HTTPS (Let's Encrypt) : voir le [guide](docs/kamal.md) (en anglais) pour le premier déploiement, les mises à jour et le retour arrière.
- **Mises à jour** : récupérez la nouvelle image (`docker compose pull && docker compose up -d`) ; les migrations se lancent au démarrage.
- **État** : l'image a un contrôle de santé Docker sur `/up` (`docker compose ps` affiche *healthy*). Quand quelque chose ne marche pas, `docker compose exec elio bin/elio-doctor` vérifie les secrets, les bases, les données chiffrées, l'adresse, le serveur SMTP (sans rien envoyer) et les bases de vulnérabilités, et dit quoi corriger (`--offline` : ni le serveur SMTP ni les bases de vulnérabilités).
- **Surveiller Elio lui-même** : `/up` répond 200 dès qu'Elio tourne, et ne dit rien d'autre. Pour en savoir plus, définissez `ELIO_HEALTH_TOKEN` (une longue valeur aléatoire, par exemple `openssl rand -hex 32`) : `/up` avec l'en-tête `Authorization: Bearer <jeton>` répond alors en JSON si la base répond, si un processus de tâches tourne et si les automatisations sont passées dans les 5 dernières minutes, avec la version d'Elio ; **503** si l'un d'eux échoue, 401 avec un mauvais jeton. Dans Uptime Kuma : une sonde *HTTP(s)* sur `https://<votre domaine>/up`, avec `{"Authorization": "Bearer <jeton>"}` dans *En-têtes* (sans jeton, la sonde voit seulement si Elio répond).

### Sauvegardes

À garder : la base `elio_production`, le volume `storage` (les empreintes des serveurs) et **`.env`** (sans ses clés, les données chiffrées ne peuvent plus être relues : rangez-le à part des sauvegardes). Les trois autres bases (cache, tâches, mises à jour en direct) sont recréées au démarrage. Depuis le dossier du `docker-compose.yml` :

```sh
docker compose exec -T db pg_dump -U elio -Fc elio_production > elio_production.dump
docker compose exec -T elio tar czf - -C /rails storage > elio-storage.tgz
```

Pour restaurer, sur une nouvelle installation avec le même `.env` :

```sh
docker compose up -d --wait db
docker compose exec -T db pg_restore -U elio -d postgres --create --clean --if-exists < elio_production.dump
docker compose run --rm --no-deps -T elio tar xzf - -C /rails < elio-storage.tgz
docker compose up -d
```

`--clean` remplace la base si elle existe. Ensuite, `docker compose exec elio bin/elio-doctor` doit dire que les données chiffrées se déchiffrent.

### Configuration

| Variable | |
|---|---|
| `SECRET_KEY_BASE`, `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`, `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY`, `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` | Secrets de l'installation, affichés par `bin/elio-keys`. **Obligatoires.** (Une installation qui les garde dans les credentials Rails définit `RAILS_MASTER_KEY` à la place.) |
| `ACTIVE_RECORD_ENCRYPTION_PREVIOUS_PRIMARY_KEYS` | Seulement pendant un [changement de clé de chiffrement](#sécurité) : les anciennes clés, séparées par des virgules, encore lues mais jamais utilisées pour chiffrer. |
| `ELIO_DATABASE_PASSWORD`, `PGHOST` | Mot de passe PostgreSQL de l'utilisateur `elio`, et hôte. Elio utilise quatre bases : `elio_production`, `_cache`, `_queue`, `_cable`. |
| `ELIO_HOST` | Le domaine d'Elio : liens des emails et des notifications, et seul nom d'hôte auquel il répond. |
| `ELIO_SETUP_TOKEN` | S'il est défini, demandé à la création du premier compte (utile si Elio est joignable avant que vous le configuriez). |
| `ELIO_HEALTH_TOKEN` | S'il est défini, `/up` avec ce jeton donne la santé détaillée (base, processus de tâches, automatisations) à un outil de supervision : voir [Installation en production](#installation-en-production). |
| `ELIO_FORCE_SSL` | `false` seulement pour essayer Elio en HTTP simple. Sinon, HTTPS est forcé. |
| `SMTP_ADDRESS`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_AUTHENTICATION`, `SMTP_TLS`, `ELIO_MAIL_FROM` | Emails : invitations, mot de passe oublié, alertes de sécurité, notifications. Sans `SMTP_ADDRESS`, les liens d'invitation sont à copier et la page de connexion n'a pas de lien « mot de passe oublié ». Sans `SMTP_USERNAME`, pas d'authentification (relais local, Postfix). Port 587 par défaut, avec STARTTLS si le serveur le propose ; `SMTP_TLS=true` pour un serveur qui ne parle que SMTPS (port 465 alors, sauf si `SMTP_PORT` dit autre chose ; `SMTP_PORT=465` seul suffit). |
| `ELIO_PARALLEL_LIMIT` | Serveurs collectés en même temps (4). |
| `ELIO_ACTIVITY_RETENTION_DAYS` | Durée de conservation du journal d'activité (365, `0` = tout garder), sauf si *Paramètres → Général* en décide autrement. |
| `ELIO_DEBIAN_TRACKER_URL`, `ELIO_UBUNTU_OSV_URL`, `ELIO_NVD_FEED_URL`, `ELIO_EPSS_URL`, `ELIO_KEV_URL` | Miroirs des bases de vulnérabilités, pour un réseau fermé (elles peuvent aussi être importées à la main). |

Un nombre entier illisible (`ELIO_PARALLEL_LIMIT=quatre`) arrête Elio au démarrage avec un message qui nomme la variable. **Paramètres → Général → Configuration** montre ce qu'Elio a lu, les secrets seulement comme « définie » ou « non définie ».

Tout le reste — seuils, notifications, automatisations, fournisseurs de notes, registres Docker, [extensions](#extensions) — se règle dans l'interface, par un administrateur. Les secrets qui y sont saisis (clés d'API, jetons, webhooks) sont chiffrés en base.

### Préparer les serveurs

1. Dans *Paramètres → Général*, générez la clé SSH d'Elio (Ed25519, gardée chiffrée).
2. Ajoutez sa clé publique au `~/.ssh/authorized_keys` du compte qu'Elio utilisera (la page donne la commande pour root, un compte avec sudo ou un compte dédié, avec si besoin une restriction à l'adresse d'Elio par `from=`, et montre sur quels serveurs la clé a été trouvée).
3. Ajoutez le serveur (*Tester la connexion* vérifie l'accès avant d'enregistrer ; *Dupliquer*, dans son menu, en prépare un autre avec le même port, le même utilisateur et les mêmes groupes) : son premier inventaire se lance seul si Elio peut déjà s'y connecter. Ou importez-en plusieurs depuis un CSV, votre `~/.ssh/config` ou les serveurs que vos extensions OVHcloud et Coolify connaissent déjà : les lignes en erreur se corrigent dans l'aperçu, et le premier inventaire des serveurs importés peut se lancer aussitôt.

Elio lit tout ce qu'un compte sans privilège peut lire. Certains détails demandent root — le processus derrière chaque port, le firewall, Docker, les crontabs des utilisateurs, les clés SSH des autres comptes : connectez Elio en root, ou donnez au compte un `sudo` sans mot de passe. Sans cela, ces collectes sont marquées *partielles*, et seules les clés du compte d'Elio sont listées : la vue d'ensemble du serveur dit pourquoi, chaque cause une seule fois avec ce qu'elle touche, et « Tester la connexion » dans le formulaire du serveur dit déjà quel accès Elio aura. Pour Docker seul, le groupe `docker` suffit. Elio ne propose pas de ligne sudoers limitée à ses propres commandes : il en lance trop en root pour qu'une telle ligne reste complète.

Pris en charge : **Debian et Ubuntu** (les autres systèmes : santé et système seulement), Docker, snap.

## Ce qu'Elio exécute sur vos serveurs

**Toutes les commandes sont dans [`config/ssh_commands.yml`](config/ssh_commands.yml)**, rangées par rôle puis par distribution. C'est le seul endroit où elles sont écrites : l'application les lit de là, et un test échoue si une commande est envoyée d'ailleurs. Les valeurs insérées sont toujours échappées. La page d'un serveur les montre aussi (menu ⋯ → **Commandes lancées par Elio**), dans la variante de sa distribution.

| Pour | Commandes (lecture seule) |
|---|---|
| Système, réseau | `/etc/os-release`, `uname`, `hostname`, `systemd-detect-virt`, `/proc`, `timedatectl`, `ip -j addr`, `ip -j link`, `ip -j route`, `/etc/resolv.conf`, `ls /boot` (noyau le plus récent), `/sys/class/dmi/id` (fabricant et modèle de la machine), `/etc/pve` et `dpkg-query` de `pve-manager` (Proxmox VE) |
| Santé | `/proc/loadavg`, `/proc/meminfo`, `df`, `/var/run/reboot-required`, `systemctl --failed` (et `show` des unités en échec), `apt-get -s dist-upgrade` (simulation, seulement si la base des paquets a changé), `/proc/vmstat` (processus tués faute de mémoire) |
| Paquets | `dpkg-query -W`, `apt list --upgradable`, `apt-cache policy` (dépôt de chaque paquet), les dernières lignes de `/var/log/dpkg.log`, `snap list` |
| Services, tâches planifiées | `systemctl list-units`, `show` des services chargés et des timers, `journalctl -u` d'une unité en échec ou du service que lance un timer (seulement quand un opérateur ou un admin ouvre son journal ou sa sortie), `/etc/crontab`, `/etc/cron.d`, `/var/spool/cron` |
| Docker | `docker inspect` (état, santé, redémarrages — **jamais les variables d'environnement**), `docker stats`, `docker image inspect`, `docker system df`, `trivy` / `grype` s'ils sont installés, `docker cp` de `os-release` et de l'état dpkg |
| Ports | `ss -tulpn`, `/proc/<pid>/cgroup`, `ufw status verbose`, `firewall-cmd --list-all`, `nft list ruleset`, `iptables -S INPUT`, `ip6tables -S INPUT`, `iptables -S DOCKER-USER` |
| Clés SSH | lecture de `~/.ssh/authorized_keys` (avec root, de chaque compte qui a un shell — jamais à travers un lien, ni un fichier qui n'appartient pas au compte — et des autres fichiers de clés nommés par `AuthorizedKeysFile` dans `sshd -T`, en lecture seule) ; si ce fichier pourrait être modifié, sans rien écrire (essai à blanc d'une rotation) ; **écriture seulement** quand vous ajoutez une clé (au compte d'Elio, ou avec root à un autre compte existant : son `~/.ssh` est créé s'il manque, jamais le compte), prolongez un accès temporaire (seule son option `expiry-time` change) ou en retirez une. Le fichier d'un autre compte est lu et écrit **sous ce compte** (`runuser`) : root sert seulement à le trouver |

Elio **ne modifie jamais le firewall** et n'installe rien : les règles ufw suggérées et les commandes de mise à jour sont à relire et à lancer vous-même.

### L'onglet Firewall

Chaque serveur a un onglet **Firewall** : les règles de son propre firewall (ufw, firewalld, nftables ou iptables, lues en root), IPv4 et IPv6 à part, avec un avertissement quand l'IPv6 n'est pas filtré, la chaîne DOCKER-USER de Docker (les ports publiés contournent ufw et firewalld : un port publié par un conteneur est signalé, ou marqué filtré par les règles DOCKER-USER quand la chaîne en a), le firewall réseau OVHcloud de ses IP OVH et son anti-DDoS, et un tableau de ses ports publics avec le verdict de chaque firewall côte à côte. Le firewall OVHcloud ne filtre **que l'IPv4** : sur un serveur qui a une adresse IPv6 publique, les ports en écoute en IPv6 sont marqués *non couvert (IPv6)*, et une raison de santé peut les signaler (*Paramètres → Firewall*).

Les **règles ufw proposées** peuvent n'ouvrir le SSH qu'aux sources que vous listez dans *Paramètres → Firewall* (l'adresse d'Elio, Coolify, votre bureau… — chaque groupe de serveurs peut en choisir ; mettez-y l'adresse d'Elio, sinon appliquer les règles coupe son accès), et peuvent **bloquer tout l'IPv6 entrant** (les ports ne sont alors autorisés qu'en IPv4). Le prompt du firewall pour une IA se termine par vos propres consignes (*Paramètres → Général*), par exemple « pour le port SSH, mets les règles toujours en dernier ».

## Extensions

Elio peut lire ce que savent vos autres outils et l'afficher à côté de chaque serveur. Activez-les dans *Paramètres → Extensions* (administrateurs). Elles **ne font que lire** : Elio ne crée, ne modifie et ne supprime jamais rien sur ces services, et une extension désactivée ne laisse aucune trace dans l'interface. Chaque alerte qu'elles lèvent est au choix, avec son seuil. Chaque extension affiche sa dernière synchronisation et sa durée ; une extension désactivée garde ce qu'elle a lu jusqu'à ce qu'un administrateur le supprime (*Supprimer les données*, inscrit au journal).

### Uptime Kuma

- **Réglage** : l'adresse de votre instance et une clé d'API (*Uptime Kuma → Paramètres → Clés API*). *Tester la connexion* les vérifie avant d'enregistrer.
- Elio lit la page `/metrics` toutes les 15 minutes (Uptime Kuma 1.x et 2.x) et **rattache chaque sonde à son serveur** : par une étiquette qui le nomme (`server: web-prod-1`, Uptime Kuma 2.x), par l'IP surveillée (adresses WireGuard comprises), par le nom d'hôte (avec résolution DNS en option), ou par le nom du serveur dans celui de la sonde (`[SRV] web-prod-1`). Une sonde rattachée à rien dit pourquoi (IP inconnue, nom non résolu…). Un rattachement se corrige à la main et reste gardé.
- Un onglet **Sondes** sur chaque serveur (source, état, temps de réponse, disponibilité sur 24 h et 30 jours, certificat) et une page **Sondes** : sondes rattachées à aucun serveur, serveurs sans sonde.
- Alertes au choix : serveur sans sonde (avec des groupes à ignorer), sonde hors ligne ou de retour, certificat bientôt expiré, disponibilité sous un seuil, sonde en maintenance depuis trop longtemps.

### OVHcloud

- **Réglage** : le point d'accès de l'API (EU, CA, US), une Application Key, un Application Secret et une Consumer Key **limitée aux requêtes GET**. *Droits à donner à la clé API* liste les droits exacts pour les produits cochés et ouvre la page de création de jeton d'OVH déjà remplie. *Tester la connexion* signale les droits manquants, et **prévient si la clé permet d'écrire** — refaites-en une dans ce cas. Une clé créée pour une durée limitée affiche sa date de fin dans les réglages et est annoncée dans le journal (et les notifications qui le suivent) deux semaines avant d'expirer.
- Chaque produit est une case à cocher : IP et reverse DNS, firewall réseau, anti-DDoS, zones DNS (toutes ou certaines), serveurs dédiés, VPS, instances Public Cloud (tous les projets ou certains).
- Une carte **Hébergement** dans la vue d'ensemble de chaque serveur : le service OVH (offre, datacenter, expiration), ses IP et reverse ; les règles du firewall réseau, **si elles laissent passer chaque port public** et l'anti-DDoS sont dans l'[onglet Firewall](#longlet-firewall). Une page **Hébergement** : services, IP, ressources rattachées à aucun serveur. Ses enregistrements DNS vont dans le [DNS du parc](#dns-du-parc).
- Alertes au choix : service bientôt expiré (renouvellement automatique pris en compte), firewall réseau désactivé (blocs IPv4 : OVHcloud n'a pas de firewall réseau pour l'IPv6), reverse DNS qui ne correspond pas, service OVH non suivi par Elio.

Le client OVH d'Elio ne connaît que la méthode GET : il ne peut pas écrire, quels que soient les droits de la clé.

### DNS du parc

Les extensions qui lisent du DNS (OVHcloud avec son produit DNS, Technitium DNS, Gandi) et les [sources manuelles](#dns-manuel) alimentent **un seul DNS du parc** :
- chaque enregistrement A, AAAA et CNAME est rattaché à son serveur de la même façon, quelle que soit sa source : un rattachement manuel **par nom** (valable pour toutes les sources), l'IP d'un enregistrement A / AAAA, ou un CNAME vers un nom de n'importe quelle source ;
- un seul onglet **DNS** sur chaque serveur et une seule page **DNS** (filtres par source, zone, *hors du parc*, *non rattachés*, *diffère selon la source*), avec la source de chaque enregistrement ;
- un nom dont les enregistrements diffèrent selon la source (une IP publique chez OVH, une IP privée dans Technitium) est signalé *diffère selon la source* ;
- les **alertes** se règlent une fois, dans *Paramètres → Extensions → DNS* : enregistrement vers une IP hors du parc, serveur sans nom DNS (seulement si aucune source n'en a ; des groupes peuvent être ignorés), et en option un nom qui diffère selon la source. Rien n'est signalé pour les premiers enregistrements d'une source qu'on vient d'activer ;
- la recherche du Parc, ⌘K, les sondes Uptime Kuma et les prompts utilisent ces noms.

### Technitium DNS

- **Réglage** : l'adresse de la console web (port 5380 ou 53443) et le jeton d'API d'un utilisateur qui peut seulement **voir** les zones. Technitium a aussi des **droits par zone** : donnez *View* au groupe de cet utilisateur sur chaque zone à lire, sinon le jeton n'en voit aucune. *Tester la connexion* donne la version et les zones lisibles, et prévient si le jeton permet de les modifier.
- Toutes les heures, Elio lit les enregistrements **A, AAAA et CNAME** des zones (toutes, ou celles que vous listez) et rattache chacun à son serveur : par l'IP d'un enregistrement A / AAAA, et pour un CNAME par l'enregistrement ou l'hôte vers lequel il pointe. Un nom peut être rattaché à la main, et le rattachement est gardé.
- Une zone qui n'a pas pu être lue (listée mais invisible pour le jeton, ou ses enregistrements refusés) est listée avec la raison dans les réglages de l'extension ; une zone refusée garde ses enregistrements précédents.
- Ses enregistrements vont dans le [DNS du parc](#dns-du-parc).
- Le jeton passe dans un en-tête `Authorization: Bearer` (jamais dans l'URL). Testé avec Technitium DNS Server 15.6.

### Gandi

- **Réglage** : un **jeton d'accès personnel** créé dans l'admin Gandi (*Organisations → Jetons d'accès personnels*) avec **seulement les droits de voir les domaines et leurs enregistrements DNS** (LiveDNS), et une expiration que vous renouvellerez ; en option l'ID de l'organisation propriétaire des domaines (sinon Gandi ne liste que ceux de votre organisation personnelle). *Tester la connexion* donne les domaines lisibles et ceux sur LiveDNS.
- Toutes les heures, Elio lit les enregistrements **A, AAAA et CNAME** des domaines servis par LiveDNS (tous, ou ceux que vous listez) et les envoie au [DNS du parc](#dns-du-parc) ; la page de réglages liste vos domaines avec leur date d'expiration et leur renouvellement automatique, et une alerte en option signale un domaine qui va expirer.
- Elio n'envoie que des requêtes `GET` à `https://api.gandi.net/v5/`, le jeton dans un en-tête `Authorization: Bearer`.

### Coolify

- **Mise en place** : une **connexion par équipe Coolify** — un jeton d'API Coolify ne voit que son équipe, et l'API ne permet pas de lister les autres. Pour chaque équipe : dans Coolify, *Settings → Advanced* active *API access* (ajoutez l'adresse d'Elio dans *Allowed API IPs* si ce champ est rempli) ; passez sur l'équipe, puis *Keys & Tokens → API Tokens*, un jeton avec la seule permission **`read`**. Dans Elio, *Paramètres → Extensions → Coolify → Ajouter une connexion* : l'adresse de l'instance et le jeton. Les connexions d'une même instance sont regroupées ; plusieurs instances sont possibles. *Tester la connexion* donne l'équipe, la version et les serveurs, et **prévient si le jeton peut lire les secrets** (`read:sensitive` ou `root`) — créez alors un jeton `read`.
- Toutes les 15 minutes, Elio lit chaque connexion : les **serveurs** (rattachés aux serveurs du parc par adresse, nom d'hôte ou nom ; le serveur qui héberge Coolify par le nom d'hôte de l'instance), chaque **application, service et base de données** (et les bases à l'intérieur d'un service) avec son projet, son environnement, ses domaines, la version déployée et son état, les **derniers déploiements**, les **sauvegardes planifiées** des bases avec leurs dernières exécutions, et les **clés SSH** de l'équipe (partie publique seulement).
- Un onglet **Coolify** sur chaque serveur que Coolify gère (ressources, déploiements récents avec un lien vers leurs logs, sauvegardes ; chaque application mène à sa page dans Coolify) et une page **Coolify** pour tout le parc (filtres par type, projet, environnement et état), qui liste les serveurs où tourne le proxy de Coolify sans qu'aucune connexion ne les rattache (une équipe pas encore connectée). Dans l'**onglet Docker**, un conteneur créé par Coolify montre le nom de sa ressource au lieu de son nom généré ; un port qu'il publie montre sa ressource dans l'onglet Firewall, la page Ports et les prompts. Les déploiements vont dans le **journal du serveur** quand ils se terminent. La clé SSH de Coolify est nommée dans l'onglet des clés au lieu de *hors du trousseau*. Avec Uptime Kuma, un domaine surveillé par une sonde la montre avec son état. Le prompt des sondes liste les domaines que Coolify sert, avec leur health check et leur sonde existante.
- Alertes au choix : sauvegarde de base en échec ou en retard (26 heures par défaut, plus pour une base sauvegardée moins souvent : le temps entre deux de ses sauvegardes plus 2 heures), base sans sauvegarde planifiée, dernier déploiement en échec, ressource arrêtée (sauf depuis plus de 30 jours) ou en mauvaise santé, serveur que Coolify ne joint plus ou ne peut plus utiliser, base rendue publique (dans un service aussi), domaine servi par Coolify dont le DNS pointe ailleurs ou n'a pas d'enregistrement (avec une extension DNS), clé de Coolify sur un serveur qu'il ne gère pas, et application sans health check (désactivée par défaut). Une sauvegarde ou un déploiement en échec renvoie, dans le journal, vers sa page dans Coolify.
- Elio n'envoie que des requêtes `GET` à `<instance>/api/v1/`, le jeton dans un en-tête `Authorization: Bearer`. Il ne lit jamais les variables d'environnement, les fichiers Compose ni les journaux de sauvegarde (un jeton `read` les reçoit masqués de toute façon). Essayé sur de vraies instances Coolify 4.6 et 4.7.

### DNS manuel

- Pour un DNS qui n'a pas d'extension (un résolveur interne, un registrar qu'Elio ne lit pas) : *Paramètres → Extensions → DNS manuel → Ajouter une source*, donnez-lui un nom et collez **tous ses enregistrements en CSV** :

  ```csv
  name,type,value,ttl
  www.example.com,A,203.0.113.10,3600
  www.example.com,AAAA,2001:db8::10
  shop.example.com,CNAME,www.example.com
  ```

  `,` `;` ou une tabulation entre les colonnes ; l'en-tête est facultative (colonnes `name`, `type`, `value`, `ttl`, `zone`, dans n'importe quel ordre) ; A, AAAA et CNAME ; lignes vides et commençant par `#` ignorées. Sans colonne `zone`, la zone est formée des deux derniers niveaux du nom.
- *Aperçu* montre ce qui sera lu et chaque ligne refusée avec sa raison, sans rien enregistrer. **Chaque enregistrement remplace tous ceux de la source** : collez à nouveau toute la liste pour la mettre à jour. Supprimer la source supprime ses enregistrements.
- Ses enregistrements vont dans le [DNS du parc](#dns-du-parc), sous le nom de la source ; chaque changement est noté dans le journal.

## Assistants IA

Un assistant qui parle le **Model Context Protocol** (Claude Code, par exemple) peut interroger votre parc : « que faut-il corriger en premier ? », « qui sert ce domaine ? », « quels serveurs ont un port ouvert à tous ? », « que s'est-il passé sur ce serveur cette nuit ? ». Désactivé par défaut.

- **Activez-le** dans *Paramètres → Assistant IA*, et choisissez ce qui peut être lu, par catégorie : adresses, paquets, services et tâches planifiées, Docker, vulnérabilités, ports et firewall, accès SSH, notes, journal, extensions. Le nom, les groupes, le système et la santé des serveurs sont toujours lisibles. Une catégorie décochée retire ses questions, et ses données de toutes les réponses.
- **Connectez-le** : chaque utilisateur crée un jeton dans *Mon compte → Jetons d'accès* (30, 90 ou 365 jours, affiché une seule fois, révocable), puis pour Claude Code :

  ```sh
  claude mcp add --transport http elio https://<votre domaine>/mcp --header "Authorization: Bearer elio_…"
  ```

- **Prompts tout prêts** : les prompts de la page d'un serveur (sondes à créer, règles de firewall, procédure de mise à jour, durcissement de SSH) sont aussi proposés dans l'assistant ; dans Claude Code, `/mcp__elio__harden_ssh <serveur>`. Chacun demande les catégories dont il est fait.
- **Lecture seule** : l'assistant lit ce qu'Elio a déjà collecté. Il ne déclenche jamais de connexion à un serveur et ne modifie rien. Les commandes (une mise à jour, une règle de firewall) sont données pour que vous les lanciez.
- **Tracé** : les administrateurs voient ce que chaque assistant a demandé, quand et avec le jeton de qui (*Paramètres → Assistant IA → Appels*) : l'outil et ses paramètres, pas la réponse.
- **Jamais lisibles** : clés privées, mots de passe, jetons, identifiants des extensions et des canaux de notification. Ce qui ressemble à un mot de passe ou à un jeton dans une commande, une note ou un événement est masqué aussi ; cela reconnaît les formes courantes, pas tout.
- **Où vont les données** : chez le fournisseur du modèle, sauf si le modèle tourne chez vous. Les notes, événements et noms sont des textes écrits par des personnes et des serveurs : un assistant qui a aussi des outils capables d'agir pourrait être trompé par l'un d'eux. Ne lui donnez que les catégories nécessaires.
- Elio n'accepte que des jetons, pas OAuth : l'assistant doit joindre Elio sur votre réseau. Les connecteurs de claude.ai, qui se connectent depuis Internet, ne fonctionnent pas.

## Sécurité

- La clé SSH d'Elio, les clés d'API, les webhooks et les secrets 2FA sont **chiffrés en base** et jamais renvoyés au navigateur.
- Double authentification (TOTP et codes de secours), obligatoire par défaut pour les administrateurs et les opérateurs ; rôles ; invitations seulement (pas d'inscription publique) ; connexion limitée en débit et verrouillage ; session fermée après 30 minutes d'inactivité (sauf « Se souvenir de moi ») ; un email au titulaire lors d'une connexion depuis un nouveau navigateur.
- **En-têtes** : une Content Security Policy stricte (scripts avec un nonce par requête, aucune intégration en cadre), `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`, et une `Permissions-Policy` qui refuse la caméra, le micro, la localisation, le paiement et les API de périphériques, dont Elio ne se sert pas. Quand HTTPS est forcé (par défaut en production), aussi `Strict-Transport-Security: max-age=63072000; includeSubDomains` ; jamais en HTTP simple (`ELIO_FORCE_SSL=false`). Les violations de la CSP sont signalées à Elio lui-même (`POST /csp-reports`, limité en débit, écrit dans le journal de l'application), jamais à un service externe.
- **HTTP simple** : un administrateur qui consulte Elio en HTTP simple en production voit un avertissement (mots de passe et cookies circulent en clair) ; il peut le masquer pour une installation laissée volontairement sur un réseau local de confiance. Derrière un reverse proxy, envoyez `X-Forwarded-Proto: https`.
- **Changer la clé de chiffrement** de la base (`ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY`), par exemple après une fuite :
  1. Déplacez la valeur actuelle dans `ACTIVE_RECORD_ENCRYPTION_PREVIOUS_PRIMARY_KEYS` (plusieurs anciennes clés : séparées par des virgules), mettez une nouvelle clé dans `ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY` (`bin/elio-keys` en affiche une), redémarrez Elio : il chiffre avec la nouvelle clé et lit encore les anciennes.
  2. Lancez `bin/rails elio:reencrypt` (Docker : `docker compose exec elio bin/rails elio:reencrypt`) : chaque secret est chiffré à nouveau avec la nouvelle clé.
  3. Retirez `ACTIVE_RECORD_ENCRYPTION_PREVIOUS_PRIMARY_KEYS` et redémarrez.

  Gardez `ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY` et `ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT` tels quels : les changer n'est pas pris en charge (les invitations en attente seraient à renvoyer, les autres secrets perdus). Sauvegardez la base avant.
- L'empreinte de chaque serveur est mémorisée à la première connexion ; un changement bloque la connexion jusqu'à ce qu'un administrateur l'accepte.
- **Connexions sortantes** d'Elio : les bases de vulnérabilités et fournisseurs de notes (Debian, OSV, NVD, Red Hat, CVE.org, FIRST, CISA — seulement les versions et CVE de votre parc), les registres Docker (requêtes `HEAD` sur les manifestes, liste des tags d'une image figée, labels d'une nouvelle version), et les extensions que vous activez (votre instance Uptime Kuma, l'API OVH, votre serveur Technitium DNS, l'API Gandi — en lecture seule, voir [Extensions](#extensions)). Rien d'autre, aucune télémétrie. Dans un réseau fermé, utilisez un miroir ou importez les fichiers à la main : voir [Elio dans un réseau fermé](docs/closed-network.fr.md).
- L'image Docker est construite sur Debian 13 et prend les mises à jour de sécurité Debian à chaque construction ; les CVE qu'Elio peut lister dans son propre conteneur sont celles que Debian n'a pas encore corrigées (voir [SECURITY.md](SECURITY.md#the-docker-image)).
- Vous avez trouvé une faille ? Signalez-la en privé : voir [SECURITY.md](SECURITY.md).

## Limites connues

- Inventaire complet pour **Debian et Ubuntu** seulement. Essayé sur des serveurs Debian 12 et 13 et Ubuntu 24.04 ; les autres versions sur des sorties enregistrées.
- Les extensions OVHcloud et Gandi ont été construites sur des réponses d'API enregistrées ou documentées, pas encore essayées sur un vrai compte (Uptime Kuma 2.5, Technitium DNS 15.6 et Coolify ont été essayés sur de vraies instances). L'API de Coolify ne donne pas les sauvegardes des bases à l'intérieur d'un service (le PostgreSQL de n8n…).
- CVE des images Docker sans Trivy ni Grype : images Debian et Ubuntu seulement (pas Alpine). Trivy a été essayé sur un vrai serveur, Grype pas encore.
- Paquets EFI signés (grub, shim, fwupd) : vérifiés sur les données réelles des dépôts, pas encore sur un vrai serveur EFI.
- L'accès des assistants IA a été essayé avec Claude Code, sur un parc de démonstration et sur neuf vraies machines ; pas encore avec d'autres assistants.
- Debian note peu de ses CVE : les notes viennent des fournisseurs que vous activez (NVD, Red Hat, CVE.org par défaut).

## Développement

```sh
bin/setup                 # gems, base de données, puis l'app sur http://localhost:3000
bin/rails test            # tests
bin/ci                    # ce que lance la CI : style, audits de sécurité, tests, tests système
```

Ruby (voir `.ruby-version`), PostgreSQL, Chrome pour les tests système. Voir [CONTRIBUTING.md](CONTRIBUTING.md) (en anglais) pour les conventions et l'organisation du code.

Construit avec Ruby on Rails 8, Hotwire, Tailwind CSS, Solid Queue et [net-ssh](https://github.com/net-ssh/net-ssh).

## Licence

[AGPL-3.0](LICENSE). Vous pouvez utiliser, modifier et héberger Elio ; si vous le proposez en service à d'autres, partagez vos modifications.
