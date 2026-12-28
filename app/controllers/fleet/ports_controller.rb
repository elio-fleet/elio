# Public ports of the whole fleet (Inventory::PortAnalysis of each server),
# filterable by group and port (?group=, ?q= — not ?port=, a URL option of Rails), unexpected ones first.
class PortsController < ApplicationController
  PER_PAGE = 100

  def index
    @groups = ServerGroup.order(:name)
    @group = @groups.find { |group| group.id.to_s == params[:group].to_s } if params[:group].present?
    @port = params[:q].to_s[/\d+/]&.to_i
    servers = (@group ? Server.in_group(@group) : Server.all).order(:name).includes(:inventory_snapshots, :server_groups)
    @analyses = servers.map { |server| Inventory::PortAnalysis.new(server) }
    @rows = Inventory::PortAnalysis.exposed(@analyses, port: @port)
    @without_inventory = @analyses.reject(&:collected?).map(&:server)
    @pager = paginate(@rows, per_page: PER_PAGE)
    @rows = @pager.records
  end
end
