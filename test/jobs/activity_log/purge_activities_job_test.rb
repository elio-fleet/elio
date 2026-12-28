require "test_helper"

class PurgeActivitiesJobTest < ActiveJob::TestCase
  test "forgets the activities older than the retention, 365 days by default" do
    old = travel_to(366.days.ago) { Activity.record!(:server_created, server: servers(:web)) }
    recent = travel_to(300.days.ago) { Activity.record!(:server_created, server: servers(:web)) }

    PurgeActivitiesJob.perform_now

    assert_not Activity.exists?(old.id)
    assert Activity.exists?(recent.id)
  end

  test "the calls of the assistants go with the ordinary activities" do
    call = ->(at) { AssistantCall.create!(user: users(:one), token_name: "Laptop", tool: "find", outcome: "ok", duration_ms: 1, created_at: at) }
    old, recent = call.(366.days.ago), call.(300.days.ago)
    PurgeActivitiesJob.perform_now
    assert_equal [ false, true ], [ old, recent ].map { |record| AssistantCall.exists?(record.id) }
  end

  test "the retention can be changed or disabled" do
    old = travel_to(40.days.ago) { Activity.record!(:server_created, server: servers(:web)) }

    ENV["ELIO_ACTIVITY_RETENTION_DAYS"] = "0"
    PurgeActivitiesJob.perform_now
    assert Activity.exists?(old.id)

    ENV["ELIO_ACTIVITY_RETENTION_DAYS"] = "30"
    PurgeActivitiesJob.perform_now
    assert_not Activity.exists?(old.id)

    # Once read as 0 (keep everything) without a word.
    ENV["ELIO_ACTIVITY_RETENTION_DAYS"] = "1y"
    assert_raises(Elio::Env::Invalid) { PurgeActivitiesJob.perform_now }
  ensure
    ENV.delete("ELIO_ACTIVITY_RETENTION_DAYS")
  end

  test "the settings come before the environment; the critical events can be kept longer, or for ever" do
    old = travel_to(100.days.ago) { %i[server_created health_critical].map { |kind| Activity.record!(kind, server: servers(:web)) } }
    older = travel_to(300.days.ago) { Activity.record!(:health_critical, server: servers(:web)) }

    AppSetting.current.update!(activity_retention_days: 90, critical_retention_days: 200)
    PurgeActivitiesJob.perform_now
    assert_equal [ false, true, false ], [ *old, older ].map { |activity| Activity.exists?(activity.id) }

    AppSetting.current.update!(critical_retention_days: 0)
    PurgeActivitiesJob.perform_now
    assert Activity.exists?(old.last.id)
  end

  test "runs every day in development and production" do
    recurring = YAML.load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    %w[development production].each { |environment| assert_equal "PurgeActivitiesJob", recurring.dig(environment, "purge_activities", "class") }
  end
end
