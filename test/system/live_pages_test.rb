require "application_system_test_case"

# The pages follow what runs without being reloaded (live_controller.js).
class LivePagesTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  setup do
    Rails.configuration.x.live_updates = true
    sign_in users(:one)
  end

  teardown do
    visit "about:blank"
    Rails.configuration.x.live_updates = false
  end

  test "a row of the fleet, a count and the message of a run that ended, the ticked row left alone" do
    visit servers_path
    execute_script("window.sameDocument = true")
    find("##{dom_id(servers(:db), :select)}").check
    [ servers(:web), servers(:db) ].each do |server|
      server.update_columns(health_status: "warn", health_reasons: [ { "tone" => "warn", "text" => "Disque presque plein" } ])
      server.inventory_snapshots.create!(category: "health", status: "ok", data: { "load_percent" => 3 }, collected_at: Time.current, checked_at: Time.current)
    end
    servers(:web).update_columns(docker_status: "crit")
    BackgroundTask.create!(kind: "inventory", label: "Inventaire du parc", status: "succeeded", user: users(:one), started_at: 1.minute.ago, finished_at: Time.current)

    within("##{dom_id(servers(:web))}") { assert_text "Disque presque plein", wait: 10 }
    assert_selector "#sidebar-count-docker", text: "1"
    assert_selector ".run-finished", text: "Inventaire du parc"
    assert find("##{dom_id(servers(:db), :select)}").checked?
    assert_no_selector "##{dom_id(servers(:db))} .server-notes", text: "Disque presque plein"
    assert evaluate_script("window.sameDocument"), "the page was not reloaded"
  end

  private

  def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)
end
