require "test_helper"
require "kamal"

# config/deploy.yml as Kamal reads it: the published image, a PostgreSQL that
# is not exposed, and every secret known by .kamal/secrets and bin/elio-keys.
class KamalConfigTest < ActiveSupport::TestCase
  setup do
    # The secrets that .kamal/secrets reads from the environment.
    @keys = Elio::Secrets.generate_for_kamal.merge("KAMAL_REGISTRY_PASSWORD" => "token")
    @before = ENV.to_h
    ENV.update(@keys)
    @config = Kamal::Configuration.create_from(config_file: Rails.root.join("config/deploy.yml"), version: "1.2.3")
  end

  teardown { ENV.replace(@before) }

  test "the published image, with the label Kamal wants" do
    assert_equal "ghcr.io/elio-fleet/elio:1.2.3", @config.absolute_image
    assert_includes Rails.root.join("Dockerfile").read, %(LABEL service="#{@config.service}")
  end

  test "PostgreSQL next to Elio, reachable by its name only" do
    database = @config.accessory("db")
    assert_equal "postgres:17", database.image
    assert_nil database.port
    assert_equal database.service_name, @config.env.clear["PGHOST"]
    assert_equal @keys["ELIO_DATABASE_PASSWORD"], database.env.to_h["POSTGRES_PASSWORD"]
  end

  test "every secret is found" do
    values = @config.env.to_h
    @config.env.secret_keys.each { |key| assert_equal @keys.fetch(key), values[key], key }
  end

  test "the traffic waits for /up, and the storage is outside the container" do
    assert_equal "/up", @config.proxy.proxy_config.dig("healthcheck", "path")
    assert_includes @config.volume_args.join(" "), "/rails/storage"
  end
end
