# What the rows and cards of the fleet list need besides the servers:
# their load over a day and what their keys tell (servers/_row, servers/_card).
module FleetRows
  private

  def load_fleet_rows(servers)
    @load_history = Inventory::HealthSample.where(server_id: servers.map(&:id)).since(24.hours.ago)
                                           .pluck(:server_id, :load_percent).group_by(&:first).transform_values { |rows| rows.map(&:last).compact }
    @insights = KeyInsights.new
  end
end
