# What happened to a server during the period of its charts, to draw it on
# them: reboots, system upgrades and Coolify deployments (from its journal).
class Inventory::ChartEvents
  Event = Data.define(:type, :at, :text)

  TYPES = { "server_rebooted" => :reboot, "os_upgraded" => :reboot, "coolify_deployed" => :deployment, "coolify_deploy_failed" => :deploy_failed }.freeze
  MAX = 200 # the newest ones

  def self.between(server, from, to)
    Activity.where(server: server, kind: TYPES.keys, created_at: from..to).includes(:server).order(created_at: :desc).limit(MAX).filter_map do |activity|
      at = happened_at(activity)
      Event.new(type: TYPES.fetch(activity.kind), at: at, text: activity.summary) if at.between?(from, to)
    end.sort_by(&:at)
  end

  # A reboot is noticed at the next inventory; the server says when it was.
  def self.happened_at(activity)
    Time.zone.parse(activity.data["booted_at"].to_s) || activity.created_at
  rescue ArgumentError
    activity.created_at
  end
  private_class_method :happened_at
end
