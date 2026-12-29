# frozen_string_literal: true

require "sesam/web"

# sesam's hooks, run on the outbox's workers after the answer: built
# by config.ru with the addresses the application knows its users by
# (a table of its own in a real one), where its pages are, the link
# mailed built from it, with the one host the application answers
# under, and the mailer (`mail`: called with the address and the
# text, true once it took the mail).
class RecoveryHooks < Sesam::Web::Hooks
    def initialize(emails:, base_url:, mail:)
        super()
        @emails = emails
        @base_url = base_url
        @mail = mail
    end

    # The user an address names, besides a login: whatever its case,
    # and nobody where two share it.
    def named(_ctx, text)
        found = @emails.select { |_, email| email.casecmp?(text) }.keys
        found.first if found.one?
    end

    # Only a user with an address can be handed a link.
    def reachable?(_ctx, name) = @emails.key?(name)

    # The mail: the link to the page that spends it, at the
    # application's base URL, never at the request's host
    # (ctx.request.url), which the asker wrote; true once handed, or
    # sesam withdraws the link.
    def send_invitation(_ctx, name, token)
        @mail.call(@emails.fetch(name), "#{@base_url}/welcome##{token}")
    end
end
