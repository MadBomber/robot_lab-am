# frozen_string_literal: true

module RobotLab
  module Am
    # Masks obvious secrets in event summaries before they reach the event
    # store or an LLM, per ARCHITECTURE.md's Privacy & redaction section.
    # Terminal commands and git WIP output are the risky sources (API keys in
    # `export` statements, credentials in fixtures). Deliberately pattern-based
    # and conservative — it catches the common shapes, not every possible leak.
    # There is no "long random string" rule: git SHAs, hex digests and UUIDs
    # are ordinary content in an activity log.
    #
    # Redacting already redacted text changes nothing, so a watcher that
    # shortens its text can redact first and let Collector redact again.
    module Redactor
      MASK = "[REDACTED]"

      # A PEM or PGP private key, through its END line. Summaries can be cut
      # short or flattened to one line, so newlines are not required, and a
      # block with no END line is masked to the end of the text.
      PRIVATE_KEY = /
        -----BEGIN[ ](?:[A-Z0-9]+[ ])*PRIVATE[ ]KEY(?:[ ]BLOCK)?-----
        .*?
        (?:-----END[ ](?:[A-Z0-9]+[ ])*PRIVATE[ ]KEY(?:[ ]BLOCK)?-----|\z)
      /mx

      # The password in `scheme://user:password@host`. The user may be empty
      # (redis) or an email address (smtp), and the password may hold an
      # unescaped `@`. The lookahead skips a port number followed by the rest
      # of a URL or sentence, as in `http://localhost:3000?email=a@b.com`.
      URL_PASSWORD = %r{(?<=://)([^\s:/]*:)(?!\d{1,5}["'?\#,;)\]>])[^\s/]+@}

      # Well-known token formats that are secrets wherever they appear.
      KNOWN_TOKEN = %r{
        (?<![A-Za-z0-9])(?:
          sk-[\w-]{16,}                                  # OpenAI, Anthropic
          | (?:AKIA|ASIA)[0-9A-Z]{16}(?![A-Za-z0-9])     # AWS access key id
          | gh[pousr]_[\w-]{20,}(?:\.[\w-]+)*            # GitHub tokens
          | github_pat_\w{20,}                           # GitHub fine-grained PAT
          | gl(?:pat|dt|rt|cbt|ptt|ft|soat|agent|imt|oas)-[\w-]{16,}(?:\.[\w-]+)* # GitLab
          | xox[a-z]-[A-Za-z0-9%-]{10,}                  # Slack tokens
          | xapp-[A-Za-z0-9-]{10,}                       # Slack app-level token
          | [rs]k_(?:live|test)_[A-Za-z0-9]{16,}         # Stripe secret, restricted
          | whsec_[A-Za-z0-9+/=]{16,}                    # Stripe webhook secret
          | AIza[\w-]{30,}                               # Google API key
          | GOCSPX-[\w-]{20,}                            # Google OAuth client secret
          | ya29\.[\w-]{20,}(?:\.[\w-]+)*                # Google OAuth access token
          | hf_[A-Za-z0-9]{30,}                          # HuggingFace
          | npm_[A-Za-z0-9]{36,}                         # npm
          | SG\.[\w-]{16,}\.[\w-]{16,}                   # SendGrid
          | eyJ[\w-]{16,}(?:\.{1,2}[\w-]+)*              # JWT, whole or cut short
        )
      }x

      # `Authorization: Bearer <token>` and friends.
      BEARER = /\b(bearer\s+)([^\s"']+)/i

      # `NAME=value` / `name: value` where the name smells like a credential.
      KEY_VALUE = /((?<![\w-])[\w-]*(?:key|token|secret|password|passwd|credential)s?\b["']?\s*(?:=>|[=:])\s*["']?)([^\s"']+)/i

      module_function

      # @param event [Event]
      # @return [Event] a copy of the event with its summary redacted
      def redact_event(event)
        event.with(summary: redact(event.summary))
      end

      # The order matters: KEY_VALUE masks one word, so it would hide the start
      # of `key: -----BEGIN ...` or `token: Bearer ...` and leave the secret.
      #
      # @param text [String]
      # @return [String] the text with each secret replaced by MASK
      def redact(text)
        text.gsub(PRIVATE_KEY, MASK)
            .gsub(URL_PASSWORD, "\\1#{MASK}@")
            .gsub(KNOWN_TOKEN, MASK)
            .gsub(BEARER, "\\1#{MASK}")
            .gsub(KEY_VALUE, "\\1#{MASK}")
      end
    end
  end
end
