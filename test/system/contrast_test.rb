require "application_system_test_case"

# Badges, small texts and charts stay readable in every theme (light, dark,
# with more contrast): the ratio of the colours really drawn, WCAG 2 (4.5:1
# for a text, 3:1 for a line of a chart).
class ContrastTest < ApplicationSystemTestCase
  include Devise::Test::IntegrationHelpers
  include PortHelpers

  TEXTS = ".badge, .score-pill, .group-tag, .source-tag, .sidebar-count, .server-chip, .btn, .data-age, .field-error, .text-ink-3, .text-warn-ink, .text-crit-ink, .text-good-ink, .text-accent".freeze
  RATIOS = <<~JS.freeze
    (([texts, wanted, lines]) => {
      const canvas = document.createElement("canvas"); canvas.width = canvas.height = 1
      const context = canvas.getContext("2d", { willReadFrequently: true })
      const rgba = (color) => { context.clearRect(0, 0, 1, 1); context.fillStyle = color; context.fillRect(0, 0, 1, 1); const [r, g, b, a] = context.getImageData(0, 0, 1, 1).data; return [r, g, b, a / 255] }
      const over = (top, bottom) => [0, 1, 2].map((i) => top[i] * top[3] + bottom[i] * (1 - top[3])).concat(1)
      const background = (element) => {
        const layers = []
        for (let node = element; node; node = node.parentElement) { const color = rgba(getComputedStyle(node).backgroundColor); if (color[3] > 0) layers.push(color); if (color[3] === 1) break }
        return layers.reverse().reduce((bottom, top) => over(top, bottom), [255, 255, 255, 1])
      }
      const light = (color) => { const [r, g, b] = color.slice(0, 3).map((value) => { value /= 255; return value <= 0.03928 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4 }); return 0.2126 * r + 0.7152 * g + 0.0722 * b }
      const ratio = (one, two) => { const [high, low] = [light(one), light(two)].sort((a, b) => b - a); return (high + 0.05) / (low + 0.05) }
      const found = []
      const check = (element, color, least) => {
        const under = background(element), value = ratio(over(rgba(color), under), under)
        if (value < least) found.push(`${element.tagName.toLowerCase()}.${element.getAttribute("class")} "${element.textContent.trim().slice(0, 30)}" ${value.toFixed(2)} < ${least}`)
      }
      document.querySelectorAll(texts).forEach((element) => {
        if (element.offsetParent && !element.disabled && [...element.childNodes].some((node) => node.nodeType === 3 && node.textContent.trim())) check(element, getComputedStyle(element).color, wanted)
      })
      document.querySelectorAll("main svg path[stroke^='var(']").forEach((element) => check(element, getComputedStyle(element).stroke, lines))
      return [...new Set(found)]
    })
  JS

  setup do
    sign_in users(:one)
    record_ports(servers(:web))
    12.times do |i|
      servers(:web).health_samples.create!(collected_at: (12 - i).hours.ago, load_percent: 10 + i, memory_percent: 40, disk_percent: 60)
    end
    ServerGroup::COLORS.keys.each { |color| ServerGroup.create!(name: "Group #{color}", color: color).servers << servers(:web) }
    servers(:web).update_columns(health_status: "warn", health_reasons: [ { "tone" => "warn", "text" => "Disque presque plein" } ], docker_status: "crit", reachable: false)
    AppSetting.current.update!(vulnerability_alert_severity: "none")
  end

  { "light" => [ "light", "normal" ], "dark" => [ "dark", "normal" ], "light with more contrast" => [ "light", "more" ], "dark with more contrast" => [ "dark", "more" ] }.each do |name, (theme, contrast)|
    test "#{name}: badges, small texts and charts are readable" do
      visit root_path
      execute_script("localStorage.setItem('elio-theme', arguments[0]); localStorage.setItem('elio-contrast', arguments[1])", theme, contrast)
      problems = [ design_path, servers_path, server_groups_path, server_path(servers(:web)), server_path(servers(:web), tab: "firewall"), public_keys_path, activities_path, account_path ].flat_map do |path|
        visit path
        assert_selector "h1"
        evaluate_script("#{RATIOS}([arguments[0], arguments[1], 3])", TEXTS, contrast == "more" ? 7 : 4.5).map { |problem| "#{path}: #{problem}" }
      end
      assert_empty problems, problems.uniq.first(25).join("\n")
    end
  end

  test "the contrast chosen in My account applies at once and stays; the system's is followed otherwise" do
    visit account_path
    select "Contraste renforcé", from: "contrast"
    assert_selector "html.contrast"
    visit servers_path
    assert_selector "html.contrast"
    visit account_path
    assert_select "contrast", selected: "Contraste renforcé"
    select "Comme le système le demande", from: "contrast"
    assert_no_selector "html.contrast"
  end

  teardown do
    visit root_path
    execute_script("localStorage.clear()")
  end
end
