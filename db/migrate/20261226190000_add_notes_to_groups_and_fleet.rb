# What the team must know about a group of servers or the whole fleet
# (Markdown), and what to tell an AI about the servers of a group.
class AddNotesToGroupsAndFleet < ActiveRecord::Migration[8.1]
  def change
    add_column :server_groups, :note, :text
    add_column :server_groups, :prompt_instructions, :text
    add_column :app_settings, :fleet_note, :text
  end
end
