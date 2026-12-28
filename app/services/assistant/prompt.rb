# The prompts of the server page (ServerPrompt), offered by the assistant
# itself: the user picks "harden_ssh" and a server instead of copying the text
# from Elio. Same text, in the language of the user, with the secrets masked.
#
# A prompt mixes several categories of data: it exists only while they are all
# open, rather than with holes that would mislead the model.
class Assistant::Prompt < Assistant::Tool
  Kind = Data.define(:kind, :categories, :description)

  ALL = {
    "propose_monitors" => Kind.new(:monitors, %w[addresses services docker firewall extensions], "Which Uptime Kuma probes to create for a server."),
    "propose_firewall_rules" => Kind.new(:firewall, %w[addresses services docker firewall extensions], "Which firewall rules to set on a server, from what it exposes."),
    "update_procedure" => Kind.new(:updates, %w[addresses packages services docker vulnerabilities extensions], "How to install the pending updates of a server, step by step."),
    "harden_ssh" => Kind.new(:ssh, %w[addresses firewall ssh_access], "How to harden the SSH access of a server.")
  }.freeze

  # The prompts of the SDK, for one request.
  def self.definitions(categories:, base_url:, locale:, call_log: nil)
    prompt = new(categories: categories, base_url: base_url)
    ALL.select { |_, kind| (kind.categories - categories).empty? }.map do |name, kind|
      MCP::Prompt.define(name: name, title: I18n.t("server_prompts.#{kind.kind}.title", locale: locale), description: kind.description,
                         arguments: [ MCP::Prompt::Argument.new(name: "server", description: SERVER[:description], required: true) ]) do |arguments, server_context: nil|
        asked = arguments.slice(:server)
        answer = -> { prompt.respond(kind.kind, asked[:server], locale) }
        response = call_log ? call_log.record(name, asked, &answer) : answer.call
        text = response.content.sole[:text]
        raise MCP::Server::RequestHandlerError.new(text, nil, error_type: :invalid_params, error_code: JsonRpcHandler::ErrorCode::INVALID_PARAMS) if response.error?

        MCP::Prompt::Result.new(description: kind.description, messages: [ MCP::Prompt::Message.new(role: "user", content: MCP::Content::Text.new(text)) ])
      end
    end
  end

  # The same response as a tool, so that its use is written down the same way.
  def respond(kind, server, locale)
    text = I18n.with_locale(locale) { ServerPrompt.new(find_server(server)).public_send(kind) }
    MCP::Tool::Response.new([ { type: "text", text: Assistant::Secrets.mask(text) } ])
  rescue Refused => error
    MCP::Tool::Response.new([ { type: "text", text: error.message } ], error: true)
  end
end
