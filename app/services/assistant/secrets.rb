# Hides what looks like a secret in the texts given to an AI assistant: the
# command of a cron line, a note, an address with a password… Elio does not
# collect secrets on purpose, but people write some there. Applied to every
# answer (Assistant::Tool#respond), so no tool can forget it.
#
# It recognizes usual forms, not every secret: a password written in a
# sentence goes through. The settings page says so.
#
#   Assistant::Secrets.mask("backup.sh --password=hunter2") # => "backup.sh --password=[hidden]"
module Assistant::Secrets
  HIDDEN = "[hidden]".freeze
  NAME = "(?:pass(?:word|wd|phrase)|pwd|mdp|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|credentials?)".freeze
  VALUE = %q{(?:"[^"]*"|'[^']*'|[^\s"'&,;]+)}.freeze

  # Each keeps what it captures and hides the rest.
  PATTERNS = [
    # -----BEGIN … PRIVATE KEY-----, cut or not
    /(-----BEGIN [A-Z ]{0,40}PRIVATE KEY-----).*?(?:-----END [A-Z ]{0,40}PRIVATE KEY-----|\z)/m,
    # https://user:password@host, https://token@host
    %r{(\b[a-z][a-z0-9+.-]{0,20}://)[^\s/@"']+(?=@)}i,
    # Addresses that are secrets themselves: webhooks, pings, push monitors
    %r{(hooks\.slack\.com/(?:services|workflows)/|discord(?:app)?\.com/api/webhooks/|hc-ping\.com/|/api/push/|api\.telegram\.org/bot)[^\s"'?]+}i,
    # Authorization: Bearer …
    /(\b(?:bearer|basic)\s+)[A-Za-z0-9+\/=._~-]{8,}/i,
    # DB_PASSWORD=…, --api-token=…, ?token=…
    /([\w-]{0,40}#{NAME}[\w-]{0,40}\s?=\s?)#{VALUE}/i,
    # "password": "…", password: … (with a space: "token-server:1.2" is an image)
    /([\w-]{0,40}#{NAME}[\w-]{0,40}["']?\s*:\s+)#{VALUE}/i,
    /(\b(?:password|passwd|pwd|mdp|mot de passe)\s*:\s*)#{VALUE}/i,
    # --password …
    /(--?[\w-]{0,40}#{NAME}[\w-]{0,40}\s+)(?!-)#{VALUE}/i,
    # mysqldump -phunter2, sshpass -p hunter2, curl -u user:hunter2
    /(\b(?:mysql|mysqldump|mysqladmin|mariadb|mariadb-dump)\b[^|;&]{0,200}?\s-p)[^\s-]\S*/i,
    /(\bsshpass\s+-p\s*)#{VALUE}/i,
    /(\bcurl\b[^|;&]{0,300}?\s(?:-u|--user)[\s=]*["']?[^\s:"']{1,80}:)[^\s"']+/i,
    # Tokens known by their form, wherever they are
    /()\b(?:gh[pousr]_|github_pat_|glpat-|xox[abprs]-|sk-|AKIA|#{AccessToken::PREFIX})[A-Za-z0-9_-]{12,}/
  ].freeze

  def self.mask(text) = PATTERNS.reduce(text) { |masked, pattern| masked.gsub(pattern) { "#{Regexp.last_match(1)}#{HIDDEN}" } }

  # The same for every text of an answer, whatever its depth.
  def self.mask_all(value)
    case value
    when String then mask(value)
    when Array then value.map { |item| mask_all(item) }
    when Hash then value.transform_values { |item| mask_all(item) }
    else value
    end
  end
end
