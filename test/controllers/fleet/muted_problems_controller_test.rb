require "test_helper"

class MutedProblemsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    servers(:web).inventory_snapshots.create!(category: "health", status: "ok", data: { "failed_units" => %w[nginx.service], "ntp_synchronized" => false }, collected_at: Time.current, checked_at: Time.current)
    servers(:web).refresh_health!
    sign_in users(:operator)
  end

  def token(key) = MutedProblem.token(servers(:web).reload.health_reasons.find { |reason| reason["key"] == key })

  test "seen from the menu of the problem, listed on the page and for the fleet, then taken back" do
    get server_path(servers(:web))
    assert_select "#server-attention .attention-item .actions-menu", 2
    assert_select "form[action=?]", server_muted_problems_path(servers(:web), problem: token("health.clock"), days: 7)

    post server_muted_problems_path(servers(:web)), params: { problem: token("health.clock"), days: 7 }
    assert_redirected_to server_path(servers(:web), anchor: "server-attention")
    assert_equal "Problème marqué comme vu pour 7 jours.", flash[:notice]
    assert_match(/\A« Web » : .+, vu jusqu'au /, Activity.of_kind(:problem_muted).sole.summary)

    get server_path(servers(:web))
    assert_select "#server-attention .attention-item", 1
    assert_select "#server-attention .muted-problems summary", "1 problème vu ou ignoré"
    get root_path
    assert_select ".attention-muted a[href=?]", muted_problems_path
    get muted_problems_path
    assert_select "li.muted-problem", 1

    delete server_muted_problem_path(servers(:web), MutedProblem.sole)
    assert_equal 2, servers(:web).reload.health_reasons.size
    assert Activity.of_kind(:problem_unmuted).one?
  end

  test "ignored through the form, which asks why" do
    get new_server_muted_problem_path(servers(:web), problem: token("health.service_failed"))
    assert_select ".muted-problem-subjects li", text: /nginx/

    post server_muted_problems_path(servers(:web)), params: { problem: token("health.service_failed"), muted_problem: { note: " " } }
    assert_response :unprocessable_entity
    assert_empty MutedProblem.all

    post server_muted_problems_path(servers(:web)), params: { problem: token("health.service_failed"), muted_problem: { note: "Replaced by Caddy" } }
    assert MutedProblem.sole.ignored?
    assert_match "ignoré (Replaced by Caddy)", Activity.of_kind(:problem_muted).sole.summary
  end

  test "a duration that is not offered asks for a note; a problem no longer there is said" do
    post server_muted_problems_path(servers(:web)), params: { problem: token("health.clock"), days: 5000 }
    assert_response :unprocessable_entity

    post server_muted_problems_path(servers(:web)), params: { problem: "nope", days: 7 }
    assert_equal "Ce problème n'est plus là.", flash[:alert]
  end

  test "a viewer sees what is set aside, without the menu nor taking back" do
    MutedProblem.mute!(servers(:web), servers(:web).health_reasons.first, user: users(:one), days: 7)
    sign_in users(:viewer)
    get server_path(servers(:web))
    assert_select "#server-attention .actions-menu", 0
    assert_select "li.muted-problem", 1
    assert_select ".take-back", 0
  end
end
