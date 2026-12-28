# The DNS of the fleet. Made of host names and addresses, so it needs both
# categories.
class Assistant::Tools::ListDnsRecords < Assistant::Tool
  PROBLEMS = %w[outside_fleet unattached conflicting dangling].freeze

  describe "list_dns_records", "The A, AAAA and CNAME records Elio reads from the DNS sources, and the server each one leads to.", category: "extensions",
           properties: { server: SERVER, search: SEARCH.merge(description: "Part of the name, of the value or of the name of the server; an IP address gives every name that leads to it."), zone: { type: "string" },
                         problem: { type: "string", enum: PROBLEMS, description: "outside_fleet: an address of no server; unattached: leads to no server; conflicting: differs between two sources; " \
                                                                                 "dangling: a CNAME to a name that does not exist." }, page: PAGE }

  def self.available?(categories) = super && categories.include?("addresses") && Dns.enabled?

  def answer(server: nil, search: nil, zone: nil, problem: nil, page: 1)
    records = DnsRecord.preload(:server).order(:zone, :name, :record_type, :source, :value)
    records = records.where(server: find_server(server)) if server
    records = records.where(zone: zone.downcase) if zone
    records = records.merge(DnsRecord.public_send(problem)) if problem
    records = search(records, search) if search
    { **paged(:records, records, page) { |record|
        { name: record.name, type: record.record_type, value: record.value, ttl: record.ttl, source: record.source_label, disabled: (true if record.disabled), server: record.server&.name }.compact
      }, sources: Dns.sources.map { |source| { name: source.label, synchronized_at: time(source.last_synced_at) }.compact }, url: link(routes.dns_records_path) }
  end

  private

  def search(records, text)
    names = DnsRecord.names_pointing_to(text)
    names ? records.where(name: names) : records.left_joins(:server).where("dns_records.name ILIKE :q OR dns_records.value ILIKE :q OR servers.name ILIKE :q", q: JournalSearch.like(text.strip))
  end
end
