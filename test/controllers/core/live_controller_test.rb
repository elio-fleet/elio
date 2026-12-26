require "test_helper"

class LiveControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup { sign_in users(:operator) }

  def ask(**params)
    get live_path(since: 1.minute.ago.to_f, **params), as: :json
    assert_response :success
    response.parsed_body
  end

  test "the counts of the sidebar, only when they changed" do
    answer = ask
    assert_match 'target="sidebar-count-servers"', answer["streams"]
    assert_equal "", ask(counts: answer["counts"])["streams"]

    servers(:web).update_columns(reachable: false)
    assert_match(/sidebar-count-servers.*text-crit-ink/m, ask(counts: answer["counts"])["streams"])
  end

  test "the rows of the servers read since, as rows or cards" do
    servers(:web).inventory_snapshots.create!(category: "health", status: "ok", data: { "load_percent" => 3 }, collected_at: Time.current, checked_at: Time.current)
    servers(:db).update_columns(last_checked_at: 1.hour.ago)
    ids = [ servers(:web), servers(:db) ].map(&:id).join(",")

    streams = ask(servers: ids)["streams"]
    assert_match "target=\"server_#{servers(:web).id}\"", streams
    assert_no_match "target=\"server_#{servers(:db).id}\"", streams
    assert_match "target=\"card_server_#{servers(:web).id}\"", ask(servers: ids, view: "grid")["streams"]
    assert_no_match "target=\"server_", ask(servers: servers(:db).id.to_s)["streams"]
  end

  test "a run the reader started that ended, not those of others nor the one on screen; asked more often while one runs" do
    mine, watched = 2.times.map { |i| BackgroundTask.create!(kind: "inventory", label: "Run #{i}", status: "partial", user: users(:operator), started_at: 1.minute.ago, finished_at: 5.seconds.ago) }
    BackgroundTask.create!(kind: "inventory", label: "Other", status: "succeeded", user: users(:one), started_at: 1.minute.ago, finished_at: 5.seconds.ago)
    answer = ask(run: watched.id)
    assert_match "« #{mine.label} » est terminé, avec des échecs", answer["streams"]
    assert_no_match(/Run 1|Other/, answer["streams"])
    assert_equal LiveController::IDLE, answer["next"]

    BackgroundTask.create!(kind: "inventory", label: "Under way", status: "running", started_at: Time.current)
    assert_equal LiveController::BUSY, ask["next"]
  end

  test "it does not keep the session open, and answers 401 once signed out" do
    get root_path
    travel 20.minutes
    ask
    travel 15.minutes
    get live_path(since: 0), as: :json
    assert_response :unauthorized
  end
end
