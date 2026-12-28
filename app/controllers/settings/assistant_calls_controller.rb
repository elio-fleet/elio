module Settings
  # What the AI assistants asked Elio (admins), latest first, filterable by user.
  class AssistantCallsController < ApplicationController
    PER_PAGE = 50

    require_permission :administer

    def index
      @users = User.where(id: AssistantCall.select(:user_id)).order(:email)
      @user = @users.find { |user| user.id.to_s == params[:user].to_s } if params[:user].present?
      calls = AssistantCall.recent.includes(:user)
      calls = calls.where(user: @user) if @user
      @pager = paginate(calls, per_page: PER_PAGE)
      @calls = @pager.records
    end
  end
end
