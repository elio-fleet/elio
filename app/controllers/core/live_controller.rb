# What changed since the page was drawn, asked every few seconds while
# something runs (else every half minute) by live_controller.js: the counts
# of the sidebar, the rows of the fleet list that were read again, a message
# when a run started by the reader ends. Only the pieces that changed are
# sent (Turbo Streams): the page, its scroll and its forms stay.
class LiveController < ApplicationController
  include FleetRows

  # Seconds before the next question: while a run is under way, else.
  BUSY = 4
  IDLE = 30
  MAX_ROWS = 100
  # A tab left asleep does not get every message of the night.
  MAX_AGE = 10.minutes

  # Asked by the page, not by the reader: it must not keep the session open
  # (the user is signed out after the usual time without activity). First of
  # all: finding the user is what counts as an activity.
  prepend_before_action { request.env["devise.skip_trackable"] = true }

  def show
    @now = Time.current
    @since = [ Time.zone.at(params[:since].to_f), MAX_AGE.ago ].max
    @counts = SidebarCounts.new
    streams = [ *count_streams, *row_streams, *run_streams ]
    render json: { at: @now.to_f, next: BackgroundTask.unfinished.exists? ? BUSY : IDLE, counts: counts_digest, streams: streams.join }
  end

  private

  def count_streams
    return [] if params[:counts] == counts_digest

    @counts.to_h.map { |entry, count| turbo_stream.replace(helpers.sidebar_count_id(entry), helpers.sidebar_count(entry, count)) }
  end

  def counts_digest
    @counts_digest ||= Digest::SHA256.hexdigest(@counts.to_h.map { |entry, count| [ entry, count&.value, count&.tone ] }.to_json).first(12)
  end

  # The servers on screen whose inventory or state was read since.
  def row_streams
    grid = params[:view] == "grid"
    ids = params[:servers].to_s.split(",").first(MAX_ROWS)
    return [] if ids.empty?

    read = Inventory::Snapshot.where(checked_at: @since..).select(:server_id)
    servers = Server.where(id: ids).merge(Server.where(id: read).or(Server.where(last_checked_at: @since..))).includes(:server_groups, :inventory_snapshots).to_a
    return [] if servers.empty?

    load_fleet_rows(servers)
    servers.map do |server|
      if grid
        turbo_stream.replace(helpers.dom_id(server, :card), partial: "servers/card", formats: [ :html ], locals: { server: server })
      else
        turbo_stream.replace(helpers.dom_id(server), partial: "servers/row", formats: [ :html ], locals: { server: server, selectable: can?(:operate) })
      end
    end
  end

  # The runs the reader started that ended since, except the one they are watching.
  def run_streams
    BackgroundTask.finished.where(user: current_user, finished_at: @since...@now).where.not(id: params[:run].presence).order(:finished_at).last(3).map do |run|
      turbo_stream.append("flash", partial: "tasks/finished_toast", formats: [ :html ], locals: { run: run })
    end
  end
end
