# Makes a password reset link and emails it (User.send_reset_password_instructions).
# The token only exists in the email and, hashed, in the database. `locale`:
# the language of the request, for a user without one of their own.
class SendPasswordResetJob < ApplicationJob
  queue_as :default
  discard_on ActiveJob::DeserializationError

  def perform(user, locale)
    I18n.with_locale(locale) { user.send_reset_password_instructions }
  end
end
