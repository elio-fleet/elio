# One question an AI assistant may ask (Assistant::Tools::*): its name, its
# parameters (a JSON schema, checked by the SDK) and #answer, which returns
# what the model reads, as JSON. Read-only, from the database only, in
# English: the model translates for its user.
#
# A tool of a category (`category:`) does not exist for the assistants while
# the category is off; a tool that shows data of several ones checks each with
# `reads?`, and says what it left out rather than looking complete.
#
#   class Assistant::Tools::Example < Assistant::Tool
#     describe "example", "What it answers.", properties: { server: SERVER }, required: [ :server ]
#
#     def answer(server:) = { name: find_server(server).name }
#   end
class Assistant::Tool
  # Told to the model, which can correct its request.
  class Refused < StandardError; end

  PER_PAGE = 50
  # Names of servers in one row, and in the reading of a whole answer.
  MAX_NAMES = 10
  MAX_UNREAD = 30
  SERVER = { type: "string", description: "Name of the server in Elio (list_servers gives them)." }.freeze
  GROUP = { type: "string", description: "Name of a group of servers." }.freeze
  SEARCH = { type: "string", minLength: 1, maxLength: 100 }.freeze
  PAGE = { type: "integer", minimum: 1, description: "Page of the results, from 1." }.freeze
  ANNOTATIONS = { read_only_hint: true, destructive_hint: false, idempotent_hint: true, open_world_hint: false }.freeze

  class << self
    attr_reader :tool_name, :category

    def describe(name, description, category: nil, properties: {}, required: [])
      @tool_name = name
      @description = description
      @category = category
      @schema = { type: "object", properties: properties, additionalProperties: false, **(required.any? ? { required: required.map(&:to_s) } : {}) }
    end

    def available?(categories) = category.nil? || categories.include?(category)

    # The same as a tool of the SDK, for one request; `call_log` (Assistant::CallLog) writes down its use.
    def definition(categories:, base_url:, call_log: nil)
      tool = new(categories: categories, base_url: base_url)
      name = tool_name
      MCP::Tool.define(name: name, description: @description, input_schema: @schema, annotations: ANNOTATIONS) do |server_context: nil, **arguments|
        call_log ? call_log.record(name, arguments) { tool.respond(arguments) } : tool.respond(arguments)
      end
    end
  end

  def initialize(categories:, base_url:)
    @categories = categories
    @base_url = base_url
  end

  def respond(arguments)
    data = I18n.with_locale(:en) { answer(**arguments) }
    MCP::Tool::Response.new([ { type: "text", text: JSON.generate(Assistant::Secrets.mask_all(data.compact)) } ])
  rescue Refused => error
    MCP::Tool::Response.new([ { type: "text", text: error.message } ], error: true)
  end

  private

  def reads?(category) = @categories.include?(category.to_s)

  def routes = Rails.application.routes.url_helpers

  def link(path) = "#{@base_url}#{path}"

  def time(value) = value&.utc&.iso8601

  def find_server(name)
    Server.includes(:inventory_snapshots, :server_groups).find_by("lower(name) = ?", name.to_s.strip.downcase) || begin
      close = Server.where("name ILIKE ?", JournalSearch.like(name.to_s.strip)).order(:name).limit(10).pluck(:name)
      raise Refused, "No server is named “#{name}”. #{close.any? ? "Close names: #{close.join(", ")}." : "Use list_servers to see their names."}"
    end
  end

  def find_group(name)
    ServerGroup.find_by("lower(name) = ?", name.to_s.strip.downcase) ||
      raise(Refused, "No group is named “#{name}”. The groups are: #{ServerGroup.order(:name).pluck(:name).join(", ").presence || "none"}.")
  end

  # One page of a list or a relation, with the total: the model knows when it does not see everything.
  def paged(key, collection, page, per_page: PER_PAGE)
    pager = Paginator.new(collection, page: page, per_page: per_page)
    { total: pager.total, page: pager.page, pages: pager.pages, key => pager.records.map { |record| yield record } }
  end

  # The servers a question is about: one, those of a group, or all.
  def servers_in(server: nil, group: nil)
    return [ find_server(server) ] if server

    (group ? Server.in_group(find_group(group)) : Server.all).order(:name).includes(:inventory_snapshots, :server_groups).to_a
  end

  # Of how many servers a category of the inventory was read, since when, and
  # which ones were not: an empty list must not pass for "there is none".
  def coverage(servers, category)
    read, unread = servers.partition { |server| server.inventory(category)&.collected? }
    dates = read.map { |server| server.inventory(category).collected_at }
    { servers_read: read.size, oldest_reading_at: time(dates.min), newest_reading_at: time(dates.max), **named(:servers_never_read, unread, MAX_UNREAD) }.compact
  end

  # The names of some servers, cut on a big fleet (the count is always whole).
  def named(key, servers, limit = MAX_NAMES)
    return {} if servers.empty?

    { key => servers.first(limit).map(&:name), "#{key}_count": (servers.size if servers.size > limit) }.compact
  end

  # The same texts without their addresses when these are not shared: a rule,
  # an event or a command often names one.
  def shareable(value) = reads?(:addresses) ? value : Assistant::Addresses.hide_all(value)

  # Searched as it is shown: a search must not confirm what is masked. Only
  # the texts that match are masked: a fleet has tens of thousands of them.
  def text_found?(query, *texts)
    needle = query.to_s.strip.downcase
    texts.flatten.compact.any? do |text|
      text.to_s.downcase.include?(needle) && shareable(Assistant::Secrets.mask(text.to_s)).downcase.include?(needle)
    end
  end

  # The problems of a server that the categories allow to tell, and how many
  # are left out (its state counts them too).
  def problems(server)
    reasons = Array(server.health_reasons).map { |reason| [ reason, [] ] } + Array(server.docker_reasons).map { |reason| [ reason, %w[docker] ] }
    told, hidden = reasons.partition { |reason, needed| ((needed | Assistant::Reasons.categories(reason)) - @categories).empty? }
    { problems: told.map { |reason, _| { severity: reason["tone"] == "crit" ? "critical" : "warning", text: Inventory::HealthStatus.text(reason) } },
      problems_not_shared: (hidden.size if hidden.any?) }.compact
  end

  # When a category of the inventory was read, and what went wrong at the last try.
  def reading(snapshot)
    return { status: "never_collected" } unless snapshot

    { status: snapshot.status, read_at: time(snapshot.collected_at), last_try_at: (time(snapshot.checked_at) if snapshot.checked_at != snapshot.collected_at),
      problem: (shareable(snapshot.message) if snapshot.message.present?) }.compact
  end
end
