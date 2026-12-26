require "test_helper"

class JobQueuesTest < ActiveSupport::TestCase
  include StubHelpers

  test "the queues in their order of priority, with their counts when known" do
    assert_equal %w[notifications default inventory feeds], JobQueues.states.map(&:name)
    assert_equal [ nil ], JobQueues.states.map(&:waiting).uniq
    since = 5.minutes.ago
    states = stub_method(JobQueues, :counts, [ { "inventory" => 40 }, { "inventory" => since }, { "inventory" => 3 } ]) { JobQueues.states }.index_by(&:name)
    assert_equal [ 40, 3, since ], states["inventory"].then { |state| [ state.waiting, state.running, state.waiting_since ] }
    assert_equal [ 0, 0, nil ], states["feeds"].then { |state| [ state.waiting, state.running, state.waiting_since ] }
  end

  test "an access to remove passes before the inventories, which pass before the downloads" do
    priority = ->(job) { job.priority.to_i }
    server = servers(:web)
    access = ExpireTemporaryAccessesJob.new
    collect = Inventory::CollectJob.new(server)
    import = ImportVulnerabilitiesJob.new("debian", "/x")
    assert_equal %w[default inventory feeds], [ access, collect, import ].map(&:queue_name)
    assert_operator priority.(access), :<, priority.(collect)
    assert_operator priority.(collect), :<, priority.(import)
  end

  test "an automation goes to the queue of its kind" do
    queues = %i[health_check inventory_packages keys_scan vulnerabilities_update uptime_kuma_sync ovh_sync].to_h do |kind|
      job = RunAutomationJob.new(Automation.all_kinds.find { |automation| automation.kind == kind.to_s })
      [ kind, [ job.queue_name, job.priority ] ]
    end
    assert_equal({ health_check: [ "default", 0 ], inventory_packages: [ "inventory", 10 ], keys_scan: [ "inventory", 10 ],
                   vulnerabilities_update: [ "feeds", 20 ], uptime_kuma_sync: [ "default", 0 ], ovh_sync: [ "feeds", 20 ] }, queues)
  end
end
