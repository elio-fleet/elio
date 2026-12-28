# Asks a tool of the AI assistants as /mcp does, with the categories open.
module AssistantHelpers
  # The answer (parsed JSON), or the message of a refusal.
  def ask(tool_name, categories: Assistant::CATEGORIES, **arguments)
    tool = Assistant::Endpoint.tools(categories, base_url: "https://elio.example").find { |candidate| candidate.name_value == tool_name }
    raise ArgumentError, "no tool #{tool_name} with #{categories}" unless tool

    tool.input_schema.validate_arguments(arguments)
    response = tool.call(**arguments)
    text = response.content.sole[:text]
    response.error? ? text : JSON.parse(text)
  end

  def inventory!(server, category, data, at: 10.minutes.ago)
    server.inventory_snapshots.create!(category: category, status: "ok", data: data, collected_at: at, checked_at: at)
  end

  def reason(key, tone: "warn", **params) = { "tone" => tone, "key" => key, "params" => params.stringify_keys }
end
