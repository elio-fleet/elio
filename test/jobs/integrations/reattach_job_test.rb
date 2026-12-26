require "test_helper"

class Integrations::ReattachJobTest < ActiveJob::TestCase
  include UptimeKumaHelpers

  test "the DNS records follow the new address of a server at once; the extensions already synchronized run again" do
    Integration.create!(kind: "ovh", enabled: false, last_synced_at: 1.hour.ago).update_columns(enabled: true)
    enable_uptime_kuma # never synchronized: its first synchronization stays its own
    Current.dns_sources = nil
    DnsRecord.unscoped.insert_all!([ { source: "ovh", source_id: "1", zone: "example.com", name: "new.example.com", record_type: "A", value: "203.0.113.77" } ])
    servers(:web).update_columns(ip_addresses: [ "203.0.113.77" ])

    assert_enqueued_jobs(1, only: Integrations::SyncJob) { Integrations::ReattachJob.perform_now }
    assert_equal servers(:web), DnsRecord.unscoped.find_by!(name: "new.example.com").server
  end
end
