# frozen_string_literal: true

require "sinatra/base"

require "sesam/web"

# An application that lets its users ask for a recovery link from the
# sign-in screen (POST /session/recover {who}): sesam answers 202
# whoever is named, and, after the answer, asks the application whom
# `who` names (sesam_named), whether it can reach them
# (sesam_reachable?), and hands it the link to mail
# (sesam_send_invitation). The link's page reads the token after its
# `#`, asks whose it is (POST /session/invite/check {token}) and spends
# it on a new password (POST /session/invite {token, password}).
class RecoveryApp < Sinatra::Base
    register Sesam::Web

    # The addresses the application knows its users by, a table of its
    # own in a real one: config.ru sets it.
    set :emails, {}

    # Where its pages are, the link mailed built from it: config.ru
    # sets it, with the one host the application answers under.
    set :base_url, nil

    before do
        sesam_same_origin!
        sesam_admit! unless sesam_open?
    end

    get("/secret") { sesam_answer({ user: sesam_user! }) }

    # sesam's hooks, run on the outbox's workers after the answer.
    helpers do
        # The user an address names, besides a login.
        def sesam_named(text) = settings.emails.key(text)

        # Only a user with an address can be handed a link.
        def sesam_reachable?(name) = settings.emails.key?(name)

        # The mail, printed here: the link to the page that spends it,
        # at the application's base URL, never at the request's host
        # (url()), which the asker wrote; true once handed, or sesam
        # withdraws the link.
        def sesam_send_invitation(name, token)
            puts "mail to #{settings.emails.fetch(name)}: " \
                 "#{settings.base_url}/welcome##{token}"
            true
        end
    end
end
