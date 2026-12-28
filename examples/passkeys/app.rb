# frozen_string_literal: true

require "sinatra/base"

require "sesam/passkey"
require "sesam/web/sinatra_extension"

# An application whose users sign in by password or by passkey. sesam's
# routes register one (POST /passkeys/challenge, POST /passkeys), sign
# in by one without a name (POST /session/challenge, POST /session),
# and ask one after a password (POST /session/second/challenge, POST
# /session/second): a passkey offered as a proof, the user's device is
# asked after their password wherever they registered one.
class PasskeysApp < Sinatra::Base
    register Sesam::Web::SinatraExtension
    # sesam refuses cross-site writes; JsonCsrf would hide its 403.
    set :protection, except: :json_csrf

    before do
        sesam.same_origin!
        sesam.admit! unless sesam.open?
    end

    get("/secret") { sesam.answer({ user: sesam.user! }) }
end
