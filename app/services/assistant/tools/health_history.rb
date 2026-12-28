# How the load, memory and fullest disk of a server moved.
class Assistant::Tools::HealthHistory < Assistant::Tool
  # Enough to see a shape, few enough to read.
  POINTS = 48
  MEASURES = %w[load memory disk].freeze

  describe "health_history", "The load, memory and fullest disk of a server over time, in percent: lowest, average, highest, and the points to see the trend.",
           properties: { server: SERVER, period: { type: "string", enum: Inventory::HealthHistory::PERIODS.keys, description: "24h by default. The long ones depend on how long Elio keeps the history." } },
           required: [ :server ]

  def answer(server:, period: Inventory::HealthHistory::DEFAULT)
    kept = Inventory::HealthHistory.available_periods.keys
    raise Refused, "Elio does not keep the history that long. Possible periods: #{kept.join(", ")}." unless kept.include?(period)

    server = find_server(server)
    points = Inventory::HealthHistory.new(server, period: period).points
    { server: server.name, period: period, measures: points.size, summary: summary(points), columns: [ "at", *MEASURES.map { |name| "#{name}_percent" } ],
      points: points.in_groups(POINTS, false).compact_blank.map { |group| [ time(group.last.first), *(1..3).map { |index| average(group, index) } ] },
      url: link(routes.server_path(server, tab: "overview", period: period)) }
  end

  private

  def summary(points)
    MEASURES.each_with_index.filter_map do |name, index|
      values = points.filter_map { |point| point[index + 1] }
      highest = points.filter_map { |point| point[index + 4] || point[index + 1] }.max
      [ name, { lowest: values.min.round(1), average: (values.sum / values.size).round(1), highest: highest.round(1), latest: values.last.round(1) } ] if values.any?
    end.to_h
  end

  def average(group, index)
    values = group.filter_map { |point| point[index] }
    (values.sum / values.size).round(1) if values.any?
  end
end
