# frozen_string_literal: true

require "sinatra/base"

require "sesam/passkey"
require "sesam/web"

# An application whose users sign in by password or by passkey. sesam's
# routes register one (POST /passkeys/challenge, POST /passkeys), sign
# in by one without a name (POST /session/challenge, POST /session),
# and ask one after a password (POST /session/second/challenge, POST
# /session/second): a passkey offered as a proof, the user's device is
# asked after their password wherever they registered one.
class PasskeysApp < Sinatra::Base
    register Sesam::Web

    before do
        sesam_same_origin!
        sesam_admit! unless sesam_open?
    end

    get("/secret") { sesam_answer({ user: sesam_user! }) }
end
