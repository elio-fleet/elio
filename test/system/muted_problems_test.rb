require "application_system_test_case"

class MutedProblemsSystemTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  test "mark a problem as seen from its menu, ignore another with a note, then take one back" do
    servers(:web).inventory_snapshots.create!(category: "health", status: "ok", data: { "failed_units" => %w[nginx.service], "ntp_synchronized" => false }, collected_at: Time.current, checked_at: Time.current)
    servers(:web).refresh_health!
    sign_in users(:operator)
    visit server_path(servers(:web))

    within("#server-attention .attention-item", text: "nginx") do
      find(".actions-menu summary").click
      click_on "Vu, pour 7 jours"
    end
    assert_selector "#flash .toast", text: "Problème marqué comme vu pour 7 jours."
    assert_no_selector "#server-attention .attention-item", text: "nginx"

    within("#server-attention .attention-item", text: "Horloge") do
      find(".actions-menu summary").click
      click_on "Ignorer…"
    end
    fill_in "Pourquoi ?", with: "Conteneur sans horloge"
    click_on "Ignorer"
    assert_selector "#flash .toast", text: "Problème ignoré."
    assert_no_selector "#server-attention .attention-item", text: "Horloge"

    find("#server-attention .muted-problems summary", text: "2 problèmes vus ou ignorés").click
    within("li.muted-problem", text: "nginx") { click_on "Reprendre" }
    assert_selector "#server-attention .attention-item", text: "nginx"
  end
end
