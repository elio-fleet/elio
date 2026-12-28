# Which categories of data an event of the journal tells about: with the
# journal open and the notes closed, "note added: …" must not come out either.
module Assistant::Events
  KINDS = {
    "packages" => %w[packages_changed security_updates_available],
    "services" => %w[service_failed service_recovered scheduled_task_failed scheduled_task_late scheduled_task_removed],
    "docker" => %w[docker_warning docker_critical docker_recovered container_stopped container_started container_unhealthy container_restarting image_update_available],
    "vulnerabilities" => %w[vulnerability_found vulnerability_feed_failed],
    "firewall" => %w[port_opened port_closed],
    "ssh_access" => %w[key_added key_removed key_expired key_expiring key_access_extended unknown_key_detected unknown_root_key_detected key_tolerated key_tolerance_removed
                       key_disappeared public_key_created public_key_owner_changed public_key_expiring public_key_deleted],
    "addresses" => %w[ip_address_added ip_address_removed],
    "notes" => %w[server_note_added],
    "extensions" => %w[monitor_down monitor_up monitor_cert_expiring server_without_monitor ovh_service_expiring ovh_mitigation ovh_service_unmanaged gandi_domain_expiring gandi_autorenew_off
                       dns_record_outside_fleet dns_record_conflict dns_cname_dangling dns_manual_updated coolify_backup_failed coolify_deployed coolify_deploy_failed
                       integration_enabled integration_disabled integration_sync_failed integration_credential_expiring integration_data_deleted integration_connection_added
                       integration_connection_removed]
  }.freeze
  # What the journal itself is about: the servers, the accounts and the settings.
  JOURNAL = %w[ssh_access_lost host_key_changed host_key_mismatch server_unreachable server_back_online os_upgraded os_support_ending server_rebooted
               health_warning health_critical health_recovered problem_muted problem_unmuted server_created server_updated servers_imported server_deleted
               server_group_created server_group_deleted user_invited invitation_accepted invitation_revoked user_role_changed user_deactivated user_reactivated user_locked
               user_unlocked password_change_required user_email_changed two_factor_enabled two_factor_disabled two_factor_backup_code_used assistant_access_changed
               access_token_created access_token_revoked ssh_key_generated ssh_key_rotation_started ssh_key_rotated automation_run jobs_failing notification_channel_disabled].freeze

  # The kinds these categories allow; one nobody classified yet is left out.
  def self.kinds(categories) = JOURNAL + KINDS.values_at(*categories).compact.flatten

  # The problems an event names may be about more than its kind.
  def self.readable?(activity, categories)
    reasons = [ *activity.data["reasons"], *activity.data["reason"] ].select { |reason| reason.is_a?(Hash) && reason.key?("key") }
    (reasons.flat_map { |reason| Assistant::Reasons.categories(reason) } - categories).empty?
  end
end
