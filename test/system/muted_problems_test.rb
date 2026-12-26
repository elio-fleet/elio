require "application_system_test_case"

class MutedProblemsSystemTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers

  test "mark a problem as seen from its menu, ignore another with a note, then take one back" do
    servers(:web).inventory_snapshots.create!(category: "health", status: "ok", data: { "failed_units" => %w[nginx.service], "ntp_synchronized" => false }, collected_at: Time.current, checked_at: Time.current)
    servers(:web).refresh_health!
    sign_in users(:operator)
    visit server_path(servers(:web))
    assert_selector "turbo-frame[complete]:not([busy])", text: "Diagnostiquer" # the failed SSH check moves the page down

    within("#server-attention .attention-item", text: "nginx") do
      find(".actions-menu summary").click
      click_on "Vu, pour 7 jours"
    end
    assert_selector "#flash .toast", text: "Problème marqué comme vu pour 7 jours."
    assert_no_selector "#server-attention .attention-item", text: "nginx"
    assert_selector "turbo-frame[complete]:not([busy])", text: "Diagnostiquer" # the failed SSH check moves the page down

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

  test "a CVE is set aside from its details, opened over the list" do
    servers(:web).server_vulnerabilities.create!(cve: "CVE-2026-0001", source: "debian", source_package: "openssl", packages: [ "libssl3" ], fixed_version: "3", severity: "critical")
    CveScore.create!(cve: "CVE-2026-0001", provider_key: "nvd", score: 9.8, fetched_at: Time.current)
    sign_in users(:operator)
    visit server_path(servers(:web), tab: "vulnerabilities", view: "cves")
    assert_selector "turbo-frame[complete]:not([busy])", text: "Diagnostiquer" # the failed SSH check moves the page down
    click_on "CVE-2026-0001"

    within("dialog[open] .detail-on-server") do
      find(".actions-menu summary").click
      click_on "Vu, pour 30 jours"
    end
    assert_selector "#flash .toast", text: "Problème marqué comme vu pour 30 jours."
    assert_no_selector "dialog[open]"
    assert_selector ".server-vulnerability .muted-badge", text: "Mis de côté"
  end

  test "the menu of an image is whole, although its table scrolls" do
    servers(:web).inventory_snapshots.create!(category: "docker", status: "ok", collected_at: Time.current, checked_at: Time.current,
                                              data: { "docker" => "ok", "containers" => [], "images" => [ { "id" => "sha256:abc", "tags" => [ "nginx:1.27" ], "reference" => "nginx:1.27", "used" => true } ] })
    sign_in users(:operator)
    visit server_path(servers(:web), tab: "docker", section: "images")
    assert_selector "turbo-frame[complete]:not([busy])", text: "Diagnostiquer" # the failed SSH check moves the page down

    within(".docker-image") do
      find(".actions-menu summary").click
      assert_text "Vu, pour 7 jours"
      assert_selector "[role=menu][style*=fixed]"
      # A click at the place of each item reaches it: nothing cuts the menu.
      cut = evaluate_script(<<~JS)
        [...document.querySelectorAll(".docker-image [role=menuitem]")].filter((item) => {
          const box = item.getBoundingClientRect()
          return box.width < 200 || !item.contains(document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2))
        }).map((item) => item.textContent)
      JS
      assert_empty cut
      click_on "Ignorer…"
    end
    fill_in "Pourquoi ?", with: "Version figée"
    click_on "Ignorer"
    assert_selector ".docker-image .muted-badge", text: "Mis de côté"
  end
end
