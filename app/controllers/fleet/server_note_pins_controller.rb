# Pins a note at the top of its server's page (every tab), or unpins it:
# its author or an admin, like deleting it.
class ServerNotePinsController < ApplicationController
  before_action do
    @server = Server.find(params[:server_id])
    @note = @server.notes.find(params[:note_id])
    raise NotAuthorized unless @note.pinnable_by?(current_user)
  end

  def create
    @note.pin!
    redirect_back_or_to journal_path, notice: t("server_note_pins_controller.pinned"), status: :see_other
  end

  def destroy
    @note.unpin!
    redirect_back_or_to journal_path, notice: t("server_note_pins_controller.unpinned"), status: :see_other
  end

  private

  def journal_path = server_path(@server, tab: "journal")
end
