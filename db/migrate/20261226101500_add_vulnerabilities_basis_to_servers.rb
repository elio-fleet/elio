# What the last CVE match of a server was computed from (release, running
# kernel, digest of its dpkg packages): an inventory whose packages did not
# change no longer matches every package against the feed again, and one
# that changed a few matches only those.
#
# `matching` on a feed: its entries changed and the servers are not all
# matched yet. Left true by an interrupted update, the next one then matches
# every server in full.
class AddVulnerabilitiesBasisToServers < ActiveRecord::Migration[8.1]
  def change
    add_column :servers, :vulnerabilities_basis, :string
    add_column :vulnerability_feeds, :matching, :boolean, default: false, null: false
  end
end
