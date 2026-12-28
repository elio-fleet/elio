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

  test "an address next to a colon is hidden too: port, prefix, message" do
    { "203.0.113.7:22 refused" => "[address hidden]:22 refused", "203.0.113.7: timed out" => "[address hidden]: timed out", "from:203.0.113.7" => "from:[address hidden]",
      "2001:db8::7: timed out" => "[address hidden]: timed out", "[2001:db8::7]:443" => "[[address hidden]]:443", "http://203.0.113.7:8080/x" => "http://[address hidden]:8080/x",
      "::ffff:203.0.113.7" => "[address hidden]", "0.0.0.0:80" => "0.0.0.0:80", "127.0.0.1:5432" => "127.0.0.1:5432", "at 12:30:45" => "at 12:30:45" }.each do |text, shown|
      assert_equal shown, Assistant::Addresses.hide(text)
    end
  end
end
