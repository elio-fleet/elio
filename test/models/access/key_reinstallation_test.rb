require "test_helper"

class KeyReinstallationTest < ActiveSupport::TestCase
  setup { Server.update_all(created_at: 1.week.ago) }

  test "the servers older than the key, by what is left to do" do
    ssh_keys(:main).update_columns(created_at: 1.hour.ago)
    servers(:web).update_columns(ssh_ok: false, ssh_checked_at: 1.minute.ago, reachable: true)
    servers(:db).update_columns(ssh_ok: true, ssh_checked_at: 1.day.ago, reachable: true)
    servers(:backup).update_columns(ssh_ok: false, ssh_checked_at: 1.minute.ago, reachable: false)
    reinstallation = KeyReinstallation.new(ssh_keys(:main))
    assert_equal({ refused: [ servers(:web) ], unreachable: [ servers(:backup) ], unchecked: [ servers(:db) ] }, reinstallation.by_state)

    # A server inventoried with this key has it, even if it fails today.
    Server.update_all(inventoried_at: 10.minutes.ago)
    assert_not KeyReinstallation.new(ssh_keys(:main)).needed?
  end

  test "nothing to repair after a rotation, for a newer server or without a key" do
    ssh_keys(:main).update_columns(created_at: 1.hour.ago)
    KeyRotation.create!(new_key: ssh_keys(:main), servers_count: 3)
    assert_not KeyReinstallation.new(ssh_keys(:main)).needed?
    assert_not KeyReinstallation.new(nil).needed?

    KeyRotation.delete_all
    Server.update_all(created_at: 1.minute.ago)
    assert_not KeyReinstallation.new(ssh_keys(:main)).needed?
  end
end
