# A problem of a server that the team set aside: "seen" until a date (it comes
# back by itself), or ignored for good, with a note. It no longer counts in
# the health or Docker state (Inventory::HealthStatus, DockerStatus), nor in
# what is to handle, and its events are no longer notified (NotifyActivityJob);
# the journal keeps them. A warning set aside comes back at once if it turns
# critical.
#
# A reason about several units, containers or timers is set aside one by one,
# so that another one failing later is a new problem. So are the CVEs and the
# images, from their own pages: a CVE (the server's packages and its images),
# or an image kept at its version on purpose (its updates and its CVEs). Their
# alerts come back if CISA lists the CVE as exploited (unless it already was).
class MutedProblem < ApplicationRecord
  DAYS = [ 1, 7, 30 ].freeze

  # Reasons about named items, one or several => their family, whose single reason is SINGLE_KEYS.
  FAMILIES = {
    "health.service_failed" => "unit_failed", "health.units_failed" => "unit_failed", "health.units_failed_more" => "unit_failed",
    "health.timer_failed" => "timer_failed", "health.timers_failed" => "timer_failed", "health.timer_late" => "timer_late", "health.timers_late" => "timer_late",
    "health.container_looping" => "container_looping", "health.containers_looping" => "container_looping",
    "health.container_unhealthy" => "container_unhealthy", "health.containers_unhealthy" => "container_unhealthy",
    "health.container_missing" => "container_missing", "health.containers_missing" => "container_missing",
    "health.cve" => "cve", "health.image" => "image"
  }.freeze
  SINGLE_KEYS = Hash.new { |_, family| "health.#{family}" }.merge("unit_failed" => "health.service_failed").freeze

  # Not set aside here: Elio can no longer read the server (key_refused), the
  # ports have their expected list, and the CVEs and images are counted
  # together, a new one would go unseen.
  EXCLUDED = %w[health.key_refused health.port_unexpected health.ports_unexpected health.vulnerability health.vulnerabilities
                health.image_vulnerabilities health.images_to_update].freeze

  # Not muted: the CVE of the row, or its image, is not set aside on its server.
  ALERTING_ROWS = <<~SQL.squish.freeze
    NOT EXISTS (
      SELECT 1 FROM muted_problems
      WHERE muted_problems.server_id = server_vulnerabilities.server_id
        AND muted_problems.subject IN ('cve ' || server_vulnerabilities.cve, 'image ' || server_vulnerabilities.image)
        AND (muted_problems.until IS NULL OR muted_problems.until >= :now)
        AND (muted_problems.reason->>'tone' = 'crit'
             OR NOT EXISTS (SELECT 1 FROM cve_ratings WHERE cve_ratings.cve = server_vulnerabilities.cve AND cve_ratings.exploited))
    )
  SQL

  # The events of a problem: kind => [family or reason key, name in the activity, name in the reason].
  EVENTS = {
    "service_failed" => [ "unit_failed", "service" ], "service_recovered" => [ "unit_failed", "service" ],
    "scheduled_task_failed" => [ "timer_failed", "task" ], "scheduled_task_late" => [ "timer_late", "task" ],
    "container_restarting" => [ "container_looping", "container" ], "container_unhealthy" => [ "container_unhealthy", "container" ],
    "container_stopped" => [ "container_missing", "container" ], "container_started" => [ "container_missing", "container" ],
    "image_update_available" => [ "image", "image" ],
    "monitor_down" => [ "integrations.uptime_kuma.health.monitor_down", "monitor", "name" ], "monitor_up" => [ "integrations.uptime_kuma.health.monitor_down", "monitor", "name" ],
    "coolify_backup_failed" => [ "integrations.coolify.health.backup_failed", "database", "database" ],
    "coolify_deploy_failed" => [ "integrations.coolify.health.deploy_failed", "application", "application" ]
  }.freeze

  belongs_to :server
  belongs_to :user, optional: true

  normalizes :note, with: ->(value) { value.squish.presence }

  validates :subject, presence: true
  validates :note, presence: true, if: :ignored?
  validates :note, length: { maximum: 500 }

  scope :active, -> { where(until: nil).or(where(until: Time.current..)) }
  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def self.mutable?(reason) = reason.is_a?(Hash) && reason["key"].present? && EXCLUDED.exclude?(reason["key"])

  # { subject => the reason about it alone } of a stored reason.
  def self.subjects(reason)
    family = FAMILIES[reason["key"]]
    return { identity_subject(reason["key"], reason["params"]) => reason } unless family

    names(reason).to_h { |name| [ item_subject(family, name), { "tone" => reason["tone"], "key" => SINGLE_KEYS[family], "params" => { "name" => name } } ] }
  end

  # Identifies a reason in a form: still the same when its measures change.
  def self.token(reason) = Digest::SHA256.hexdigest(subjects(reason).keys.sort.join("\n")).first(16)

  def self.item_subject(family, name) = "#{family} #{name.to_s.delete_suffix(".service").delete_suffix(".timer")}"

  def self.identity_subject(key, params)
    "#{key} #{(params || {}).to_h.stringify_keys.except(*Inventory::HealthStatus::MEASURES, *Inventory::HealthStatus::DETAILS).sort.to_json}"
  end

  def self.names(reason)
    params = reason["params"] || {}
    Array(params["names_all"]).presence || [ params["name"], *params["names"], *params["first_names"] ].compact
  end

  # The reason to set aside a CVE of a server, nil when the server does not have it.
  def self.cve_reason(server, cve)
    return unless server.server_vulnerabilities.exists?(cve: cve)

    { "tone" => CveRating.exists?(cve: cve, exploited: true) ? "crit" : "warn", "key" => SINGLE_KEYS["cve"], "params" => { "name" => cve } }
  end

  # The same for an image of its Docker inventory, by its reference.
  def self.image_reason(server, reference)
    images = Array(server.inventory("docker")&.data&.dig("images"))
    { "tone" => "warn", "key" => SINGLE_KEYS["image"], "params" => { "name" => reference } } if images.any? { |image| image["reference"] == reference }
  end

  # Whether this event is about a problem set aside on its server.
  def self.cover?(activity)
    about, from, to = EVENTS[activity.kind]
    name = activity.data[from] if about
    return false if name.blank? || activity.server_id.nil?

    active.exists?(server_id: activity.server_id, subject: to ? identity_subject(about, { to => name }) : item_subject(about, name))
  end

  # Sets a reason aside, for `days`, or ignored without. Returns the records, invalid ones included.
  def self.mute!(server, reason, user:, days: nil, note: nil)
    records = subjects(reason).map do |subject, single|
      server.muted_problems.find_or_initialize_by(subject: subject).tap { |record| record.assign_attributes(reason: single, user: user, until: days&.days&.from_now, note: note) }
    end
    return records unless records.all?(&:valid?)

    transaction { records.each(&:save!) }
    server.refresh_health!(log: false)
    records
  end

  # The "seen" ones whose time is up count again: the health is computed
  # again, and logged as the problem it is. Run every minute (RunDueAutomationsJob).
  def self.expire!
    where(until: ..Time.current).includes(:server).group_by(&:server).each do |server, records|
      records.each(&:destroy!)
      server.refresh_health!
    end
  end

  # What is set aside on a server, asked by the computation of its health.
  class Filter
    def initialize(server) = @tones = server.muted_problems.active.to_h { |problem| [ problem.subject, problem.reason["tone"] ] }

    # A stored or computed reason, muted unless it became critical since.
    def mute?(reason)
      return false if @tones.empty?

      key = reason["key"]
      return false if MutedProblem::FAMILIES.key?(key) # already without its muted items (names)

      subject = MutedProblem.identity_subject(key, reason["params"])
      @tones.key?(subject) && !(reason["tone"] == "crit" && @tones[subject] != "crit")
    end

    def names(family, names) = @tones.empty? ? names : names.reject { |name| @tones.key?(MutedProblem.item_subject(family, name)) }
  end

  def ignored? = self.until.nil?

  def text = Inventory::HealthStatus.text(reason)

  def author_name = user&.email || I18n.t("activity.system")
end
