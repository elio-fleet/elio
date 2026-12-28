# Scheduled tasks of the whole fleet (Inventory::Collectors::ScheduledTasks):
# "which servers run backup.sh?" (?q= on the command, timer, unit, file),
# filters by group and state (?state=failed|late), problems first.
class ScheduledTasksController < ApplicationController
  PER_PAGE = 100
  STATES = %w[failed late].freeze

  def index
    @groups = ServerGroup.order(:name)
    @group = @groups.find { |group| group.id.to_s == params[:group].to_s } if params[:group].present?
    @q = params[:q].to_s.strip.first(100)
    @state = params[:state].presence_in(STATES)
    servers = (@group ? Server.in_group(@group) : Server.all).order(:name).includes(:inventory_snapshots).to_a
    @without_inventory = servers.reject { |server| server.inventory("scheduled_tasks")&.collected? }
    rows = servers.flat_map { |server| Inventory::ScheduledTask.of(server) }
    rows.select! { |row| row.public_send(:"#{@state}?") } if @state
    rows.select! { |row| row.matches?(@q) } if @q.present?
    @pager = paginate(rows.sort_by(&:sort_key), per_page: PER_PAGE)
    @rows = @pager.records
  end
end
