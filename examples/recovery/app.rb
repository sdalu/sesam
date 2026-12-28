# frozen_string_literal: true

require "sinatra/base"

require "sesam/web/sinatra_extension"

# An application that lets its users ask for a recovery link from the
# sign-in screen (POST /session/recover {who}): sesam answers 202
# whoever is named, and, after the answer, asks the application whom
# `who` names (named), whether it can reach them (reachable?), and
# hands it the link to mail (send_invitation): its hooks, RecoveryHooks
# (hooks.rb).
# The link's page reads the token after its
# `#`, asks whose it is (POST /session/invite/check {token}) and spends
# it on a new password (POST /session/invite {token, password}).
class RecoveryApp < Sinatra::Base
    register Sesam::Web::SinatraExtension
    # sesam refuses cross-site writes; JsonCsrf would hide its 403.
    set :protection, except: :json_csrf

    before do
        sesam.same_origin!
        sesam.admit! unless sesam.open?
    end

    get("/secret") { sesam.answer({ user: sesam.user! }) }
end
