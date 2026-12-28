require "test_helper"

class Assistant::SecretsTest < ActiveSupport::TestCase
  test "usual forms of secrets are hidden, and the rest of the text kept" do
    {
      "backup.sh --password=hunter2 --dry-run" => "backup.sh --password=[hidden] --dry-run",
      "backup.sh --db-password 'hunter 2' /srv" => "backup.sh --db-password [hidden] /srv",
      "RESTIC_PASSWORD=hunter2 restic backup /srv" => "RESTIC_PASSWORD=[hidden] restic backup /srv",
      "AWS_SECRET_ACCESS_KEY=\"hunter2\" aws s3 sync" => "AWS_SECRET_ACCESS_KEY=[hidden] aws s3 sync",
      "curl https://bob:hunter2@example.com/x" => "curl https://[hidden]@example.com/x",
      "psql postgres://app:hunt@er2@db.example.com/shop" => "psql postgres://[hidden]@db.example.com/shop",
      "redis-cli -h cache -a hunter2 ping" => "redis-cli -h cache -a [hidden] ping",
      "docker login -u bob -p hunter2 registry.example.com" => "docker login -u bob -p [hidden] registry.example.com",
      "docker login ghcr.io dckr_pat_hunter2hunter2" => "docker login ghcr.io [hidden]",
      "publish with npm_hunter2hunter2hunter2" => "publish with [hidden]",
      "stripe sk_live_hunter2hunter2" => "stripe [hidden]",
      "maps AIzaSyHunter2hunter2hunter2" => "maps [hidden]",
      "session eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.hunter2_hunter2" => "session [hidden]",
      "curl -fsS 'https://example.com/run?token=hunter2&job=1'" => "curl -fsS 'https://example.com/run?token=[hidden]&job=1'",
      "curl -u bob:hunter2 https://example.com" => "curl -u bob:[hidden] https://example.com",
      "curl -H 'Authorization: Bearer hunter2hunter2' https://example.com" => "curl -H 'Authorization: Bearer [hidden]' https://example.com",
      "curl https://hc-ping.com/hunter2-uuid" => "curl https://hc-ping.com/[hidden]",
      "curl https://kuma.example/api/push/hunter2?status=up" => "curl https://kuma.example/api/push/[hidden]?status=up",
      "mysqldump -u root -phunter2 shop" => "mysqldump -u root -p[hidden] shop",
      "sshpass -p hunter2 ssh bob@example.com" => "sshpass -p [hidden] ssh bob@example.com",
      "{\"password\": \"hunter2\"}" => "{\"password\": [hidden]}",
      "Mot de passe : hunter2" => "Mot de passe : [hidden]",
      "key ghp_hunter2hunter2hunter2 to renew" => "key [hidden] to renew",
      "-----BEGIN OPENSSH PRIVATE KEY-----\nhunter2\n-----END OPENSSH PRIVATE KEY----- ok" => "-----BEGIN OPENSSH PRIVATE KEY-----[hidden] ok"
    }.each { |text, expected| assert_equal expected, Assistant::Secrets.mask(text) }
  end

  test "ordinary texts are left alone" do
    [ "vault/token-server:1.2.3", "systemd-ask-password-wall.service", "apt-get install --only-upgrade libpwquality1 passwd", "https://example.com/path@v2", "see https://example.com, then write to bob@example.com", "docker run -p 8080:80 nginx", "redis-cli -h cache ping",
      "Reset the password of the shop on Monday", "tar -czf /srv/backup.tgz /etc", "ssh-ed25519 key of bob@example.com", "mysqldump -u root --port 3306 shop" ].each do |text|
      assert_equal text, Assistant::Secrets.mask(text)
    end
  end

  test "every text of an answer is masked, whatever its depth" do
    assert_equal({ a: [ { "b" => "TOKEN=[hidden]" } ], n: 1, none: nil }, Assistant::Secrets.mask_all({ a: [ { "b" => "TOKEN=hunter2" } ], n: 1, none: nil }))
  end

  test "a long text stays fast to mask" do
    [ "a" * 50_000, "token" * 10_000, "mysql " * 8_000, "curl -u " * 6_000, "-" * 50_000 ].each do |text|
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      Assistant::Secrets.mask(text)
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2, text.first(10)
    end
  end
end
