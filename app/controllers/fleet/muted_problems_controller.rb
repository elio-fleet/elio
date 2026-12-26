# The problems set aside (MutedProblem): the list for the fleet, setting one
# aside from a server's "To handle" (seen for a few days at once, ignored
# through a form that asks why), and taking it back.
class MutedProblemsController < ApplicationController
  require_permission :operate, except: :index
  before_action :set_server, except: :index
  before_action :set_reason, only: %i[new create]

  def index
    @pager = paginate(MutedProblem.active.recent.includes(:server, :user), per_page: 50)
  end

  def new
    @problem = MutedProblem.new
  end

  def create
    days = params[:days].presence && MutedProblem::DAYS.find { |allowed| allowed == params[:days].to_i }
    records = MutedProblem.mute!(@server, @reason, user: current_user, days: days, note: params.dig(:muted_problem, :note))
    if (@problem = records.find { |record| record.errors.any? })
      return render :new, status: :unprocessable_entity
    end

    records.each { |record| Activity.record!(:problem_muted, server: @server, reason: record.reason, until: record.until&.iso8601, note: record.note) }
    redirect_to server_path(@server, anchor: "server-attention"), notice: (days ? t("muted_problems_controller.seen", count: days) : t("muted_problems_controller.ignored")), status: :see_other
  end

  def destroy
    problem = @server.muted_problems.find(params[:id])
    problem.destroy!
    @server.refresh_health!(log: false)
    Activity.record!(:problem_unmuted, server: @server, reason: problem.reason)
    redirect_back_or_to server_path(@server, anchor: "server-attention"), notice: t("muted_problems_controller.back"), status: :see_other
  end

  private

  def set_server = @server = Server.find(params[:server_id])

  # Among what the server has now, never a text sent by the browser.
  def set_reason
    @reason = (Array(@server.health_reasons) + Array(@server.docker_reasons)).find { |reason| MutedProblem.mutable?(reason) && MutedProblem.token(reason) == params[:problem] }
    redirect_to server_path(@server, anchor: "server-attention"), alert: t("muted_problems_controller.gone"), status: :see_other unless @reason
  end
end
