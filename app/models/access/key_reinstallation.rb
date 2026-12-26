# After Elio's key was regenerated: the servers added before the new key that
# have not accepted it yet, to repair one by one (shown on the settings page
# until none is left). A rotation installs the key itself: nothing to repair.
class KeyReinstallation
  STATES = %i[refused unreachable unchecked].freeze
  TONES = { refused: :crit, unreachable: :off, unchecked: :warn }.freeze
  SHOWN = 12

  def self.state_label(state, count) = I18n.t("key_reinstallation.states.#{state}", count: count)

  def initialize(key)
    @key = key
  end

  def needed? = todo.any?

  def total = servers.size

  def done = servers - todo

  def todo = @todo ||= servers.reject { |server| accepted?(server) }

  # { state => [servers] } of the servers left, in STATES order.
  def by_state = todo.group_by { |server| state(server) }.sort_by { |state, _| STATES.index(state) }.to_h

  private

  def servers
    @servers ||= @key.nil? || KeyRotation.exists?(new_key_id: @key.id) ? [] : Server.where(created_at: ...@key.created_at).order(:name).to_a
  end

  def accepted?(server)
    (server.ssh_ok == true && since_key?(server.ssh_checked_at)) || since_key?(server.inventoried_at)
  end

  def state(server)
    return :unreachable if server.reachable == false

    server.ssh_ok == false && since_key?(server.ssh_checked_at) ? :refused : :unchecked
  end

  def since_key?(time) = time.present? && time > @key.created_at
end
