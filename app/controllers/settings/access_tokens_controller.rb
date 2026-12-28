module Settings
  # An administrator revokes the access token of any user (Settings → Users).
  class AccessTokensController < ApplicationController
    require_permission :administer

    def destroy
      token = AccessToken.find(params[:id])
      token.revoke!
      redirect_to settings_users_path(anchor: "access-tokens"), notice: t("access_tokens_controller.revoked", name: token.name), status: :see_other
    end
  end
end
