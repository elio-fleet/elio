# Servers handled at the same time (blank: ELIO_PARALLEL_LIMIT), and the
# extension a synchronization run is about, to start it again.
class AddParallelServersAndIntegrationOfRuns < ActiveRecord::Migration[8.1]
  def change
    add_column :app_settings, :parallel_servers, :integer
    add_reference :background_tasks, :integration, foreign_key: { on_delete: :nullify }
  end
end
