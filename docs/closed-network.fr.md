# Elio dans un réseau fermé

Elio n'a pas besoin d'Internet pour surveiller des serveurs : il ne leur parle qu'en SSH. Ce qu'il télécharge d'habitude, ce sont les listes de vulnérabilités et les notes des CVE. Sans Internet, donnez-les-lui de l'une de ces deux façons.

## Avec un miroir interne (mise à jour quotidienne)

Copiez les fichiers sur un serveur web qu'Elio atteint en **HTTPS**, puis réglez leurs adresses et redémarrez Elio :

| Variable | Fichier à copier |
|---|---|
| `ELIO_DEBIAN_TRACKER_URL` | `https://security-tracker.debian.org/tracker/data/json` |
| `ELIO_UBUNTU_OSV_URL` | `https://osv-vulnerabilities.storage.googleapis.com/%{ecosystem}/all.zip`, un par version : `Ubuntu:24.04:LTS`, `Ubuntu:22.04:LTS`… Gardez `%{ecosystem}` dans votre adresse : Elio le remplace, encodé pour une URL (`Ubuntu%3A24.04%3ALTS`). |
| `ELIO_EPSS_URL` | `https://epss.empiricalsecurity.com/epss_scores-current.csv.gz` |
| `ELIO_KEV_URL` | `https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json` |
| `ELIO_NVD_FEED_URL` | `https://nvd.nist.gov/feeds/json/cve/2.0/nvdcve-2.0-%{name}.json.gz`, un par année (`2026`, `2025`…) et `modified`. Gardez `%{name}` dans votre adresse. |

Seuls les fichiers de votre parc sont utiles : pas de serveur Ubuntu, pas de fichier Ubuntu.

Le certificat du miroir doit être connu du conteneur. Pour une autorité privée, montez son fichier de certificats et donnez son chemin à `SSL_CERT_FILE`.

`bin/elio-doctor` dit si les adresses Debian et Ubuntu répondent.

## À la main (sans miroir)

1. Dans **Paramètres → Automatisations**, désactivez *Mise à jour des vulnérabilités* et *Notes de gravité des CVE* : elles échoueraient à chaque passage.
2. Sur un ordinateur relié à Internet, téléchargez les fichiers du tableau ci-dessus.
3. Dans **Paramètres → Vulnérabilités → Importer un fichier à la main**, envoyez-les l'un après l'autre. Elio reconnaît chacun à son contenu et affiche sa date. Les fichiers Debian et Ubuntu d'abord : les notes ne sont gardées que pour les CVE de votre parc.
4. Recommencez régulièrement. Après 3 jours sans import, Elio signale que les vulnérabilités ne sont peut-être plus à jour.

Un fichier déjà posé sur un serveur interne peut aussi être lu à son adresse, sans passer par votre ordinateur.

## Dans les deux cas

- Dans **Paramètres → Vulnérabilités**, désactivez **Red Hat** et **CVE.org** : ils sont interrogés CVE par CVE sur Internet et n'ont pas de fichier à importer. La page d'une CVE interroge aussi les fournisseurs actifs.
- La recherche de **nouvelles versions des images Docker** interroge les registres. Désactivez son automatisation dans **Paramètres → Automatisations**, ou gardez-la si vos images viennent d'un registre interne.
- L'API de la NVD est interrogée pour les années où le parc a peu de CVE : importer à la main les fichiers de ces années donne leurs notes.

Rien d'autre ne sort d'Elio, à part les notifications et les extensions que vous réglez vous-même.
