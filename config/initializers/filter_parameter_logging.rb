# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  # Webhook URLs (Slack, Discord) are secrets: anyone who knows them can post.
  :webhook, :recipients,
  # Registry tokens (Settings → Docker).
  :credentials,
  # What an AI assistant asks (/mcp): its calls are kept with their secrets hidden (AssistantCall), not here.
  "params.arguments"
]
