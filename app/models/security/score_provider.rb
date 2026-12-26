# A source of severity scores for the CVEs of the fleet, in priority order
# (Settings → Vulnérabilités). Built-in ones (NVD bulk feeds, Red Hat and
# CVE.org APIs, EPSS and CISA KEV for exploitation) are created on first
# access; custom ones read a JSON API (path) or an HTML page (CSS selector
# and / or regex) at an URL template with {cve}, at a limited pace.
class ScoreProvider < ApplicationRecord
  # Descriptions: score_provider.builtins.<key>.
  Builtin = Data.define(:key, :name, :category, :page_url) do
    def description = I18n.t("score_provider.builtins.#{key}")
  end

  BUILTINS = [
    Builtin.new("nvd", "NVD (NIST)", "cvss", "https://nvd.nist.gov/vuln/detail/{cve}"),
    Builtin.new("redhat", "Red Hat", "cvss", "https://access.redhat.com/security/cve/{cve}"),
    Builtin.new("cveorg", "CVE.org / CISA", "cvss", "https://www.cve.org/CVERecord?id={cve}"),
    Builtin.new("epss", "EPSS (FIRST)", "exploitation", "https://www.first.org/epss/"),
    Builtin.new("kev", "CISA KEV", "exploitation", "https://www.cisa.gov/known-exploited-vulnerabilities-catalog")
  ].index_by(&:key).freeze

  FORMATS = %w[json html].freeze

  def self.format_label(format) = I18n.t("score_provider.formats.#{format}", default: format.to_s)
  DEFAULTS = { "delay_ms" => 1000, "max_per_run" => 500 }.freeze
  # Pace of the built-in per-CVE APIs (public, no published limit: kept polite).
  BUILTIN_DEFAULTS = { "redhat" => { "delay_ms" => 250, "max_per_run" => 2000 }, "cveorg" => { "delay_ms" => 250, "max_per_run" => 2000 },
                       "nvd" => { "delay_ms" => 6500, "max_per_run" => 200 } }.freeze

  # With an API key the NVD takes 50 requests per 30 s instead of 5.
  NVD_KEY_DEFAULTS = { "delay_ms" => 700, "max_per_run" => 2000 }.freeze

  encrypts :api_key
  normalizes :api_key, with: ->(value) { value.to_s.strip.presence }
  validates :api_key, format: { with: /\A[\x21-\x7e]{8,200}\z/ }, allow_nil: true

  # What a provider knows of the CVEs of the fleet: how many have a score
  # there, how many were asked (a CVE it does not know was asked too).
  Coverage = Data.define(:scored, :asked, :total) do
    def never_asked = total - asked
    def percent = total.zero? ? 0 : (scored * 100.0 / total).floor
  end

  scope :ordered, -> { order(:position, :id) }
  scope :active, -> { where(enabled: true) }

  validates :key, presence: true, uniqueness: true
  validates :name, presence: true
  validates :kind, inclusion: { in: BUILTINS.keys + %w[custom] }
  validate :custom_settings_valid, if: :custom?

  # The built-in providers (enabled, in this order) then the custom ones.
  def self.all_providers
    BUILTINS.each_value.with_index do |builtin, index|
      find_or_create_by!(key: builtin.key) { |provider| provider.assign_attributes(name: builtin.name, kind: builtin.key, position: index) }
    end
    ordered.to_a
  end

  # { key => Coverage } on the CVEs of the fleet, in one query.
  def self.coverage
    fleet = Vulnerabilities::Scores.fleet
    total = fleet.distinct.count(:cve)
    known = CveScore.where(cve: fleet.select(:cve)).group(:provider_key).pluck(:provider_key, Arel.sql("COUNT(score)"), Arel.sql("COUNT(*)"))
    found = known.to_h { |key, scored, asked| [ key, Coverage.new(scored: scored, asked: asked, total: total) ] }
    Hash.new(Coverage.new(scored: 0, asked: 0, total: total)).merge!(found)
  end

  def self.cvss = all_providers.select(&:cvss?)

  def builtin = BUILTINS[kind]
  def custom? = kind == "custom"
  def api_key? = kind == "nvd"
  def category = custom? ? "cvss" : builtin.category
  def cvss? = category == "cvss"
  def description = custom? ? I18n.t("score_provider.custom_description", fetch: (FORMATS.include?(setting("format")) ? self.class.format_label(setting("format")) : ""), setting: (setting("url_template"))) : builtin.description

  def setting(name) = settings.fetch(name.to_s) { (NVD_KEY_DEFAULTS[name.to_s] if api_key? && api_key.present?) || BUILTIN_DEFAULTS.dig(kind, name.to_s) || DEFAULTS[name.to_s] }

  # Page of the CVE at the provider, for people.
  def page_url(cve)
    template = custom? ? setting("page_url_template").presence || setting("url_template") : builtin.page_url
    template.to_s.gsub("{cve}", ERB::Util.url_encode(cve)).then { |url| kind == "redhat" ? url.downcase : url }
  end

  def scores = CveScore.where(provider_key: key)

  # Custom provider fields from the settings form.
  def assign_custom(values)
    values = values.to_h.stringify_keys
    self.name = values["name"].to_s.squish
    self.settings = { "url_template" => values["url_template"].to_s.strip, "page_url_template" => values["page_url_template"].to_s.strip.presence,
                      "format" => values["format"], "json_path" => values["json_path"].to_s.strip.presence,
                      "css_selector" => values["css_selector"].to_s.strip.presence, "regex" => values["regex"].to_s.strip.presence,
                      "delay_ms" => values["delay_ms"].presence&.to_i || DEFAULTS["delay_ms"],
                      "max_per_run" => values["max_per_run"].presence&.to_i || DEFAULTS["max_per_run"] }.compact
    self
  end

  private

  def custom_settings_valid
    url = setting("url_template").to_s
    errors.add(:base, I18n.t("score_provider.url_template_invalid"), field: :url_template) unless url.start_with?("https://") && url.include?("{cve}")
    errors.add(:base, I18n.t("score_provider.unknown_format"), field: :format) unless FORMATS.include?(setting("format"))
    errors.add(:base, I18n.t("score_provider.json_path_required"), field: :json_path) if setting("format") == "json" && setting("json_path").blank?
    errors.add(:base, I18n.t("score_provider.selector_required"), field: :css_selector) if setting("format") == "html" && setting("css_selector").blank? && setting("regex").blank?
    begin
      Regexp.new(setting("regex"), timeout: 1) if setting("regex")
    rescue RegexpError => e
      errors.add(:base, I18n.t("score_provider.invalid_regex", message: e.message), field: :regex)
    end
    errors.add(:base, I18n.t("score_provider.delay_too_short"), field: :delay_ms) if setting("delay_ms").to_i < 200
    errors.add(:base, I18n.t("score_provider.max_per_run_range"), field: :max_per_run) unless (1..5000).cover?(setting("max_per_run").to_i)
  end
end
