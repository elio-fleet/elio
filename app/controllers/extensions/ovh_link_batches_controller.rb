# Attaches several OVHcloud resources at once (the boxes ticked on the
# Hosting page) to one server or to none (server_id "none"), as
# OvhLinksController does for one: kept across synchronizations.
class OvhLinkBatchesController < ApplicationController
  include RequiresIntegration

  NONE = "none".freeze

  requires_integration :ovh
  require_permission :operate

  def create
    resources = OvhResource.where(id: Array.wrap(params[:resource_ids]).grep(String)).includes(:server).to_a
    return redirect_back_or_to(ovh_path, alert: t("ovh_link_batches_controller.none_selected")) if resources.empty? || params[:server_id].blank?

    server = Server.find(params[:server_id]) unless params[:server_id] == NONE
    previous = resources.filter_map(&:server)
    OvhResource.transaction { resources.each { |resource| resource.attach_by_hand!(server, user: current_user, integration: @integration) } }
    [ *previous, server ].compact.uniq.each(&:refresh_health!)

    redirect_back_or_to ovh_path, notice: server ? t("ovh_link_batches_controller.attached", count: resources.size, server_name: server.name) : t("ovh_link_batches_controller.detached", count: resources.size)
  end
end
