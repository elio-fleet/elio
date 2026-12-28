require "test_helper"

# What must hold for every tool, those to come included.
class Assistant::EndpointTest < ActiveSupport::TestCase
  include UptimeKumaHelpers
  include OvhHelpers
  include GandiHelpers
  include CoolifyHelpers

  def definitions(categories = Assistant::CATEGORIES) = Assistant::Endpoint.tools(categories, base_url: "https://elio.example")

  setup { [ enable_uptime_kuma, enable_ovh, enable_gandi, enable_coolify ] }

  test "every tool file is served, with a unique name, a description and read-only" do
    files = Dir[Rails.root.join("app/services/assistant/tools/*.rb")].map { |file| File.basename(file, ".rb").camelize }
    assert_equal files.sort, Assistant::Endpoint::TOOLS.sort
    assert_equal definitions.map(&:name_value).uniq.size, Assistant::Endpoint::TOOLS.size

    definitions.each do |tool|
      assert_equal [ true, false ], tool.annotations_value.to_h.values_at(:readOnlyHint, :destructiveHint), tool.name_value
      assert_operator tool.description_value.length, :>, 30
      assert_equal false, tool.input_schema_value.to_h[:additionalProperties], "#{tool.name_value}: an unknown parameter must be refused, not ignored"
    end
  end

  test "the categories of the tools exist, and a closed one hides its tools" do
    Assistant::Endpoint.tool_classes.filter_map(&:category).each { |category| assert_includes Assistant::CATEGORIES, category }
    assert_equal Assistant::Endpoint.tool_classes.select { |tool| tool.category.nil? }.map(&:tool_name), definitions([]).map(&:name_value)
  end

  test "a tool of an extension exists only while it is on" do
    tools = %w[list_monitors list_dns_records list_hosting list_applications]
    assert_empty tools - definitions.map(&:name_value)
    assert_not_includes definitions(%w[extensions]).map(&:name_value), "list_dns_records", "the DNS is made of addresses"
    Integration.update_all(enabled: false)
    Current.reset
    assert_empty tools & definitions.map(&:name_value)
  end
end
