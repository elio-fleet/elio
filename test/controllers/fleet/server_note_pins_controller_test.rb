require "test_helper"

class ServerNotePinsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  def add(body, user: users(:viewer)) = servers(:web).notes.create!(body: body, user: user)

  test "its author pins a note: shown at the top of every tab, still not edited" do
    note = add("Reboot **only** on Sunday")
    sign_in users(:viewer)

    post server_note_pin_path(servers(:web), note), headers: { "Referer" => server_url(servers(:web), tab: "packages") }

    assert_redirected_to server_url(servers(:web), tab: "packages")
    assert_equal "Note épinglée en haut de la page du serveur.", flash[:notice]
    assert note.reload.pinned?
    assert_not note.edited?
    %w[overview packages journal].each do |tab|
      get server_path(servers(:web), tab: tab)
      assert_select "details.folded-notes:not([open])", (tab == "overview" ? 0 : 1), "read once on the overview, folded elsewhere"
      assert_select "#pinned-notes li.pinned-note[data-note=?]", note.id.to_s do
        assert_select ".note-body strong", "only"
        assert_select "a[href=?]", server_path(servers(:web), tab: "journal", anchor: "server_note_#{note.id}")
        assert_select "form[action=?] button.unpin-note", server_note_pin_path(servers(:web), note)
      end
    end
    assert_select "turbo-frame#server_note_#{note.id}" do
      assert_select ".note-pinned", text: /épinglée/
      assert_select "button.unpin-note"
    end
  end

  test "unpinned, the note leaves the top of the page; nothing shown without a pinned note" do
    note = add("x")
    note.pin!
    sign_in users(:viewer)

    delete server_note_pin_path(servers(:web), note)

    assert_redirected_to server_path(servers(:web), tab: "journal")
    assert_not note.reload.pinned?
    get server_path(servers(:web), tab: "journal")
    assert_select "#pinned-notes", 0
    assert_select "turbo-frame#server_note_#{note.id} button.pin-note"
  end

  test "someone else's note: an admin pins it, an operator cannot (no button either)" do
    note = add("x")
    sign_in users(:operator)
    get server_path(servers(:web), tab: "journal")
    assert_select "button.pin-note", 0
    post server_note_pin_path(servers(:web), note)
    assert_response :forbidden
    assert_not note.reload.pinned?

    sign_in users(:one)
    post server_note_pin_path(servers(:web), note)
    assert note.reload.pinned?
  end

  test "a note of another server is not found" do
    note = servers(:db).notes.create!(body: "db", user: users(:viewer))
    sign_in users(:viewer)
    post server_note_pin_path(servers(:web), note)
    assert_response :not_found
  end
end
