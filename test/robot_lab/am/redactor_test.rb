# frozen_string_literal: true

require "test_helper"

module RobotLab
  module Am
    class RedactorTest < Minitest::Test
      def test_redacts_key_value_assignments
        assert_equal "export ANTHROPIC_API_KEY=[REDACTED]",
                     Redactor.redact("export ANTHROPIC_API_KEY=sk-ant-abc123def456ghi789")
        assert_equal "password: [REDACTED]", Redactor.redact("password: hunter2")
        assert_equal "token = [REDACTED] --verbose", Redactor.redact("token = abc123 --verbose")
      end

      def test_redacts_quoted_values_but_keeps_quotes
        assert_equal %(secret="[REDACTED]"), Redactor.redact(%(secret="s3cr3t"))
      end

      def test_redacts_bearer_tokens
        assert_equal "curl -H 'Authorization: Bearer [REDACTED]'",
                     Redactor.redact("curl -H 'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig'")
      end

      def test_redacts_well_known_token_formats
        assert_equal "found [REDACTED] in env", Redactor.redact("found AKIAIOSFODNN7EXAMPLE in env")
        assert_equal "[REDACTED]", Redactor.redact("ghp_abcdefghijklmnopqrstuvwxyz012345")
        assert_equal "[REDACTED]", Redactor.redact("xoxb-1234567890-abcdefghij")
      end

      # Fake secrets are assembled from parts so that no literal in this file
      # looks like a real one to a secret scanner.
      ALNUM = "a1B2c3D4e5F6" * 6
      JWT = ["eyJ#{ALNUM[0, 17]}", "eyJ#{ALNUM[0, 30]}", ALNUM[0, 43]].join(".")

      TOKENS = {
        openai: "sk-" + "proj-#{ALNUM[0, 40]}",
        anthropic: "sk-" + "ant-api03-#{ALNUM[0, 40]}-_AA-",
        aws_access_key: "AKIA" + ("A1B2" * 4),
        aws_temporary_key: "ASIA" + ("A1B2" * 4),
        github: "ghp_" + ALNUM[0, 36],
        github_with_suffix: "gho_" + "#{ALNUM[0, 36]}_old",
        github_app_jwt: "ghs_" + "12345_#{JWT}",
        github_fine_grained: "github_pat_" + "#{ALNUM[0, 22]}_#{ALNUM[0, 59]}",
        gitlab: "glpat-" + ALNUM[0, 20],
        gitlab_routable: "glpat-" + "#{ALNUM[0, 27]}.01.#{ALNUM[0, 9]}",
        gitlab_runner: "glrt-" + "t1_#{ALNUM[0, 20]}",
        slack: "xoxb-" + "1234567890-#{ALNUM[0, 24]}",
        slack_cookie: "xoxd-" + "#{ALNUM[0, 12]}%2B#{ALNUM[0, 12]}",
        slack_app: "xapp-" + "1-A0123-#{ALNUM[0, 24]}",
        stripe_live: "sk_" + "live_#{ALNUM[0, 24]}",
        stripe_test: "sk_" + "test_#{ALNUM[0, 24]}",
        stripe_restricted: "rk_" + "live_#{ALNUM[0, 24]}",
        stripe_webhook: "whsec_" + ALNUM[0, 32],
        google_api_key: "AIza" + ALNUM[0, 35],
        google_client_secret: "GOCSPX-" + ALNUM[0, 28],
        google_access_token: "ya29." + "a0#{ALNUM[0, 40]}",
        huggingface: "hf_" + ALNUM[0, 34],
        npm: "npm_" + ALNUM[0, 36],
        sendgrid: "SG." + "#{ALNUM[0, 22]}.#{ALNUM[0, 43]}",
        jwt: JWT,
        encrypted_jwt: ["eyJ#{ALNUM[0, 30]}", "", ALNUM[0, 16], ALNUM[0, 40], ALNUM[0, 22]].join(".")
      }.freeze

      TOKENS.each do |name, token|
        define_method("test_redacts_bare_#{name}") do
          assert_equal "export X=[REDACTED] && run", Redactor.redact("export X=#{token} && run")
          assert_equal "X_[REDACTED].", Redactor.redact("X_#{token}.")
        end
      end

      CONNECTION_STRINGS = {
        "psql postgres://bob:%s@db.example.com:5432/app" => "hunter2",
        "redis://:%s@localhost:6379/0" => "hunter2",
        "mongodb+srv://bob:%s@c0.example.net/app?w=1" => "p%40ss",
        "smtp://bob@example.com:%s@smtp.example.com" => "hunter2",
        "git clone https://bob:%s@example.com/x.git" => "12345",
        "amqp://bob:%s@mq/vhost" => "p@ss:w0rd!"
      }.freeze

      def test_masks_only_the_password_of_a_connection_string
        CONNECTION_STRINGS.each do |template, password|
          assert_equal format(template, "[REDACTED]"), Redactor.redact(format(template, password))
        end
      end

      def pem(type, ending: "-----END #{type}-----", separator: "\n")
        ["-----BEGIN #{type}-----", ALNUM[0, 64], "#{ALNUM[0, 30]}+/==", ending].compact.join(separator)
      end

      def test_redacts_private_key_blocks
        ["PRIVATE KEY", "RSA PRIVATE KEY", "EC PRIVATE KEY", "OPENSSH PRIVATE KEY",
         "ENCRYPTED PRIVATE KEY", "PGP PRIVATE KEY BLOCK"].each do |type|
          assert_equal "a [REDACTED] b", Redactor.redact("a #{pem(type)} b")
        end
      end

      def test_redacts_a_private_key_flattened_to_one_line
        [" ", '\n', ""].each do |separator|
          assert_equal "echo '[REDACTED]' > k", Redactor.redact("echo '#{pem("PRIVATE KEY", separator: separator)}' > k")
        end
      end

      def test_redacts_a_private_key_cut_before_its_end_line
        [nil, "-----END RSA PRI"].each do |ending|
          assert_equal "a [REDACTED]", Redactor.redact("a #{pem("RSA PRIVATE KEY", ending: ending)}")
        end
      end

      def test_redacts_the_whole_secret_after_a_credential_name
        assert_equal "key: [REDACTED]", Redactor.redact("key: #{pem("PRIVATE KEY")}")
        refute_includes Redactor.redact("token: Bearer hunter2"), "hunter2"
      end

      def test_redacting_twice_changes_nothing
        connections = CONNECTION_STRINGS.map { |template, password| format(template, password) }
        [*TOKENS.values, *connections, pem("PRIVATE KEY"), "token: Bearer abc", "password=x"].each do |text|
          once = Redactor.redact(text)

          assert_equal once, Redactor.redact(once)
        end
      end

      def test_leaves_hashes_and_uuids_alone
        [
          "8d4653b fix: print errors",
          "git show 8d4653b0c1f2e3d4a5b6c7d8e9f0a1b2c3d4e5f6",
          "md5 d41d8cd98f00b204e9800998ecf8427e",
          "sha256:#{"0123456789abcdef" * 4}",
          "id 123e4567-e89b-42d3-a456-426614174000"
        ].each { |text| assert_equal text, Redactor.redact(text) }
      end

      def test_leaves_urls_without_a_password_alone
        [
          "psql postgres://bob@db.example.com:5432/app",
          "git clone git@github.com:MadBomber/robot_lab-am.git",
          "ssh://git@example.com:22/x.git",
          "curl http://localhost:3000/users/@me",
          "curl http://localhost:3000?email=a@b.com",
          %(["http://localhost:3000","a@b.com"]),
          "https://example.com/a:b@c"
        ].each { |text| assert_equal text, Redactor.redact(text) }
      end

      def test_leaves_token_lookalikes_alone
        [
          "task-management-for-everyone-now", "npm_config_registry", "hf_hub_download", "eyJust a word",
          "-----BEGIN PUBLIC KEY----- abc -----END PUBLIC KEY-----", "-----BEGIN CERTIFICATE-----"
        ].each { |text| assert_equal text, Redactor.redact(text) }
      end

      def test_redacts_a_jwt_cut_short
        assert_equal "jwt [REDACTED]", Redactor.redact("jwt #{JWT[0, 45]}")
      end

      # A careless pattern takes time quadratic in the length of text like this,
      # even one that passes Regexp.linear_time?. These should take milliseconds.
      def test_long_repetitive_text_is_quick
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        ["eyJ-", "a-", "key-", "://a:b", "-----BEGIN ", "sk-"].each { |piece| Redactor.redact(piece * 25_000) }

        assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 5
      end

      def test_patterns_match_in_linear_time
        [Redactor::PRIVATE_KEY, Redactor::URL_PASSWORD, Redactor::KNOWN_TOKEN,
         Redactor::BEARER, Redactor::KEY_VALUE].each do |pattern|
          assert Regexp.linear_time?(pattern), pattern.source
        end
      end

      def test_leaves_ordinary_text_alone
        ["bundle exec rake test", "abc1234 add token support docs", "git status --short"].each do |text|
          assert_equal text, Redactor.redact(text)
        end
      end

      def test_redact_event_returns_new_event_with_redacted_summary
        event = Event.new(timestamp: "2026-09-01T00:00:00Z", repo: "/repo", source: "terminal",
                          kind: "command", summary: "export MY_TOKEN=abc123")

        redacted = Redactor.redact_event(event)

        assert_equal "export MY_TOKEN=[REDACTED]", redacted.summary
        assert_equal "export MY_TOKEN=abc123", event.summary
        assert_equal event.timestamp, redacted.timestamp
      end
    end
  end
end
