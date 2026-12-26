module Settings
  # The accounts of the private Docker registries (admins): one added or
  # replaced at a time, tested with the registry, removed. A token is never
  # shown back. The registry is in ?registry= (a host, maybe with a port).
  class DockerRegistriesController < ApplicationController
    require_permission :administer

    before_action :find_registry, only: %i[test destroy]

    def create
      account = params.expect(registry: %i[host user token])
      if ImageRegistry::Credentials.save(account[:host], account[:user], account[:token])
        back notice: t(".saved", registry: ImageRegistry::Credentials.normalize(account[:host]))
      else
        back alert: t(".refused")
      end
    end

    def test
      result = ImageRegistry::Client.new(credentials: ImageRegistry::Credentials.all).check_account(@registry)
      back notice: result == :accepted ? t(".accepted", registry: @registry) : t(".not_asked", registry: @registry)
    rescue ImageRegistry::Error => e
      back alert: t(".failed", registry: @registry, error: e.message)
    end

    def destroy
      ImageRegistry::Credentials.delete(@registry)
      back notice: t(".deleted", registry: @registry)
    end

    private

    def find_registry
      @registry = ImageRegistry::Credentials.normalize(params[:registry])
      raise ActiveRecord::RecordNotFound unless ImageRegistry::Credentials.all.key?(@registry)
    end

    def back(**flash) = redirect_to(settings_docker_path(anchor: "docker-registries"), **flash, status: :see_other)
  end
end
