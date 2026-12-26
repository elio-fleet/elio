# Setup steps shown on the dashboard until they are all done. The first five
# make Elio work; the last two (OPTIONAL) make it useful without looking at it,
# and an administrator who does not want them hides the list then.
class OnboardingChecklist
  OPTIONAL = %i[automations notifications].freeze

  Step = Data.define(:key, :title, :description, :done) do
    def done? = done
    def optional? = OPTIONAL.include?(key)
  end

  def steps
    @steps ||= [
      Step.new(:ssh_key, I18n.t("onboarding_checklist.generate_key"), I18n.t("onboarding_checklist.generate_key_text"), SshKey.exists?),
      Step.new(:server, I18n.t("onboarding_checklist.add_server"), I18n.t("onboarding_checklist.add_server_text"), Server.exists?),
      Step.new(:install_key, I18n.t("onboarding_checklist.install_key"),
               I18n.t("onboarding_checklist.install_key_text"), Server.exists?(ssh_ok: true)),
      Step.new(:inventory, I18n.t("onboarding_checklist.inventory"), I18n.t("onboarding_checklist.inventory_text"),
               Server.where.not(inventoried_at: nil).exists?),
      Step.new(:public_key, I18n.t("onboarding_checklist.add_key"), I18n.t("onboarding_checklist.add_key_text"), PublicKey.exists?),
      Step.new(:automations, I18n.t("onboarding_checklist.automations"), I18n.t("onboarding_checklist.automations_text"),
               Automation.available.any? { |automation| automation.enabled? && automation.definition.inventory? }),
      Step.new(:notifications, I18n.t("onboarding_checklist.notifications"), I18n.t("onboarding_checklist.notifications_text"),
               NotificationChannel.enabled.exists?)
    ]
  end

  def done_count = steps.count(&:done?)

  def complete? = steps.all?(&:done?)

  # Only the optional steps are left: the list may be hidden.
  def hideable? = steps.reject(&:optional?).all?(&:done?)

  def shown? = !complete? && !(hideable? && AppSetting.current.onboarding_hidden_at)

  # The first step still to do.
  def current = steps.find { |step| !step.done? }
end
