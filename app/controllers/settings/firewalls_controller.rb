module Settings
  # The "Firewall" tab of the settings: what Elio suggests in the Firewall
  # tab of the servers (options, sources allowed to reach SSH).
  class FirewallsController < ApplicationController
    require_permission :administer

    def show
      @elio_addresses = SshSource.missing_elio_addresses.first(5)
    end
  end
end
