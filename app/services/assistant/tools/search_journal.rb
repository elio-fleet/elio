# "What happened on web-01 last night?"
class Assistant::Tools::SearchJournal < Assistant::Tool
  # A text is searched in what is shown, so in Ruby, among the last events that may match.
  SEARCHED = 2_000

  describe "search_journal", "The events Elio recorded, the most recent first: servers down, services failing, packages changed, keys added, settings changed…", category: "journal",
           properties: { server: SERVER, search: SEARCH.merge(description: "Text to find in the events."), from: { type: "string", format: "date", description: "First day, e.g. 2026-12-01." },
                         to: { type: "string", format: "date", description: "Last day, included." }, category: { type: "string", enum: Activity::CATEGORIES.map(&:to_s) },
                         severity: { type: "string", enum: Activity::SEVERITIES.map(&:to_s), description: "This severity or a more serious one." }, page: PAGE }

  def answer(server: nil, search: nil, from: nil, to: nil, category: nil, severity: nil, page: 1)
    scope = Activity.recent.includes(:user, :server, :public_key).where(kind: Assistant::Events.kinds(@categories))
    scope = scope.where(server: find_server(server)) if server
    scope = scope.in_category(category) if category
    scope = scope.at_least(severity) if severity
    scope = JournalSearch.new({ from: day(from), to: day(to), q: search }).apply(scope, Activity)
    { **(search ? found(scope, search, page) : paged(:events, scope, page) { |activity| row(activity) }), url: link(routes.activities_path) }
  end

  private

  def day(value)
    Date.iso8601(value).iso8601 if value
  rescue Date::Error
    raise Refused, "“#{value}” is not a day: write it as 2026-12-31."
  end

  def found(scope, search, page)
    activities = scope.limit(SEARCHED).to_a
    rows = activities.map { |activity| row(activity) }.select { |row| text_found?(search, row.values_at(:event, :details, :server, :author)) }
    { **paged(:events, rows, page) { |row| row }, only_the_last_events_were_searched: (SEARCHED if activities.size == SEARCHED) }.compact
  end

  def row(activity)
    readable = Assistant::Events.readable?(activity, @categories)
    { at: time(activity.created_at), event: activity.label, severity: activity.severity.to_s, server: activity.server_name,
      details: (shareable(activity.summary) if readable), details_not_shared: (true unless readable),
      author: activity.user&.email, url: link(routes.activity_path(activity)) }.compact
  end
end
