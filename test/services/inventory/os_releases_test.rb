require "test_helper"

class Inventory::OsReleasesTest < ActiveSupport::TestCase
  setup { AppSetting.current }

  def os(server, id, version, name) = servers(server).update_columns(os_id: id, os_version: version, os_name: name)

  def announced = Activity.of_kind(:os_support_ending).order(:id)

  test "the releases of the fleet, the first out of support first, point releases together, the unknown last" do
    travel_to Time.zone.local(2026, 12, 26, 12)
    os(:web, "debian", "12.7", "Debian GNU/Linux 12 (bookworm)")
    os(:db, "debian", "12", "Debian GNU/Linux 12 (bookworm)")
    os(:backup, "ubuntu", "20.04", "Ubuntu 20.04.6 LTS")
    Server.create!(name: "Alpine", host: "203.0.113.90", username: "root").update_columns(os_id: "alpine", os_version: "3.20", os_name: "Alpine Linux v3.20")
    Server.create!(name: "Not read yet", host: "203.0.113.91", username: "root")

    releases = Inventory::OsReleases.of(Server.all)

    assert_equal [ [ "Ubuntu 20.04", :ended, %w[Backup] ], [ "Debian 12", :supported, %w[Database Web] ], [ "Alpine Linux v3.20", :unknown, %w[Alpine] ] ],
                 releases.map { |release| [ release.name, release.status.state, release.servers.map(&:name) ] }
    assert_equal [ nil, nil, nil ], releases.map(&:months_left)
  end

  test "the end of support is announced once at 6 months, once at 3, by release and not by server" do
    os(:web, "ubuntu", "22.04", "Ubuntu 22.04.5 LTS")
    os(:db, "ubuntu", "22.04", "Ubuntu 22.04.4 LTS")
    os(:backup, "debian", "13", "Debian GNU/Linux 13 (trixie)")

    travel_to Time.zone.local(2026, 11, 29, 12)
    Inventory::OsReleases.alert_ending!
    assert_empty announced

    travel_to Time.zone.local(2026, 12, 1, 12)
    2.times { Inventory::OsReleases.alert_ending! }
    assert_equal "Ubuntu 22.04 : le support de sécurité se termine le 31 mai 2027 (dans moins de 6 mois), 2 serveurs (Database, Web)", announced.sole.summary

    announced.delete_all # purged: still not announced again
    travel_to Time.zone.local(2027, 2, 20, 12)
    Inventory::OsReleases.alert_ending!
    assert_empty announced

    travel_to Time.zone.local(2027, 3, 1, 12)
    2.times { Inventory::OsReleases.alert_ending! }
    assert_equal 3, announced.sole.data["months"]

    travel_to Time.zone.local(2027, 6, 1, 12)
    Inventory::OsReleases.alert_ending!
    assert_equal 1, announced.count, "past: a health reason of each server"
  end

  test "a release first seen in its last 3 months is announced once" do
    os(:web, "ubuntu", "22.04", "Ubuntu 22.04.5 LTS")
    travel_to Time.zone.local(2027, 4, 10, 12)
    2.times { Inventory::OsReleases.alert_ending! }
    assert_equal 3, announced.sole.data["months"]
  end
end
