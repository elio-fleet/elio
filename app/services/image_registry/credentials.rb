# The accounts of the private registries, { "ghcr.io" => ["alice", "ghp_…"] },
# kept encrypted in the settings as "registry user token" lines.
module ImageRegistry::Credentials
  HOST = /\A[a-z0-9](?:[a-z0-9.-]*[a-z0-9])?(?::\d{1,5})?\z/

  def self.all
    AppSetting.current.docker_registry_credentials.to_s.lines.filter_map do |line|
      registry, user, token = line.split
      [ normalize(registry), [ user, token ] ] if token
    end.to_h
  end

  # "https://GHCR.io/" → "ghcr.io"; Docker Hub is docker.io, as in Docker.
  def self.normalize(registry)
    host = registry.to_s.strip.downcase.delete_prefix("https://").delete_suffix("/")
    host.in?(%w[index.docker.io registry-1.docker.io hub.docker.com]) ? "docker.io" : host
  end

  # false when the registry, the user or the token cannot be right.
  def self.save(registry, user, token)
    registry = normalize(registry)
    return false unless registry.match?(HOST) && [ user, token ].all? { |value| value.to_s.strip.match?(/\A\S+\z/) }

    write(all.merge(registry => [ user.strip, token.strip ]))
  end

  def self.delete(registry) = write(all.except(normalize(registry)))

  def self.write(accounts)
    AppSetting.current.update!(docker_registry_credentials: accounts.map { |registry, account| [ registry, *account ].join(" ") }.join("\n").presence)
  end
  private_class_method :write
end
