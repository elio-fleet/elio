# What a registry serves for an image tag (ImageRegistry::UpdateCheck): its
# current digest, compared with the digest of the image pulled on a server,
# and for a pinned version tag the newer versions of its repository: the last
# fix of its series (latest_patch, an update to make) and the last version of
# its major (latest_in_major, for information).
class ImageUpdate < ApplicationRecord
  # Checked again after this delay (registries limit their requests).
  FRESHNESS = 6.hours
  # A full version ("1.27.3") hardly ever moves, unlike "latest" or "1.27".
  FIXED_FRESHNESS = 1.day
  # Forges whose releases have a known address, from the one of the sources.
  RELEASES = { "github.com" => "/releases", "gitlab.com" => "/-/releases" }.freeze

  # Update state of a Docker image of the inventory ({ "tags", "digests" }):
  # :available (a new digest of its tag, or a newer fix of its version),
  # :current, :unknown (not checked, error, no tag or digest).
  def self.state_for(image, updates)
    reference = Array(image["tags"]).first
    update = reference && updates[reference]
    return :available if update&.latest_patch.present?

    digests = Array(image["digests"]).map { |digest| digest.split("@").last }
    return :unknown unless update&.remote_digest && digests.any?

    digests.include?(update.remote_digest) ? :current : :available
  end

  def due? = checked_at.nil? || checked_at < freshness.ago

  # The version its date and sources were read from: the newer fix, else the digest now served.
  def newest = latest_patch.presence || remote_digest

  # Known only once read for the version offered now.
  def published_on = (published_at if details_for == newest)

  # Where to read what changed: the releases of its sources (GitHub, GitLab),
  # else the page of an official Docker image; nil when nothing tells.
  def release_notes_url
    return "https://hub.docker.com/_/#{repository.delete_prefix("library/")}" if registry == "docker.io" && repository.start_with?("library/")

    uri = URI.parse(source_url.to_s)
    host = uri.host.to_s.downcase.delete_prefix("www.")
    project = uri.path.to_s.split("/").reject(&:empty?)
    return unless uri.is_a?(URI::HTTPS) && RELEASES.key?(host) && project.size >= 2

    project = host == "gitlab.com" ? project.take_while { |part| part != "-" } : project.first(2)
    "https://#{host}/#{project.join("/").delete_suffix(".git")}#{RELEASES.fetch(host)}"
  rescue URI::InvalidURIError
    nil
  end

  # { reference => ImageUpdate } for the images of the given docker inventories.
  def self.for_images(images) = where(reference: images.filter_map { |image| Array(image["tags"]).first }.uniq).index_by(&:reference)

  private

  def freshness = error.nil? && tag.to_s.match?(/\Av?\d+\.\d+\.\d+/) ? FIXED_FRESHNESS : FRESHNESS
end
