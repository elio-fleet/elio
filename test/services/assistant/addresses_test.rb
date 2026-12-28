require "test_helper"

class Assistant::AddressesTest < ActiveSupport::TestCase
  test "the addresses of a text are hidden, those that tell nothing are kept" do
    {
      "allow from 203.0.113.7 to any port 22" => "allow from [address hidden] to any port 22",
      "198.51.100.0/24, 2001:db8::1 and fe80::1%eth0" => "[address hidden]/24, [address hidden] and [address hidden]%eth0",
      "Down at 12:30:45, seen from 203.0.113.7." => "Down at 12:30:45, seen from [address hidden].",
      "0.0.0.0:80, [::]:80, 127.0.0.1:5432" => "0.0.0.0:80, [::]:80, 127.0.0.1:5432",
      "MAC aa:bb:cc:dd:ee:ff, version 6.1.0-25, Foo::Bar" => "MAC aa:bb:cc:dd:ee:ff, version 6.1.0-25, Foo::Bar"
    }.each { |text, expected| assert_equal expected, Assistant::Addresses.hide(text) }
  end

  test "a long text stays fast" do
    [ ":" * 50_000, "1." * 25_000, "a:" * 25_000 ].each do |text|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Assistant::Addresses.hide(text)
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2, text.first(4)
    end
  end
end
