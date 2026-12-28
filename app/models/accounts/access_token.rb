# A personal access token: lets a program (an AI assistant) read Elio as its
# user, without a password or a session. The token is shown once, when it is
# created; only its SHA-256 is kept (it is random and long: no need for a slow
# hash). Revoking a token deletes it, the journal remembers it. A new password
# and a deactivation revoke all those of the user (see User).
class AccessToken < ApplicationRecord
  # Recognizable by people and by secret scanners.
  PREFIX = "elio_"
  LENGTH = 40
  # Days a token may last.
  LIFETIMES = [ 30, 90, 365 ].freeze
  DEFAULT_LIFETIME = 90
  MAX_PER_USER = 20
  # The last use is written at most this often.
  USE_PRECISION = 1.minute

  belongs_to :user

  attribute :lifetime, :integer, default: DEFAULT_LIFETIME
  # The token itself, only on the object that has just been created.
  attr_reader :plain_token

  normalizes :name, with: ->(value) { value.squish }
  validates :name, presence: true, length: { maximum: 60 }
  validates :lifetime, inclusion: { in: LIFETIMES }, on: :create
  validate -> { errors.add(:base, :too_many, count: MAX_PER_USER) if user && user.access_tokens.count >= MAX_PER_USER }, on: :create

  before_create :generate

  scope :recent, -> { order(created_at: :desc, id: :desc) }

  def self.digest_of(plain) = Digest::SHA256.hexdigest(plain.to_s)

  # The token whose text is `plain`, when it may be used now; nil otherwise.
  def self.authenticate(plain)
    return unless plain.to_s.start_with?(PREFIX)

    token = includes(:user).find_by(digest: digest_of(plain))
    token if token&.usable?
  end

  def usable? = !expired? && user.token_access?

  def expired? = expires_at <= Time.current

  # "elio_…a1B2", to recognize it without giving it.
  def hint = "#{PREFIX}…#{last_characters}"

  def used!(ip:)
    return if last_used_at && last_used_at > USE_PRECISION.ago && last_used_ip == ip

    update_columns(last_used_at: Time.current, last_used_ip: ip)
  end

  def revoke!
    destroy!
    Activity.record!(:access_token_revoked, name: name, email: user.email)
  end

  private

  def generate
    @plain_token = "#{PREFIX}#{SecureRandom.base58(LENGTH)}"
    self.digest = self.class.digest_of(@plain_token)
    self.last_characters = @plain_token.last(4)
    self.expires_at = lifetime.days.from_now
  end
end
