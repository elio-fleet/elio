# Display of the OVHcloud resources (OvhResource).
module OvhHelper
  FIREWALL_VERDICTS = { permit: :warn, deny: :good, restricted: :good, not_covered: :warn }.freeze # labels: ovh_helper.verdicts.*

  def ovh_expiration(resource)
    return tag.span("—", class: "text-ink-3") unless resource.expires_at

    days = resource.days_left
    text = "#{l(resource.expires_at, format: :long)}#{" #{t("ovh_helper.auto_renew")}" if resource.data["renew_automatic"]}"
    css = if days <= 7 then "text-crit-ink font-medium" elsif days <= 30 && !resource.data["renew_automatic"] then "text-warn-ink" else "text-ink-2" end
    tag.span(text, class: "ovh-expiration #{css}", title: t("ovh_helper.in_days", count: days))
  end

  def ovh_firewall_rule(rule)
    [ rule["sequence"], t(rule["action"] == "permit" ? "ovh_helper.permit" : "ovh_helper.deny"), rule["protocol"], rule["destinationPort"], (rule["source"] && t("ovh_helper.from_source", source: (rule["source"]))), *ovh_rule_limits(rule) ].compact_blank.join(" ")
  end

  # What narrows a rule: "established connections only", "source port eq 53", "fragments only".
  def ovh_rule_limits(rule)
    [ (t("ovh_helper.source_port", port: rule["sourcePort"]) if rule["sourcePort"].present?),
      (t("ovh_helper.tcp_options.#{rule["tcpOption"]}", default: rule["tcpOption"]) if rule["tcpOption"].present?),
      (t("ovh_helper.fragments") if rule["fragments"] == true) ].compact.map { |limit| "(#{limit})" }
  end

  def ovh_firewall_badge(verdict)
    return tag.span(t("ovh_helper.no_firewall"), class: "text-xs text-ink-3") unless verdict

    status_badge(FIREWALL_VERDICTS.fetch(verdict), t("ovh_helper.verdicts.#{verdict}"), class: "ovh-firewall-verdict")
  end

  # To the page of the resource in the OVHcloud control panel (admins and
  # operators: who can act on it).
  def ovh_manager_link(resource, label = t("ovh_helper.manager"))
    return unless can?(:operate)

    link_to label, Integrations::Ovh::Manager.url(Integration.find_enabled(:ovh), resource), target: "_blank", rel: "noopener", class: "ovh-manager text-xs font-medium text-accent hover:underline"
  end

  def ovh_match_label(resource) = resource.matched_by.presence && t("ovh_resource.matches.#{resource.matched_by}", default: "")
end
