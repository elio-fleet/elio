require "test_helper"

class Inventory::PortAnalysisTest < ActiveSupport::TestCase
  setup do
    @server = servers(:db) # in group Production
    @server.update_columns(port: 22)
  end

  def collect_ports(name = :debian12, firewall: nil)
    data = Inventory::Collectors::Ports.parse(Inventory::Collector.sections(file_fixture("inventory/ports/#{name}.txt").read))
    data["firewall"] = firewall if firewall
    @server.inventory_snapshots.create!(category: "ports", status: "ok", data: data, collected_at: Time.current, checked_at: Time.current)
  end

  def collect_containers(containers)
    @server.inventory_snapshots.create!(category: "services", status: "ok", data: { "units" => [], "containers" => containers, "docker" => "ok" },
                                        collected_at: Time.current, checked_at: Time.current)
  end

  def analysis = Inventory::PortAnalysis.new(@server.reload)

  test "merges the addresses of a port, sorts public ports first and links the Docker containers" do
    collect_ports
    collect_containers([ { "name" => "pgbouncer", "state" => "running", "ports" => "0.0.0.0:6432->6432/tcp, :::6432->6432/tcp" },
                         { "name" => "pgadmin", "state" => "running", "ports" => "127.0.0.1:5050->80/tcp" },
                         { "name" => "grafana", "state" => "running", "ports" => "0.0.0.0:3000->3000/tcp" },
                         { "name" => "old", "state" => "exited", "ports" => "0.0.0.0:8080->80/tcp" } ])

    ports = analysis.ports

    assert_equal %w[22/tcp 3000/tcp 6432/tcp 9100/tcp 5432/tcp 41641/udp 53/udp 3306/tcp 5050/tcp], ports.map(&:key)
    ssh = ports.first
    assert_equal [ [ "0.0.0.0", "::" ], "public", "sshd", "ssh.service", nil, "allowed" ], [ ssh.addresses, ssh.scope, ssh.process, ssh.unit, ssh.container, ssh.firewall ]
    assert_equal [ "pgbouncer", "docker" ], ports.find { |port| port.port == 6432 }.then { |port| [ port.container, port.firewall ] }
    assert_equal [ "dockerd", "grafana", "docker" ], ports.find { |port| port.port == 3000 }.then { |port| [ port.process, port.container, port.firewall ] }
    assert_equal "blocked", ports.find { |port| port.port == 9100 }.firewall
    assert_nil ports.find { |port| port.port == 5432 }.firewall
    assert_equal "pgadmin", ports.find { |port| port.port == 5050 }.container
    assert_equal "ufw actif (entrant : bloqué par défaut)", analysis.firewall_label
  end

  test "ports are open without a filtering firewall, unknown without root" do
    collect_ports(firewall: { "tool" => "none", "active" => false })
    assert_equal %w[open], analysis.public_ports.map(&:firewall).uniq
    assert_equal "aucun firewall actif", analysis.firewall_label

    @server.inventory_snapshots.destroy_all
    collect_ports(:no_root)
    assert_equal %w[unknown], analysis.public_ports.map(&:firewall).uniq
    assert_equal "firewall inconnu (accès root requis)", analysis.firewall_label
  end

  test "rules with ranges, lists and no protocol" do
    collect_ports(firewall: { "tool" => "iptables", "active" => true, "default_incoming" => "deny",
                              "allowed" => [ { "rule" => "9000:9200/tcp" }, { "rule" => "22,80/tcp" }, { "rule" => "6432" } ] })

    assert_equal %w[allowed allowed allowed], analysis.public_ports.map(&:firewall)
  end

  test "flags the public ports the groups do not expect, and makes them a health reason" do
    server_groups(:production).update!(expected_ports: "22, 80, 443/tcp")
    collect_ports
    @server.update_columns(ssh_ok: true)

    assert_equal %w[6432/tcp 9100/tcp], analysis.unexpected_ports.map(&:key)
    @server.refresh_health!
    assert_equal [ "2 ports inattendus (6432/tcp, 9100/tcp)" ], @server.health_reason_texts
  end

  test "the server's own expected ports add to those of its groups, and count alone too" do
    server_groups(:production).update!(expected_ports: "22, 80, 443/tcp")
    @server.update!(expected_ports: "9100/tcp")
    collect_ports

    assert_equal %w[6432/tcp], analysis.unexpected_ports.map(&:key)
    assert_equal "22, 80, 443/tcp · 9100/tcp", analysis.expected_ports_text

    server_groups(:production).update!(expected_ports: nil)
    assert_equal %w[22/tcp 6432/tcp], analysis.unexpected_ports.map(&:key)
  end

  test "a group's default protocol applies to its ports written without one, not to the server's own" do
    server_groups(:production).update!(expected_ports: "22, 80, 443, 6000-7000", expected_ports_proto: "udp")
    @server.update!(expected_ports: "9100")
    collect_ports

    assert_equal %w[22/tcp 6432/tcp], analysis.unexpected_ports.map(&:key)
    assert_equal "22/udp, 80/udp, 443/udp, 6000-7000/udp · 9100", analysis.expected_ports_text
  end

  test "no expected ports, no check" do
    collect_ports
    assert_empty analysis.unexpected_ports
  end

  test "suggests ufw rules: SSH first, Docker and unexpected ports as comments, safe comments" do
    server_groups(:production).update!(expected_ports: "22, 6432, 9100")
    collect_ports
    collect_containers([ { "name" => "pgbouncer", "state" => "running", "ports" => "0.0.0.0:6432->6432/tcp" } ])
    @server.inventory_snapshots.of_category(:ports).sole.tap do |snapshot|
      snapshot.data["listening"] << { "port" => 8443, "proto" => "tcp", "address" => "0.0.0.0", "scope" => "public", "process" => "evil'; rm -rf /" }
      snapshot.save!
    end

    rules = analysis.suggested_ufw_rules.lines.map(&:chomp)

    assert_equal [ "# Règles ufw suggérées pour Database (à relire avant de les appliquer)", "sudo ufw default deny incoming",
                   "sudo ufw default allow outgoing", "sudo ufw allow 22/tcp comment 'ssh (Elio)'" ], rules.first(4)
    assert_includes rules, "# 6432/tcp publié par Docker (pgbouncer) : ufw ne le filtre pas. Publiez-le sur 127.0.0.1 ou filtrez-le dans la chaîne DOCKER-USER."
    assert_includes rules, "sudo ufw allow 9100/tcp comment 'node-exporter'"
    assert_includes rules, "# 8443/tcp (evil rm -rf ) : port inattendu, à fermer ou à ajouter aux ports attendus du groupe"
    assert_includes rules, "# 5432/tcp (postgresql@15-main) écoute sur le réseau privé (10.0.1.20) : à autoriser depuis ce réseau si besoin"
    assert_equal "sudo ufw enable", rules.last
    assert_not rules.any? { |rule| rule.include?("3306") }
  end

  test "without expected ports: only SSH, 80 and 443 are allowed, the other public ports stay commented" do
    collect_ports
    @server.inventory_snapshots.of_category(:ports).sole.tap do |snapshot|
      snapshot.data["listening"] << { "port" => 443, "proto" => "tcp", "address" => "0.0.0.0", "scope" => "public", "process" => "nginx" }
      snapshot.save!
    end

    rules = analysis.suggested_ufw_rules.lines.map(&:chomp)

    assert_match(/Aucun port attendu.*Serveurs → Groupes/, rules[1])
    assert_includes rules, "sudo ufw allow 443/tcp comment 'nginx'"
    index = rules.index { |rule| rule.start_with?("# 9100/tcp (node-exporter) écoute publiquement") }
    assert index, "an exporter is not opened to the whole Internet"
    assert_equal "# sudo ufw allow 9100/tcp comment 'node-exporter'", rules[index + 1]
    assert_not rules.any? { |rule| rule.start_with?("sudo ufw allow 9100") }
  end

  test "with SSH sources, the SSH rules allow only them, with a reminder for Elio's own address" do
    server_groups(:production).update!(expected_ports: "22, 9100")
    SshSource.create!(name: "Elio", cidr: "203.0.113.5", position: 0)
    SshSource.create!(name: "Bureau d'Anna", cidr: "2001:db8:1::/48", position: 1)
    collect_ports

    rules = analysis.suggested_ufw_rules.lines.map(&:chomp)

    assert_equal [ "# SSH seulement depuis : Elio, Bureau d'Anna (Paramètres → Firewall)",
                   "# L'adresse d'Elio doit en faire partie, sinon Elio perd son accès SSH.",
                   "sudo ufw allow from 203.0.113.5 to any port 22 proto tcp comment 'ssh (Elio)'",
                   "sudo ufw allow from 2001:db8:1::/48 to any port 22 proto tcp comment 'ssh (Bureau dAnna)'" ], rules[3, 4]
    assert_not rules.any? { |rule| rule.start_with?("sudo ufw allow 22/tcp") }
  end

  test "SSH sources that leave Elio out: its address, as the server sees it, is added to the rules" do
    SshSource.create!(name: "Office", cidr: "198.51.100.0/24")
    collect_ports
    assert_not analysis.elio_locked_out?, "its address is not known"
    network = @server.inventory_snapshots.create!(category: "network", status: "ok", data: { "elio_address" => "203.0.113.5" }, collected_at: Time.current, checked_at: Time.current)
    @server.reload
    assert analysis.elio_locked_out?
    assert_includes analysis.suggested_ufw_rules, "# 203.0.113.5 est l'adresse d'où Elio se connecte : aucune de ces sources ne la couvre, elle est donc ajoutée ici.\nsudo ufw allow from 203.0.113.5 to any port 22 proto tcp comment 'ssh (Elio)'\nsudo ufw allow from 198.51.100.0/24"
    assert_equal [ "203.0.113.5" ], SshSource.missing_elio_addresses

    network.update!(data: { "elio_address" => "198.51.100.7" })
    @server.reload
    assert_not analysis.elio_locked_out?
    assert_no_match(/Elio perd|ajoutée ici/, analysis.suggested_ufw_rules)
    assert_empty SshSource.missing_elio_addresses
  end

  test "the effect of the suggested rules, and how to close an unexpected Docker port" do
    server_groups(:production).update!(expected_ports: "22, 9100, 6432")
    collect_ports
    collect_containers([ { "name" => "pgbouncer", "state" => "running", "ports" => "0.0.0.0:6432->6432/tcp" }, { "name" => "adminer", "state" => "running", "ports" => "0.0.0.0:8081->80/tcp" } ])
    @server.inventory_snapshots.of_category(:ports).sole.tap do |snapshot|
      snapshot.data["listening"] << { "port" => 8443, "proto" => "tcp", "address" => "0.0.0.0", "scope" => "public", "process" => "x" }
      snapshot.save!
    end
    @server.reload
    assert_equal({ open: %w[9100/tcp], closed: %w[8443/tcp], docker: %w[6432/tcp 8081/tcp] }, analysis.suggestion_effect.transform_values { |ports| ports.map(&:key) })
    assert_no_match "iptables", analysis.suggested_ufw_rules, "the interface is not known"

    @server.inventory_snapshots.create!(category: "network", status: "ok", collected_at: Time.current, checked_at: Time.current,
                                        data: { "routes" => [ { "destination" => "default", "family" => "ipv4", "interface" => "ens18" } ] })
    @server.reload
    assert_equal [ "# sudo iptables -I DOCKER-USER -i ens18 -p tcp -m conntrack --ctorigdstport 8081 --ctdir ORIGINAL -j DROP" ], analysis.suggested_ufw_rules.lines(chomp: true).grep(/iptables/)
  end

  def blocked_rules(ports = nil)
    analysis.suggested_ufw_rules(ipv6: Server::Ipv6Policy.new(blocked: true, ports: [ Inventory::PortList.new(ports) ]))
  end

  test "the ports of one service make one rule, by protocol" do
    server_groups(:production).update!(expected_ports: "22, 80, 443, 9100")
    collect_ports
    @server.inventory_snapshots.of_category(:ports).sole.tap do |snapshot|
      [ [ 80, "tcp" ], [ 443, "tcp" ], [ 443, "udp" ] ].each { |port, proto| snapshot.data["listening"] << { "port" => port, "proto" => proto, "address" => "0.0.0.0", "scope" => "public", "process" => "nginx" } }
      snapshot.save!
    end

    rules = analysis.suggested_ufw_rules.lines.map(&:chomp)
    assert_equal [ "sudo ufw allow 80,443/tcp comment 'nginx'", "sudo ufw allow 443/udp comment 'nginx'" ], rules.grep(/nginx/)
    assert_equal [ "sudo ufw allow from 0.0.0.0/0 to any port 80 proto tcp comment 'nginx'", "sudo ufw allow 443/tcp comment 'nginx'", "sudo ufw allow 443/udp comment 'nginx'" ],
                 blocked_rules("443").lines.map(&:chomp).grep(/nginx/), "443 stays open in IPv6"
  end

  test "a port that listens in IPv6 only: known, and closed by rules that block IPv6" do
    server_groups(:production).update!(expected_ports: "22, 8080")
    collect_ports
    @server.inventory_snapshots.of_category(:ports).sole.tap do |snapshot|
      snapshot.data["listening"] << { "port" => 8080, "proto" => "tcp", "address" => "::", "scope" => "public", "process" => "java" }
      snapshot.save!
    end

    assert_equal [ 8080 ], analysis.ports.select(&:ipv6_only?).map(&:port)
    assert_includes analysis.suggested_ufw_rules, "sudo ufw allow 8080/tcp comment 'java'"
    assert_includes blocked_rules, "# 8080/tcp (java) n'écoute qu'en IPv6, qui est bloqué"
    assert_includes blocked_rules("8080"), "sudo ufw allow 8080/tcp comment 'java'"
  end

  test "a group chooses for its servers: one that needs IPv6 passes before one that blocks it" do
    AppSetting.current.update!(ufw_block_ipv6: true, ufw_ipv6_ports: "443")
    policy = -> { Server.find(@server.id).ufw_ipv6_policy.then { |value| [ value.blocked, value.ports.map(&:to_s) ] } }
    assert_equal [ true, [ "443" ] ], policy.call

    server_groups(:production).update!(ufw_ipv6: "blocked", ufw_ipv6_ports: "25/tcp")
    assert_equal [ true, [ "25/tcp" ] ], policy.call

    ServerGroup.create!(name: "V6", ufw_ipv6: "open", servers: [ @server ])
    assert_equal [ false, [] ], policy.call
    assert_not ServerGroup.new(name: "X", ufw_ipv6_ports: "http").valid?
  end

  test "blocking all the incoming IPv6: the ports are allowed from IPv4 only, an IPv6 SSH source stays" do
    server_groups(:production).update!(expected_ports: "22, 9100")
    SshSource.create!(name: "V6", cidr: "2001:db8:1::/48")
    collect_ports

    rules = blocked_rules.lines.map(&:chomp)

    assert_match(/L'IPv6 entrant est bloqué.*IPV6=yes/, rules[1])
    assert_includes rules, "sudo ufw allow from 2001:db8:1::/48 to any port 22 proto tcp comment 'ssh (V6)'"
    assert_includes rules, "sudo ufw allow from 0.0.0.0/0 to any port 9100 proto tcp comment 'node-exporter'"
    assert_not rules.any? { |rule| rule.start_with?("sudo ufw allow 9100") }

    SshSource.delete_all
    AppSetting.current.update!(ufw_block_ipv6: true)
    assert_includes analysis.suggested_ufw_rules, "sudo ufw allow from 0.0.0.0/0 to any port 22 proto tcp comment 'ssh (Elio)'"
  end

  test "a Docker port is filtered by nothing, or maybe by the DOCKER-USER chain when it has rules" do
    collect_ports(:ufw_docker)
    collect_containers([ { "name" => "web", "state" => "running", "ports" => "0.0.0.0:8080->80/tcp" } ])

    assert_equal [ "docker_user", "ufw-user-forward" ], [ analysis.public_ports.find { |port| port.port == 8080 }.firewall, analysis.docker_user_rules.first.split.last ]

    @server.inventory_snapshots.where(category: "ports").destroy_all
    collect_ports(:ufw_docker, firewall: { "tool" => "ufw", "active" => true, "default_incoming" => "deny", "allowed" => [], "docker_user" => [] })
    assert_equal "docker", analysis.public_ports.find { |port| port.port == 8080 }.firewall
  end

  test "ports published by a container in the docker inventory, the loopback ones excepted" do
    collect_ports(:firewalld)
    @server.inventory_snapshots.create!(category: "docker", status: "ok", collected_at: Time.current, checked_at: Time.current,
                                        data: { "containers" => [ { "name" => "api", "state" => "running", "ports" => [ { "address" => "0.0.0.0", "port" => 3000, "target" => "3000/tcp", "exposure" => "all" },
                                                                                                                         { "address" => "127.0.0.1", "port" => 6379, "target" => "6379/tcp", "exposure" => "loopback" } ] },
                                                                  { "name" => "old", "state" => "exited", "ports" => [ { "address" => "0.0.0.0", "port" => 4000, "target" => "80/tcp", "exposure" => "all" } ] },
                                                                  { "name" => "before", "state" => "running" } ] })

    port = analysis.ports.find { |entry| entry.port == 3000 }
    assert_equal [ "api", "public", "docker" ], [ port.container, port.scope, port.firewall ]
    assert_not analysis.ports.any? { |entry| entry.port.in?([ 6379, 4000 ]) }
    assert_equal "firewalld actif (entrant : bloqué par défaut)", analysis.firewall_label
  end

  test "the rules by family, and an IPv6 left open" do
    collect_ports

    assert_equal [ "ipv4", "ipv6" ], analysis.rules_by_family.keys
    assert_equal [ "22/tcp" ], analysis.rules_by_family["ipv6"].map { |rule| rule["rule"] }
    assert_not analysis.ipv6_open?

    @server.inventory_snapshots.destroy_all
    collect_ports(:ufw_docker)
    assert analysis.ipv6_open?
  end

  test "nothing collected" do
    assert_not analysis.collected?
    assert_empty analysis.ports
  end
end
