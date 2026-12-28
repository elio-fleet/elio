require "test_helper"

class OvhHelperTest < ActionView::TestCase
  test "a rule tells what narrows it" do
    I18n.with_locale(:en) do
      assert_equal "0 allow tcp (established connections only)", ovh_firewall_rule({ "sequence" => 0, "action" => "permit", "protocol" => "tcp", "tcpOption" => "established" })
      assert_equal "1 deny udp eq 53 (source port eq 53) (fragments only)",
                   ovh_firewall_rule({ "sequence" => 1, "action" => "deny", "protocol" => "udp", "destinationPort" => "eq 53", "sourcePort" => "eq 53", "fragments" => true })
    end
  end
end
