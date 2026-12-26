# What an OVHcloud API key may do, from its own description
# (/auth/currentCredential), against what the chosen products need.
class Integrations::Ovh::KeyRights
  attr_reader :rules

  # `rules`: [{ "method" => "GET", "path" => "/ip/*" }]
  def initialize(rules, products)
    @rules = Array(rules).select { |rule| rule.is_a?(Hash) }
    @products = products
  end

  def missing
    Integrations::Ovh::Fetch.rights(@products).reject do |path|
      rules.any? { |rule| rule["method"].in?(%w[GET ALL]) && File.fnmatch(rule["path"].to_s, path) }
    end.map { |path| "GET #{path}" }
  end

  # The rights that could change something: none is needed.
  def writes = rules.reject { |rule| rule["method"] == "GET" }.map { |rule| label(rule) }

  def granted = rules.map { |rule| label(rule) }

  private

  def label(rule) = "#{rule["method"]} #{rule["path"]}"
end
