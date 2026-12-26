require "test_helper"

class NotificationDigestJobTest < ActiveJob::TestCase
  include StubHelpers
  include SlackHelpers

  setup { travel_to Time.zone.local(2026, 12, 26, 8, 0) }

  test "enqueues one job per enabled channel asking for the digest" do
    digest = create_channel(name: "#digest", daily_digest: true)
    create_channel(name: "#no-digest")
    create_channel(name: "#paused", daily_digest: true, enabled: false)

    assert_enqueued_with(job: NotificationDigestJob, args: [ digest ]) { NotificationDigestJob.perform_now }
    assert_enqueued_jobs 1, only: NotificationDigestJob
  end

  test "sends the digest and remembers it" do
    channel = create_channel(daily_digest: true)
    sent = []
    stub_method(Notifications::Slack, :post, ->(url, payload) { sent << payload[:text] }) { NotificationDigestJob.perform_now(channel) }

    assert_match(/\A\*Résumé Elio du .*\*\nParc :/, sent.sole)
    assert channel.reload.last_digest_at
  end

  test "remembers a failure and retries" do
    channel = create_channel(daily_digest: true)
    stub_method(Notifications::Slack, :post, ->(*) { raise Notifications::DeliveryError, "Slack a répondu 500" }) do
      assert_enqueued_jobs(1, only: NotificationDigestJob) { NotificationDigestJob.perform_now(channel) }
    end
    assert_equal "Slack a répondu 500", channel.reload.last_error
  end

  test "at the hour and in the time zone of the channel, once a day" do
    channel = create_channel(daily_digest: true, digest_hour: 7, digest_time_zone: "America/New_York")
    due = ->(utc) { travel_to(Time.utc(2026, 12, 26, utc)) { channel.reload.digest_due? } }
    assert_equal [ false, true, true, true, false ], [ 11, 12, 13, 14, 15 ].map(&due), "7:00 there is 12:00 UTC, then two hours to catch up"

    channel.update_columns(last_digest_at: Time.utc(2026, 12, 26, 12))
    assert_not due.(13)
    channel.update_columns(last_digest_at: Time.utc(2026, 12, 25, 12))
    assert due.(12)
  end

  test "yesterday is the one of the channel's time zone" do
    channel = create_channel(daily_digest: true, digest_time_zone: "Pacific/Auckland")
    travel_to Time.utc(2026, 12, 26, 19)
    periods = []
    stub_method(Notifications::Slack, :deliver_digest, ->(_, digest) { periods << [ digest.from, digest.to ] }) { NotificationDigestJob.perform_now(channel) }
    assert_equal [ Time.utc(2026, 12, 25, 11), Time.utc(2026, 12, 26, 11) ], periods.sole.map { |time| time.utc.round }
  end

  test "a quiet day is skipped when the channel asks so" do
    Server.delete_all
    Activity.delete_all
    sent = 0
    stub_method(Notifications::Slack, :post, ->(*) { sent += 1 }) do
      NotificationDigestJob.perform_now(create_channel(name: "#all", daily_digest: true))
      NotificationDigestJob.perform_now(channel = create_channel(name: "#quiet", daily_digest: true, digest_skip_quiet: true))
      assert_equal [ 1, false ], [ sent, channel.reload.digest_due? ]
      Activity.record!(:server_rebooted, user: nil, server_name: "web").update_columns(created_at: 1.day.ago)
      NotificationDigestJob.perform_now(channel)
    end
    assert_equal 2, sent
  end

  test "runs every hour" do
    recurring = YAML.load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    assert_equal({ "class" => "NotificationDigestJob", "schedule" => "every hour at minute 0" }, recurring.dig("production", "notification_digests"))
  end
end
