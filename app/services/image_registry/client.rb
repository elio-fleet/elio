require "net/http"
require "base64"

# Reads the digest of an image tag from its registry (Docker Registry HTTP
# API v2): HEAD /v2/<repository>/manifests/<tag>, after the token dance when
# the registry asks for one (WWW-Authenticate: Bearer realm=…, anonymous or
# with the credentials of the settings), or Basic auth; and the tags of a
# repository (GET /v2/<repository>/tags/list, pages followed by their Link
# header, at most TAG_PAGES). HTTPS only, read-only. #details also reads the
# configuration of an image (a few kB): when it was built, where its sources are.
class ImageRegistry::Client
  ACCEPT = %w[application/vnd.oci.image.index.v1+json application/vnd.docker.distribution.manifest.list.v2+json
              application/vnd.docker.distribution.manifest.v2+json application/vnd.oci.image.manifest.v1+json].join(", ")
  TIMEOUT = 10
  TAG_PAGES = 10
  TAGS_PER_PAGE = 1000
  REDIRECTS = 3
  # Of an answer: a registry named by an image of a server is not trusted.
  MAX_BODY = 5.megabytes
  SOURCE = "org.opencontainers.image.source"
  # Reproducible builds date their images from 1970 or so: not a date.
  FIRST_IMAGE = Time.utc(2013)

  class RateLimited < ImageRegistry::Error; end

  # Trusted certificates (nil: the system's); tests trust a local server.
  cattr_accessor :cert_store

  # `credentials`: { "ghcr.io" => ["user", "token"] }.
  def initialize(credentials: {})
    @credentials = credentials
    @tokens = {}
  end

  def digest(reference)
    uri = URI("https://#{reference.host}/v2/#{reference.repository}/manifests/#{reference.tag}")
    response = head(uri, authorization(reference))
    if response.is_a?(Net::HTTPUnauthorized) && (challenge = response["www-authenticate"])
      response = head(uri, authenticate(reference, challenge))
    end

    case response
    when Net::HTTPSuccess then response["docker-content-digest"].presence || raise(ImageRegistry::Error, I18n.t("image_registry.client.no_digest"))
    when Net::HTTPNotFound then raise ImageRegistry::Error, I18n.t("image_registry.client.tag_not_found")
    when Net::HTTPUnauthorized, Net::HTTPForbidden then raise ImageRegistry::Error, I18n.t("image_registry.client.access_refused")
    when Net::HTTPTooManyRequests then raise RateLimited, I18n.t("image_registry.client.rate_limited")
    else raise ImageRegistry::Error, I18n.t("image_registry.client.unexpected", code: response.code)
    end
  end

  # Every tag of the repository of `reference` (the first TAG_PAGES pages).
  def tags(reference)
    uri = URI("https://#{reference.host}/v2/#{reference.repository}/tags/list?n=#{TAGS_PER_PAGE}")
    tags = []
    TAG_PAGES.times do
      response = get(uri, authorization(reference))
      if response.is_a?(Net::HTTPUnauthorized) && (challenge = response["www-authenticate"])
        response = get(uri, authenticate(reference, challenge))
      end
      check!(response)
      tags.concat(Array(JSON.parse(response.body)["tags"]))
      link = response["link"].to_s[/<([^>]+)>;\s*rel="?next"?/, 1]
      break unless link

      uri = URI.join(uri, link)
      raise ImageRegistry::Error, I18n.t("image_registry.client.auth_https_only") unless uri.is_a?(URI::HTTPS) && uri.host == URI("https://#{reference.host}").host
    end
    tags
  rescue JSON::ParserError
    raise ImageRegistry::Error, I18n.t("image_registry.client.unexpected", code: "JSON")
  end

  # { published_at:, source_url: } of the image of a tag (nil when it does
  # not say): its manifest (the amd64 one of a multi-platform image), then
  # its configuration. Docker Hub counts the manifests read as pulls: asked
  # only once per new version (ImageRegistry::UpdateCheck).
  def details(reference)
    index = manifest(reference, reference.tag)
    platforms = Array(index["manifests"]).reject { |entry| entry.dig("platform", "os") == "unknown" }
    chosen = platforms.find { |entry| entry.dig("platform", "architecture") == "amd64" } || platforms.first
    image = chosen ? manifest(reference, chosen["digest"]) : index
    digest = image.dig("config", "digest")
    config = digest ? get_json(reference, "blobs/#{digest}") : {}
    source = [ config.dig("config", "Labels", SOURCE), image.dig("annotations", SOURCE), chosen&.dig("annotations", SOURCE), index.dig("annotations", SOURCE) ].find(&:present?)
    { published_at: build_time(config["created"]), source_url: source&.to_s&.first(500) }
  rescue TypeError, NoMethodError
    raise ImageRegistry::Error, I18n.t("image_registry.client.unexpected", code: "JSON")
  end

  # Whether the registry accepts its saved account, without reading any image:
  # :accepted, or :not_asked when it lets anyone in (nothing to tell).
  # Raises the refusal of the registry.
  def check_account(registry)
    reference = ImageRegistry::Reference.new(registry: registry, repository: nil, tag: nil)
    uri = URI("https://#{reference.host}/v2/")
    response = get(uri, nil)
    return :not_asked if response.is_a?(Net::HTTPSuccess)

    challenge = response["www-authenticate"] if response.is_a?(Net::HTTPUnauthorized)
    check!(response) unless challenge
    check!(get(uri, authenticate(reference, challenge)))
    :accepted
  end

  private

  def manifest(reference, name) = get_json(reference, "manifests/#{name}", accept: ACCEPT)

  def get_json(reference, path, accept: "application/json")
    uri = URI("https://#{reference.host}/v2/#{reference.repository}/#{path}")
    response = get(uri, authorization(reference), accept: accept)
    if response.is_a?(Net::HTTPUnauthorized) && (challenge = response["www-authenticate"])
      response = get(uri, authenticate(reference, challenge), accept: accept)
    end
    # The blobs are often served by a storage of their own, with a signed
    # address: never with the credentials of the registry.
    REDIRECTS.times do
      break unless response.is_a?(Net::HTTPRedirection) && response["location"]

      uri = URI.join(uri, response["location"])
      raise ImageRegistry::Error, I18n.t("image_registry.client.auth_https_only") unless uri.is_a?(URI::HTTPS)

      response = get(uri, nil, accept: accept)
    end
    JSON.parse(check!(response).body)
  rescue JSON::ParserError, URI::InvalidURIError
    raise ImageRegistry::Error, I18n.t("image_registry.client.unexpected", code: "JSON")
  end

  def build_time(text)
    time = Time.iso8601(text.to_s)
    time if time > FIRST_IMAGE
  rescue ArgumentError
    nil
  end

  def check!(response)
    case response
    when Net::HTTPSuccess then response
    when Net::HTTPNotFound then raise ImageRegistry::Error, I18n.t("image_registry.client.tag_not_found")
    when Net::HTTPUnauthorized, Net::HTTPForbidden then raise ImageRegistry::Error, I18n.t("image_registry.client.access_refused")
    when Net::HTTPTooManyRequests then raise RateLimited, I18n.t("image_registry.client.rate_limited")
    else raise ImageRegistry::Error, I18n.t("image_registry.client.unexpected", code: response.code)
    end
  end

  def get(uri, authorization, accept: "application/json")
    request = Net::HTTP::Get.new(uri, "Accept" => accept, "User-Agent" => "Elio")
    request["Authorization"] = authorization if authorization
    fetch(uri, request)
  end

  # The answer with its body, read up to MAX_BODY.
  def fetch(uri, request)
    http(uri) do |connection|
      connection.request(request) do |response|
        body = String.new(encoding: Encoding::BINARY)
        response.read_body do |chunk|
          body << chunk
          raise ImageRegistry::Error, I18n.t("image_registry.client.too_large") if body.bytesize > MAX_BODY
        end
        response.body = body
      end
    end
  end

  def authorization(reference) = @tokens[[ reference.registry, reference.repository ]]

  # Bearer: a pull token for the repository; Basic: the credentials as is.
  def authenticate(reference, challenge)
    user, password = @credentials[reference.registry]
    scheme, params = challenge.split(" ", 2)
    if scheme.casecmp?("basic")
      raise ImageRegistry::Error, I18n.t("image_registry.client.credentials_required") unless user

      return @tokens[[ reference.registry, reference.repository ]] = "Basic #{Base64.strict_encode64("#{user}:#{password}")}"
    end

    fields = params.to_s.scan(/(\w+)="([^"]*)"/).to_h
    realm = URI(fields.fetch("realm") { raise ImageRegistry::Error, I18n.t("image_registry.client.unreadable_auth") })
    raise ImageRegistry::Error, I18n.t("image_registry.client.auth_https_only") unless realm.is_a?(URI::HTTPS)

    realm.query = URI.encode_www_form({ service: fields["service"], scope: fields["scope"] || (reference.repository && "repository:#{reference.repository}:pull") }.compact)
    request = Net::HTTP::Get.new(realm, "User-Agent" => "Elio")
    request.basic_auth(user, password) if user
    response = fetch(realm, request)
    raise ImageRegistry::Error, I18n.t("image_registry.client.token_refused", code: response.code) unless response.is_a?(Net::HTTPSuccess)

    token = JSON.parse(response.body).then { |body| body["token"] || body["access_token"] }
    raise ImageRegistry::Error, I18n.t("image_registry.client.unreadable_token") if token.blank?

    @tokens[[ reference.registry, reference.repository ]] = "Bearer #{token}"
  rescue JSON::ParserError
    raise ImageRegistry::Error, I18n.t("image_registry.client.unreadable_token")
  end

  def head(uri, authorization)
    request = Net::HTTP::Head.new(uri, "Accept" => ACCEPT, "User-Agent" => "Elio")
    request["Authorization"] = authorization if authorization
    http(uri) { |connection| connection.request(request) }
  end

  def http(uri, &block)
    options = { use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT }
    options[:cert_store] = cert_store if cert_store
    Net::HTTP.start(uri.host, uri.port, **options, &block)
  rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::OpenTimeout, Net::ReadTimeout => e
    raise ImageRegistry::Error, I18n.t("image_registry.client.unreachable", truncate: (e.message.truncate(100)))
  end
end
