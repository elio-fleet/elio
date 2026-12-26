# What sshd accepts besides the keys Elio lists, to show above them: a list
# of keys says little of who may log in to a server that takes passwords.
# From the general settings of `sshd -T` (a Match block may say otherwise).
class Ssh::LoginReview
  # tone: :warn (a password opens the server) or :good.
  Point = Data.define(:key, :tone)

  # PermitRootLogin values that let root in with a key only.
  KEY_ONLY_ROOT = %w[prohibit-password without-password forced-commands-only].freeze

  def initialize(settings)
    @settings = settings
  end

  def known? = @settings.key?("permitrootlogin") && @settings.key?("passwordauthentication")

  def points
    return [] unless known?

    [ passwords? ? Point.new(:passwords, :warn) : Point.new(:no_passwords, :good), root_point ]
  end

  def warnings? = points.any? { |point| point.tone == :warn }

  private

  # Keyboard-interactive asks for the password too (PAM): turning
  # PasswordAuthentication off alone does not close it.
  def passwords? = @settings.values_at("passwordauthentication", "kbdinteractiveauthentication").include?("yes")

  def root_point
    case @settings["permitrootlogin"]
    when "no" then Point.new(:no_root, :good)
    when *KEY_ONLY_ROOT then Point.new(:root_with_key, :good)
    else passwords? ? Point.new(:root_with_password, :warn) : Point.new(:root_with_key, :good)
    end
  end
end
