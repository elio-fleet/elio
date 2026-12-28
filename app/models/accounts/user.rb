class User < ApplicationRecord
  include Localized
  localized # nil: the browser's language, else the instance's

  # No public sign up: the first admin is created through SetupsController,
  # everyone else through an Invitation.
  # Sessions expire after 30 minutes of inactivity (unless remembered); 10
  # failed attempts (passwords or 2FA codes) lock the account for 15 minutes.
  devise :database_authenticatable, :recoverable, :rememberable, :validatable, :trackable,
         :timeoutable, :lockable

  include TwoFactorAuthenticatable
  include EmailChangeable

  # The keyring keys this user said are theirs ("my keys").
  has_many :public_keys, -> { order(:name) }, dependent: :nullify, inverse_of: :user

  has_many :access_tokens, dependent: :destroy
  has_many :assistant_calls, dependent: :nullify

  # What each permission level allows (see Authorization):
  # - view: see everything (dashboard, servers, keys, public_keys, activity)
  # - operate: + manage servers and public_keys, grant / revoke keys, scan
  # - administer: + settings (Elio key, notifications, automations, users)
  PERMISSIONS = {
    view: %w[admin operator viewer],
    operate: %w[admin operator],
    administer: %w[admin]
  }.freeze

  enum :role, { admin: "admin", operator: "operator", viewer: "viewer" }, default: :viewer, validate: true

  validate :must_keep_an_active_admin, on: :update
  validate :new_password_must_differ, if: -> { password_change_required? && password.present? && persisted? }
  # Choosing a new password (My account, or a reset by email) ends the request.
  before_save -> { self.password_change_required = false }, if: -> { will_save_change_to_encrypted_password? && persisted? }
  # A new password also signs out the other sessions and "remember me"
  # cookies: Devise checks them against `authenticatable_salt`, which changes
  # with the password hash (the session that changed it is signed in again).
  after_update_commit :send_password_changed_email, if: -> { saved_change_to_encrypted_password? && Rails.configuration.x.mail_enabled }

  # They were given out under the old password, maybe by whoever knew it.
  after_update -> { access_tokens.destroy_all }, if: -> { saved_change_to_encrypted_password? }

  scope :active, -> { where(deactivated_at: nil) }

  def can?(permission) = PERMISSIONS.fetch(permission).include?(role)

  # Columns of the fleet list the user may hide (state, name and actions stay).
  FLEET_COLUMNS = %w[system load memory disk updates notes].freeze

  def hidden_fleet_columns = Array(preferences["hidden_fleet_columns"]) & FLEET_COLUMNS

  def fleet_column?(column) = hidden_fleet_columns.exclude?(column.to_s)

  def hide_fleet_columns!(columns) = update!(preferences: preferences.merge("hidden_fleet_columns" => Array(columns).map(&:to_s) & FLEET_COLUMNS))

  # The account "Add my key temporarily" picks first on a server where Elio
  # read it (blank: the account Elio logs in as).
  def default_key_account = preferences["default_key_account"].to_s.presence

  def default_key_account=(unix_user)
    self.preferences = preferences.merge("default_key_account" => unix_user.to_s.strip.presence).compact
  end

  # The account to preselect among `accounts` (the unix users offered on a server).
  def key_account_on(server, accounts)
    accounts.include?(default_key_account) ? default_key_account : server.username
  end

  validate -> { errors.add(:default_key_account, :invalid) unless default_key_account.nil? || default_key_account.match?(AuthorizedKeysAccount::NAME_FORMAT) }

  def role_label = I18n.t("users.roles.#{role}")

  def self.role_label(role) = I18n.t("users.roles.#{role}")

  def self.role_options = roles.keys.map { |role| [ role_label(role), role ] }

  def deactivated? = deactivated_at.present?

  # Admins must enable 2FA when the setting requires it (see ApplicationController).
  # The settings make the second factor mandatory for this role (admins, and
  # operators who can change the keys on the servers).
  def two_factor_mandatory?(settings = AppSetting.current)
    (admin? && settings.require_admin_two_factor) || (operator? && settings.require_operator_two_factor)
  end

  # Mandatory but not set up yet: the account is sent to set it up first.
  def two_factor_required? = !two_factor_enabled? && two_factor_mandatory?

  def deactivate!
    transaction do
      update!(deactivated_at: Time.current)
      access_tokens.destroy_all
    end
  end

  # Its access tokens work: the same conditions as opening a page once signed in.
  def token_access? = !deactivated? && !password_change_required? && !two_factor_required?

  def reactivate! = update!(deactivated_at: nil)

  # Asked by an admin (an account that may have been exposed): every page
  # leads to My account until a new password is chosen.
  def require_password_change! = update!(password_change_required: true)

  # Devise lockable: logged so a brute force attempt can be noticed / notified.
  def lock_access!(opts = {})
    super(opts.merge(send_instructions: false))
    Activity.record!(:user_locked, user: nil, email: email, attempts: failed_attempts)
  end

  # Counts a failed 2FA code like a failed password; locks after too many.
  def register_failed_two_factor_attempt!
    increment_failed_attempts
    lock_access! if attempts_exceeded? && !access_locked?
  end

  # How long a lock lasts, for the messages ("15 minutes").
  def self.lock_duration = I18n.t("datetime.distance_in_words.x_minutes", count: unlock_in.in_minutes.round)

  # Attempts left before the account locks (password and 2FA codes together).
  def attempts_left = [ self.class.maximum_attempts - failed_attempts.to_i, 0 ].max

  # Devise resets the failed attempts once the password is right. With 2FA
  # the sign in is not complete then: the counter is reset by the second step
  # (TwoFactorChallengesController), otherwise typing the password again
  # would give 10 new guesses of the code each time.
  def reset_failed_attempts!
    super unless two_factor_enabled?
  end

  # Devise: the reset link is made and sent in the background. The request does
  # not wait for the SMTP server and takes the same time whether the account
  # exists or not, and the token is never an argument of a job (they are
  # logged, stored in the queue and shown in /jobs).
  def self.send_reset_password_instructions(attributes = {})
    find_or_initialize_with_errors(reset_password_keys, attributes, :not_found).tap do |user|
      SendPasswordResetJob.perform_later(user, I18n.locale.to_s) if user.persisted?
    end
  end

  # Devise: a deactivated account cannot sign in, and is signed out on its next request.
  def active_for_authentication? = super && !deactivated?

  def inactive_message = deactivated? ? :deactivated : super

  protected

  # In the language of the user, else the current one.
  def send_devise_notification(notification, *args)
    I18n.with_locale(locale.presence || I18n.locale) { super }
  end

  private

  def send_password_changed_email
    AccountMailer.password_changed(self, at: Time.current).deliver_later
  end

  # The last active admin can neither lose the role nor be deactivated.
  def must_keep_an_active_admin
    was_active_admin = role_was == "admin" && deactivated_at_was.nil?
    still_active_admin = admin? && !deactivated?
    return unless was_active_admin && !still_active_admin
    return if User.active.admin.where.not(id: id).exists?

    errors.add(:base, :last_admin)
  end

  def new_password_must_differ
    errors.add(:password, :same_as_before) if Devise::Encryptor.compare(self.class, encrypted_password_was, password)
  end
end
