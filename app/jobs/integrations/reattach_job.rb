# The addresses of a server changed (Inventory::Collection): what the
# extensions attach by address is attached again now, rather than at their
# next synchronization, hours later. One run for the servers that change
# together (the first inventory of a fleet).
class Integrations::ReattachJob < ApplicationJob
  queue_as :default

  DELAY = 1.minute
  BY_ADDRESS = %w[uptime_kuma ovh coolify].freeze

  def self.schedule
    set(wait: DELAY).perform_later if Rails.cache.write("integrations/reattach", true, unless_exist: true, expires_in: DELAY)
  end

  def perform
    Dns::Store.reattach if Dns.enabled?
    Integration.enabled_kinds.select { |integration| integration.kind.in?(BY_ADDRESS) && integration.last_synced_at }
               .each { |integration| Integrations::SyncJob.perform_later(integration) }
  end
end
