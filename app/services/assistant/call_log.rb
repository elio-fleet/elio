# Writes down each tool an assistant calls (AssistantCall), for one request.
# The tools themselves never write. When the row cannot be written, the call
# fails: nothing is read without a trace.
class Assistant::CallLog
  MAX_TEXT = 200

  def initialize(token:, ip:)
    @token = token
    @ip = ip
  end

  # Runs the tool and returns its response.
  def record(tool, arguments)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    begin
      response = yield
    ensure
      outcome = if response.nil? then "error" elsif response.error? then "refused" else "ok" end
      AssistantCall.create!(user: @token.user, token_name: @token.name, ip: @ip, tool: tool, arguments: readable(arguments), outcome: outcome,
                            duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
                            answer_bytes: Array(response&.content).sum { |part| part[:text].to_s.bytesize })
    end
    response
  end

  private

  # What looks like a secret is not kept here either.
  def readable(arguments) = Assistant::Texts.map(Assistant::Secrets.mask_all(arguments.deep_stringify_keys)) { |text| text.truncate(MAX_TEXT) }
end
