require "test_helper"

class NotificationDigestTest < ActiveSupport::TestCase
  setup do
    @digest = NotificationDigest.new(from: 1.hour.ago, to: 1.hour.from_now)
    Activity.record!(:server_unreachable, server: servers(:web))
  end

  test "the highlights follow the typography of the reader's language" do
    I18n.with_locale(:en) do
      assert_includes @digest.lines, "- #{Activity.last.label}: #{Activity.last.summary}"
    end
    I18n.with_locale(:fr) do
      assert_includes NotificationDigest.new(from: 1.hour.ago, to: 1.hour.from_now).lines, "- #{Activity.last.label} : #{Activity.last.summary}"
    end
  end

  test "large counts are written with the separators of the language" do
    assert_equal "12,345", I18n.with_locale(:en) { @digest.number(12_345) }
    assert_equal "12 345", I18n.with_locale(:fr) { @digest.number(12_345) }.tr("  ", "  ")
  end

  test "compared with the day before; nothing to report only when it is true" do
    digest = -> { I18n.with_locale(:en) { NotificationDigest.new.lines } }
    Activity.delete_all
    server = servers(:web)
    Server.update_all(health_status: "ok", reachable: true)
    server.update_columns(health_status: "crit")
    assert_not_includes digest.call, "Nothing to report."

    server.update_columns(health_status: "ok")
    assert_includes digest.call, "Nothing to report."

    [ 1, 2, 2 ].each { |days| Activity.record!(:server_rebooted, server: server, user: nil).update_columns(created_at: days.days.ago) }
    VulnerabilityCount.create!(recorded_on: Date.yesterday, severity: "high", fixable: 6)
    VulnerabilityCount.create!(recorded_on: 2.days.ago.to_date, severity: "high", fixable: 4)
    text = digest.call.join("\n")
    assert_includes text, "1 event (2 the day before)"
    assert_includes text, "Vulnerabilities raising an alert on the servers: 6 (+2 since the day before)."
    assert_not_includes text, "Nothing to report."
  end
end
