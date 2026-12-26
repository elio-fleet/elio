require "test_helper"

class Ssh::LoginReviewTest < ActiveSupport::TestCase
  def review(root, password, keyboard = "no")
    Ssh::LoginReview.new("permitrootlogin" => root, "passwordauthentication" => password, "kbdinteractiveauthentication" => keyboard)
  end

  def keys(...) = review(...).points.map(&:key)

  test "passwords open the server, for root too unless it needs a key" do
    assert_equal %i[passwords root_with_password], keys("yes", "yes")
    assert_equal %i[passwords root_with_key], keys("prohibit-password", "yes")
    assert_equal %i[passwords no_root], keys("no", "yes")
    assert review("no", "yes").warnings?
  end

  test "PasswordAuthentication off with the keyboard-interactive left on still takes passwords" do
    assert_equal %i[passwords root_with_password], keys("yes", "no", "yes")
  end

  test "keys only" do
    assert_equal %i[no_passwords root_with_key], keys("yes", "no")
    assert_equal %i[no_passwords root_with_key], keys("without-password", "no")
    assert_not review("yes", "no").warnings?
  end

  test "nothing is said when sshd did not answer" do
    assert_not Ssh::LoginReview.new({}).known?
    assert_empty Ssh::LoginReview.new({}).points
  end
end
