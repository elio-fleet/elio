module Elio
  # SMTP settings of the outgoing emails, from environment variables:
  # SMTP_ADDRESS (enables sending), SMTP_PORT (587), SMTP_USERNAME,
  # SMTP_PASSWORD, SMTP_AUTHENTICATION (plain, only with a user name: a local
  # relay or Postfix without credentials must work too), SMTP_TLS (encrypted
  # from the first byte, SMTPS; otherwise STARTTLS when the server offers it).
  module Mail
    SMTPS_PORT = 465

    module_function

    def enabled?(env = ENV) = env["SMTP_ADDRESS"].to_s.strip != ""

    # SMTPS: asked for with SMTP_TLS=true, and assumed on its own port, where
    # a server waits for an encrypted connection and never answers a plain one.
    def tls?(env = ENV)
      value = env["SMTP_TLS"].to_s.strip.downcase
      value.empty? ? env["SMTP_PORT"].to_s.strip == SMTPS_PORT.to_s : value == "true"
    end

    def port(env = ENV)
      env["SMTP_PORT"].blank? && tls?(env) ? SMTPS_PORT : Env.integer("SMTP_PORT", env)
    end

    def smtp_settings(env = ENV)
      user_name = env["SMTP_USERNAME"].presence
      {
        address: env["SMTP_ADDRESS"],
        port: port(env),
        user_name: user_name,
        password: (env["SMTP_PASSWORD"].presence if user_name),
        authentication: (env.fetch("SMTP_AUTHENTICATION", "plain").to_sym if user_name),
        tls: (true if tls?(env)),
        enable_starttls_auto: !tls?(env),
        open_timeout: 5,
        read_timeout: 10
      }.compact
    end

    # Scheme of the links in the emails: https in production, unless
    # ELIO_FORCE_SSL=false (an installation tried over plain HTTP).
    def url_protocol(env = ENV, production: Rails.env.production?)
      production && env.fetch("ELIO_FORCE_SSL", "true") != "false" ? "https" : "http"
    end
  end
end
