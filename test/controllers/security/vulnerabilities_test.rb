require "test_helper"

class VulnerabilitiesTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include VulnerabilityHelpers
  include PackageHelpers

  setup do
    record_os(servers(:web))
    record_os(servers(:db))
    load_debian_feed
    record_packages(servers(:web), [ dpkg("openssh-server", "1:9.2p1-2+deb12u2", source: "openssh"), dpkg("libssl3", "3.0.14-1~deb12u1", source: "openssl") ])
    record_packages(servers(:db), [ dpkg("openssh-server", "1:9.2p1-2+deb12u2", source: "openssh"), dpkg("nginx", "1.22.1-9") ])
    [ servers(:web), servers(:db) ].each(&:refresh_health!)
  end

  test "a client that accepts anything (curl, a monitoring tool) gets the page" do
    sign_in users(:viewer)
    get vulnerabilities_path, headers: { "Accept" => "*/*" }

    assert_response :success
    assert_select ".vulnerability-origin-tabs"
  end

  test "the server tab lists the CVEs, fixable and most serious first, with filters" do
    sign_in users(:viewer)

    get server_path(servers(:web), tab: "vulnerabilities", view: "cves")

    assert_select "nav.server-tabs a[data-tab=vulnerabilities][aria-current=page]", text: /Vulnérabilités\s*3/
    assert_select "#server-vulnerabilities" do
      assert_select ".vulnerabilities-summary", text: /4 vulnérabilités connues\s+· 3 corrigeables/
      assert_select "tr.server-vulnerability", 4
      assert_select "tr.server-vulnerability:first-child[data-cve=CVE-2024-6387][data-fixable=true]", text: /Haute.*openssh.*1:9.2p1-2\+deb12u2 →\s+1:9.2p1-2\+deb12u3/m
      assert_select "tr.server-vulnerability:last-child[data-cve=CVE-2023-51767]", text: /pas de correctif/
      assert_select "tr.server-vulnerability a.vulnerability-link[href=?][data-turbo-frame=vulnerability-detail][data-action='modal#open']",
                    vulnerability_path("CVE-2024-6387", server_id: servers(:web).id)
      assert_select "dialog.vulnerability-dialog turbo-frame#vulnerability-detail"
      assert_select "th", text: "Description", count: 0
      assert_select "tr.server-vulnerability[data-cve=CVE-2024-9143] td[title='libssl3']", "openssl", "the source package only, binaries in the title and the modal"
    end

    get server_path(servers(:web), tab: "vulnerabilities", view: "cves", fixable: "1", severity: "high")
    assert_select "tr.server-vulnerability", 1
  end

  test "the tab explains an uncovered distribution or a feed never downloaded" do
    record_os(servers(:web), id: "alpine", version_id: "3.20")
    sign_in users(:one)
    get server_path(servers(:web), tab: "vulnerabilities", view: "cves")
    assert_select "#server-vulnerabilities tr.server-vulnerability", 4, "rows of the previous match stay until the next one"

    servers(:web).server_vulnerabilities.delete_all
    get server_path(servers(:web), tab: "vulnerabilities", view: "cves")
    assert_select ".vulnerabilities-empty", /Distribution non couverte/

    record_os(servers(:web), id: "ubuntu", codename: "noble", version_id: "24.04")
    get server_path(servers(:web), tab: "vulnerabilities", view: "cves")
    assert_select ".vulnerabilities-empty", /La base Ubuntu \(OSV\) n'a pas encore été téléchargée/
    assert_select ".vulnerabilities-empty a[href=?]", settings_vulnerabilities_path
  end

  test "the fleet page groups by CVE, with the servers touched and the filters" do
    sign_in users(:viewer)

    get vulnerabilities_path(view: "cves")
    assert_response :success
    assert_select "nav.main-nav a[aria-current=page][href=?]", vulnerabilities_path
    assert_select "#stat-cves .stat-value", "5"
    assert_select "#stat-serious .stat-value", "1"
    assert_select "#stat-affected .stat-value", "2"
    assert_select "tr.fleet-vulnerability:first-child[data-cve=CVE-2024-6387]", text: /Haute.*openssh.*2 ·\s+Database, Web.*corrigeable/m
    assert_select "tr.fleet-vulnerability[data-cve=CVE-2023-44487]", text: /nginx.*1 ·\s+Database.*pas de correctif/m

    get vulnerabilities_path(q: "openssl")
    assert_select "tr.fleet-vulnerability", 2
    get vulnerabilities_path(fixable: "1", severity: "high")
    assert_select "tr.fleet-vulnerability", 1
    get vulnerabilities_path(q: "CVE-2099")
    assert_select "p", text: "Aucune vulnérabilité ne correspond."
  end

  test "the page: tiles that filter, the CVE page has a breadcrumb back to the list" do
    sign_in users(:viewer)
    get vulnerabilities_path
    assert_select "a#stat-serious[href=?]", vulnerabilities_path(fixable: 1, severity: "high")
    assert_select "a#stat-cves[aria-current=true]"
    get vulnerabilities_path(fixable: 1, severity: "high")
    assert_select "a#stat-serious[aria-current=true]"

    cve = ServerVulnerability.first.cve
    get vulnerability_path(cve)
    assert_select "nav.breadcrumbs a[href=?]", vulnerabilities_path
    assert_select "nav.breadcrumbs span[aria-current=page]", cve
  end

  test "serious fixable CVEs are on the overview and in the daily digest" do
    sign_in users(:viewer)
    get root_path
    assert_select "#attention li.attention-item[data-tone=crit]", text: /1 vulnérabilité grave corrigeable.*Database.*Web/m
    assert_select "#attention a[href=?]", vulnerabilities_path(fixable: 1, severity: "high", origin: "host")

    assert_includes NotificationDigest.new.lines, "Vulnérabilités : 5 connue(s), 3 corrigeable(s) dont 1 grave(s), sur 2 serveurs."
  end

  test "the fleet list shows the CVE as the first health reason" do
    sign_in users(:viewer)
    get servers_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(servers(:web))} .server-notes", text: /Vulnérabilité CVE-2024-6387 corrigeable/
  end

  test "by package (the default): one line per package with the update, the command, its worst CVEs" do
    sign_in users(:viewer)
    get server_path(servers(:web), tab: "vulnerabilities")

    assert_select ".vulnerability-view-toggle a[data-view=packages][aria-current=true]"
    assert_select ".package-summary", /2 paquets à mettre à jour\s+corrigeraient 3 CVE/
    assert_select "li.vulnerability-package", 2
    assert_select "li.vulnerability-package:first-child[data-package=openssh][data-state=pending]" do
      assert_select ".package-name", "openssh"
      assert_select ".package-cves", /2 CVE/
      assert_select ".package-update", /1:9.2p1-2\+deb12u2 → 1:9.2p1-2\+deb12u3.*pas encore dans les dépôts.*corrige 1.*1 sans correctif/m
      assert_select ".package-details .package-cve", 2
      assert_select ".package-details a.vulnerability-link[data-turbo-frame=vulnerability-detail]", 2
    end
    assert_select "dialog.vulnerability-dialog"

    get server_path(servers(:web), tab: "vulnerabilities", view: "cves", package: "openssh")
    assert_select ".package-filter", /openssh/
    assert_select "tr.server-vulnerability", 2
    get server_path(servers(:web), tab: "vulnerabilities")
    assert_select ".vulnerability-view-toggle a[data-view=packages][aria-current=true]", 1, "the CVEs of one package are not a choice of the CVE view"
    get server_path(servers(:web), tab: "vulnerabilities", view: "cves")
    get server_path(servers(:web), tab: "vulnerabilities")
    assert_select ".vulnerability-view-toggle a[data-view=cves][aria-current=true]", 1, "the choice is remembered"
  end

  test "the fleet page by package lists the servers touched" do
    sign_in users(:viewer)
    get vulnerabilities_path(view: "packages")

    assert_select "li.vulnerability-package[data-package=openssh]" do
      assert_select ".package-name", "openssh"
      assert_select "summary", /2 serveurs/
      assert_select ".package-servers a", 2
      assert_select ".package-command", 0
    end
  end

  test "the fleet page filters on a server, combined with the group" do
    sign_in users(:viewer)

    get vulnerabilities_path(view: "cves", server: servers(:db).id)
    assert_select "select[name=server] option[selected]", "Database"
    assert_select "tr.fleet-vulnerability", 3
    assert_select "tr.fleet-vulnerability[data-cve=CVE-2024-9143]", 0, "openssl is only on Web"
    assert_select "#stat-affected .stat-value", "1"
    assert_select "a#stat-fixable[href=?]", vulnerabilities_path(server: servers(:db).id, view: "cves", fixable: 1)

    get vulnerabilities_path(view: "cves", group: server_groups(:production).id, server: servers(:db).id)
    assert_select "tr.fleet-vulnerability", 3
    assert_select "select[name=server] option", 3, "all servers + the two of the group"

    get vulnerabilities_path(view: "cves", group: server_groups(:staging).id, server: servers(:db).id)
    assert_select "select[name=server] option[selected]", 0, "a server outside the group is dropped"
    assert_select "p", text: "Aucune vulnérabilité ne correspond."
  end

  test "by CVE, the most likely exploited first; the detail explains the EPSS" do
    CveScore.store("epss", [ { cve: "CVE-2023-51767", score: 0.42, data: { "percentile" => 0.99 } }, { cve: "CVE-2024-6387", score: 0.05, data: { "percentile" => 0.9 } } ])
    CveRating.refresh!
    sign_in users(:viewer)

    get vulnerabilities_path(view: "cves", sort: "epss")
    assert_equal %w[CVE-2023-51767 CVE-2024-6387], css_select("tr.fleet-vulnerability").first(2).map { |row| row["data-cve"] }
    assert_select "th[aria-sort=descending]", text: "EPSS"
    assert_select "tr[data-cve=CVE-2023-51767] .cve-epss", /42/
    assert_select "input[type=hidden][name=sort][value=epss]"
    get vulnerabilities_path(view: "cves")
    assert_select "tr.fleet-vulnerability:first-child[data-cve=CVE-2024-6387]"

    get vulnerability_path("CVE-2024-6387")
    assert_select ".detail-epss-help", /probabilité qu'une CVE soit exploitée dans les 30 jours/
  end

  test "the fleet page filters on the exploited CVEs (KEV) and on a minimum EPSS" do
    CveScore.store("kev", [ { cve: "CVE-2024-6387", score: 1, data: { "date_added" => "2024-07-03" } } ])
    CveScore.store("epss", [ { cve: "CVE-2024-6387", score: 0.42, data: { "percentile" => 0.99 } },
                             { cve: "CVE-2023-44487", score: 0.95, data: { "percentile" => 0.999 } },
                             { cve: "CVE-2024-9143", score: 0.002, data: { "percentile" => 0.3 } } ])
    CveRating.refresh!
    sign_in users(:viewer)

    get vulnerabilities_path(view: "cves", exploited: 1)
    assert_select "input[type=checkbox][name=exploited][checked]"
    assert_select "tr.fleet-vulnerability", 1
    assert_select "tr.fleet-vulnerability[data-cve=CVE-2024-6387]"

    get vulnerabilities_path(view: "cves", epss: "10")
    assert_select "select[name=epss] option[selected]", /EPSS ≥ 10[[:space:]]%/
    assert_equal %w[CVE-2024-6387 CVE-2023-44487].sort, css_select("tr.fleet-vulnerability").map { |row| row["data-cve"] }.sort
    get vulnerabilities_path(view: "packages", epss: "50")
    assert_select "li.vulnerability-package", 1
    assert_select "li.vulnerability-package[data-package=nginx]"
    get vulnerabilities_path(view: "cves", epss: "50", exploited: 1)
    assert_select "tr.fleet-vulnerability", 0
    get vulnerabilities_path(view: "cves", epss: "33")
    assert_select "tr.fleet-vulnerability", 5, "an unknown threshold is ignored"
  end

  test "a package that holds most of the CVEs is pointed out" do
    sign_in users(:viewer)

    get vulnerabilities_path
    assert_select ".vulnerability-concentration", 0, "openssh holds 2 of 5 CVEs: not most of them"

    get vulnerabilities_path(server: servers(:db).id)
    assert_select ".vulnerability-concentration[data-package=openssh]", text: /openssh concentre à lui seul 67[[:space:]]% de ces CVE \(2 sur 3\)/
    get vulnerabilities_path(server: servers(:db).id, view: "cves")
    assert_select ".vulnerability-concentration[data-package=openssh]"

    get vulnerabilities_path(q: "openssh")
    assert_select ".vulnerability-concentration", 0, "a single package is not a concentration"
  end

  test "the fleet page exports its filtered rows in CSV and JSON, for every role that sees it" do
    CveScore.store("kev", [ { cve: "CVE-2024-6387", score: 1, data: { "date_added" => "2024-07-03" } } ])
    CveRating.refresh!
    sign_in users(:viewer)

    get vulnerabilities_path(view: "cves")
    assert_select ".actions-menu a.export-csv[href=?][data-turbo=false]", vulnerabilities_path(format: :csv)
    assert_select ".actions-menu a.export-json[href=?]", vulnerabilities_path(format: :json)
    assert_select ".actions-menu form[action=?]", refresh_settings_vulnerabilities_path, 0, "the admin actions stay hidden"
    get vulnerabilities_path(severity: "high", page: 2)
    assert_select ".actions-menu a.export-csv[href=?]", vulnerabilities_path(severity: "high", format: :csv)

    get vulnerabilities_path(format: :csv, server: servers(:db).id)
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/attachment; filename="elio-vulnerabilities-\d{4}-\d{2}-\d{2}\.csv"/, response.headers["Content-Disposition"])
    csv = CSV.parse(response.body, headers: true)
    assert_equal %w[server origin image cve severity score epss exploited source_package packages installed_version fixed_version fixable], csv.headers
    assert_equal [ "Database" ], csv.map { |row| row["server"] }.uniq
    row = csv.find { |line| line["cve"] == "CVE-2024-6387" }
    assert_equal [ "host", "high", "true", "openssh", "openssh-server", "1:9.2p1-2+deb12u2", "1:9.2p1-2+deb12u3", "true" ],
                 row.fields(*%w[origin severity exploited source_package packages installed_version fixed_version fixable])

    get vulnerabilities_path(format: :json, exploited: 1)
    json = response.parsed_body
    assert_equal({ "origin" => "host", "exploited" => true }, json["filters"])
    assert_equal 2, json["count"]
    assert_equal [ "Database", "Web" ], json["vulnerabilities"].map { |line| line["server"] }
    assert_equal [ "CVE-2024-6387" ], json["vulnerabilities"].map { |line| line["cve"] }.uniq
  end

  test "the server tab searches a CVE or a package (source or installed binary), in both views" do
    sign_in users(:viewer)

    get server_path(servers(:web), tab: "vulnerabilities", view: "packages", q: "libssl")
    assert_select "input.vulnerability-search[value=libssl]"
    assert_select "li.vulnerability-package", 1
    assert_select "li.vulnerability-package[data-package=openssl] details[open]"

    get server_path(servers(:web), tab: "vulnerabilities", view: "packages", q: "cve-2024-6387")
    assert_select "li.vulnerability-package[data-package=openssh]", 1
    assert_select "li.vulnerability-package .package-cve", 1

    get server_path(servers(:web), tab: "vulnerabilities", view: "cves", q: "openss")
    assert_select "tr.server-vulnerability", 4
    assert_select ".vulnerability-view-toggle a[data-view=packages][href*='q=openss']"

    get server_path(servers(:web), tab: "vulnerabilities", view: "cves", q: "zzz")
    assert_select ".vulnerabilities-none", "Aucune CVE ni paquet ne correspond à « zzz »."
    get server_path(servers(:web), tab: "vulnerabilities", view: "packages", q: "zzz")
    assert_select ".vulnerabilities-none", "Aucune CVE ni paquet ne correspond à « zzz »."
  end

  test "a CVE Debian ignores is shown apart from those waiting for a fix, everywhere it has no fix" do
    Vulnerability.where(cve: "CVE-2023-51767").update_all(distro_status: "ignored")
    Vulnerabilities::Matcher.call(servers(:web))
    sign_in users(:viewer)

    get server_path(servers(:web), tab: "vulnerabilities", view: "cves")
    assert_select "tr.server-vulnerability[data-cve=CVE-2023-51767] .distro-status[data-distro-status=ignored][title*='ne prévoit pas']", "Ignorée par Debian"
    assert_select "tr.server-vulnerability[data-cve=CVE-2024-5535] .distro-status", 0, "a fixable CVE keeps its fix"

    get vulnerabilities_path(view: "cves")
    assert_select "tr.fleet-vulnerability[data-cve=CVE-2023-51767] .distro-status", "Ignorée par Debian"
    assert_select "tr.fleet-vulnerability[data-cve=CVE-2023-44487] .distro-status", 0

    get vulnerability_path("CVE-2023-51767", server_id: servers(:web).id)
    assert_select ".detail-on-server .distro-status", "Ignorée par Debian"
    assert_select ".detail-servers .distro-status", 1, "Web only: Database has not been matched again"
    assert_select "section", text: /Debian bookworm : pas de correctif \(faible, ignorée par Debian\)/
  end

  test "the CVE page says what matched it: the feed of the servers, the scanner of each image" do
    servers(:db).server_vulnerabilities.create!(origin: "image", source: "debian", image: "nginx:1.27", cve: "CVE-2024-6387", source_package: "openssh",
                                                packages: [ "openssh-client" ], installed_version: "1:9.2p1-2", severity: "high")
    servers(:db).server_vulnerabilities.create!(origin: "image", source: "alpine", image: "redis:7", cve: "CVE-2024-6387", source_package: "openssh",
                                                packages: [ "openssh-client" ], installed_version: "9.7", severity: "high")
    servers(:db).inventory_snapshots.create!(category: "docker", status: "ok", collected_at: Time.current, checked_at: Time.current,
                                             data: { "images" => [ { "id" => "sha256:aaa", "reference" => "nginx:1.27" }, { "id" => "sha256:bbb", "reference" => "redis:7" } ],
                                                     "scans" => { "sha256:aaa" => { "method" => "trivy" } } })
    sign_in users(:viewer)

    get vulnerability_path("CVE-2024-6387")

    assert_select ".detail-match li.match-source", 3
    assert_select ".detail-match li.match-source[data-source=debian]", text: /Debian Security Tracker · paquets de 2 serveurs/
    assert_select ".detail-match li.match-source[data-source=trivy]", { text: /Trivy · 1 image Docker/ }, "a Debian image read by Trivy: Trivy matched it"
    assert_select ".detail-match li.match-source[data-source=unknown]", text: /Scanner d'images · 1 image Docker/
  end

  test "a temporary Debian identifier is explained, without links to the CVE databases" do
    servers(:db).server_vulnerabilities.create!(origin: "image", source: "debian", image: "nginx:1.27", cve: "TEMP-0841856-B18BAF", source_package: "bash",
                                                packages: [ "bash" ], installed_version: "5.2.15-2", severity: "low")
    sign_in users(:viewer)

    get vulnerability_path("TEMP-0841856-B18BAF")
    assert_select ".detail-temporary", text: /n'a pas encore de numéro CVE/
    assert_select "footer a[href='https://security-tracker.debian.org/tracker/TEMP-0841856-B18BAF']"
    assert_select "footer a[href*='nvd.nist.gov']", 0

    get vulnerability_path("CVE-2024-6387")
    assert_select ".detail-temporary", 0
  end
end
