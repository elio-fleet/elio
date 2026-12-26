require "test_helper"

class FailingJobsTest < ActiveSupport::TestCase
  include StubHelpers

  def check(failures)
    stub_method(JobWorkers, :solid_queue?, true) { stub_method(FailingJobs, :failures, failures) { FailingJobs.alert! } }
  end

  def logged = Activity.of_kind(:jobs_failing).order(:id).map { |activity| activity.data["job"] }

  test "a job failing in a loop is logged once a day, each kind apart" do
    check("ScanServerJob" => [ 4, "x" ])
    assert_empty logged

    2.times { check("ScanServerJob" => [ 5, "RuntimeError: boom" ], "Inventory::CollectJob" => [ 1, "x" ]) }
    assert_equal [ "ScanServerJob" ], logged
    assert_equal "« ScanServerJob » a échoué 5 fois en une heure : RuntimeError: boom", Activity.last.summary

    check("Inventory::CollectJob" => [ 9, "y" ])
    travel 25.hours
    check("ScanServerJob" => [ 6, "z" ])
    assert_equal %w[ScanServerJob Inventory::CollectJob ScanServerJob], logged
  end

  test "nothing without Solid Queue" do
    assert_nil FailingJobs.alert!
  end
end
