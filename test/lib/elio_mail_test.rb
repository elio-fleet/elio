require "test_helper"
require "mail"

class ElioMailTest < ActiveSupport::TestCase
  test "sending is enabled by SMTP_ADDRESS" do
    assert Elio::Mail.enabled?("SMTP_ADDRESS" => "smtp.example.com")
    assert_not Elio::Mail.enabled?("SMTP_ADDRESS" => " ")
    assert_not Elio::Mail.enabled?({})
  end

  test "a relay without credentials gets no authentication (Postfix, a local relay)" do
    settings = Elio::Mail.smtp_settings("SMTP_ADDRESS" => "relay.lan", "SMTP_PORT" => "25")
    assert_equal({ address: "relay.lan", port: 25, enable_starttls_auto: true, open_timeout: 5, read_timeout: 10 }, settings)
  end

  test "credentials bring the authentication, plain by default" do
    settings = Elio::Mail.smtp_settings("SMTP_ADDRESS" => "smtp.example.com", "SMTP_USERNAME" => "elio", "SMTP_PASSWORD" => "secret")
    assert_equal [ 587, "elio", "secret", :plain ], settings.values_at(:port, :user_name, :password, :authentication)
    assert_equal :login, Elio::Mail.smtp_settings("SMTP_ADDRESS" => "x", "SMTP_USERNAME" => "u", "SMTP_AUTHENTICATION" => "login")[:authentication]
  end

  test "SMTPS: with SMTP_TLS, on port 465 unless told otherwise, and never with STARTTLS" do
    settings = Elio::Mail.smtp_settings("SMTP_ADDRESS" => "smtp.example.com", "SMTP_TLS" => "true")
    assert_equal [ 465, true, false ], settings.values_at(:port, :tls, :enable_starttls_auto)
    assert_equal 4465, Elio::Mail.smtp_settings("SMTP_ADDRESS" => "x", "SMTP_TLS" => "true", "SMTP_PORT" => "4465")[:port]

    assert Elio::Mail.smtp_settings("SMTP_ADDRESS" => "x", "SMTP_PORT" => "465")[:tls], "port 465 is SMTPS"
    refused = Elio::Mail.smtp_settings("SMTP_ADDRESS" => "x", "SMTP_PORT" => "465", "SMTP_TLS" => "false")
    assert_nil refused[:tls]
    assert refused[:enable_starttls_auto]
    assert_nil Elio::Mail.smtp_settings("SMTP_ADDRESS" => "x")[:tls]
  end

  test "an email leaves over SMTPS (a local server with its own certificate)" do
    key = OpenSSL::PKey::RSA.new(2048)
    certificate = OpenSSL::X509::Certificate.new.tap do |cert|
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=localhost")
      cert.serial, cert.version, cert.public_key = 1, 2, key.public_key
      cert.not_before, cert.not_after = 1.hour.ago, 1.hour.from_now
      cert.sign(key, "SHA256")
    end
    tcp = TCPServer.new("127.0.0.1", 0)
    context = OpenSSL::SSL::SSLContext.new.tap { |ssl| ssl.cert, ssl.key = certificate, key }
    received = []
    server = Thread.new do
      client = OpenSSL::SSL::SSLServer.new(tcp, context).accept
      client.puts "220 localhost\r"
      while (line = client.gets&.chomp)
        received << line
        case line
        when "DATA" then client.puts "354 go\r"
          received << line while (line = client.gets.chomp) != "."
          client.puts "250 ok\r"
        when "QUIT" then break client.puts("221 bye\r")
        else client.puts "250 ok\r"
        end
      end
    end

    settings = Elio::Mail.smtp_settings("SMTP_ADDRESS" => "127.0.0.1", "SMTP_PORT" => tcp.addr[1].to_s, "SMTP_TLS" => "true")
    message = Mail.new(from: "elio@example.com", to: "ops@example.com", subject: "Hello", body: "Encrypted")
    message.delivery_method(:smtp, settings.merge(openssl_verify_mode: "none"))
    message.deliver!
    assert server.join(5), "the server is done"

    assert_includes received, "Encrypted"
    assert_not_includes received, "STARTTLS"
  ensure
    server&.kill
    tcp&.close
  end

  test "links in https in production, in http when ELIO_FORCE_SSL=false or outside production" do
    assert_equal "https", Elio::Mail.url_protocol({}, production: true)
    assert_equal "http", Elio::Mail.url_protocol({ "ELIO_FORCE_SSL" => "false" }, production: true)
    assert_equal "http", Elio::Mail.url_protocol({}, production: false)
  end

  test "a password without user name is ignored (no half authentication)" do
    assert_nil Elio::Mail.smtp_settings("SMTP_ADDRESS" => "x", "SMTP_PASSWORD" => "secret")[:password]
  end
end
