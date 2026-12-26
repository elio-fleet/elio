# Request-scoped attributes: the signed-in user, recorded as the author of
# activities (nil in jobs and automations, shown as "Système").
class Current < ActiveSupport::CurrentAttributes
  attribute :user
  # One change recomputes many servers (Server.refresh_health_together!): their events are notified as one.
  attribute :events_together
  # The enabled DNS sources (Dns.source_integrations), read once per request.
  attribute :dns_sources, :manual_dns_labels
end
