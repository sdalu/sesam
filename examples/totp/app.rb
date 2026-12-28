# frozen_string_literal: true

require "sinatra/base"

require "sesam/web/sinatra_extension"

# An application whose users may set up an authenticator app, asked
# after their password once they have. sesam's routes set it up (POST
# /totp/secret, confirmed; POST /totp, its first code), tell whether
# one is (GET /totp), and complete a sign-in with its code (POST
# /session/second).
class TotpApp < Sinatra::Base
    register Sesam::Web::SinatraExtension

    before do
        sesam.same_origin!
        sesam.admit! unless sesam.open?
    end

    get("/secret") { sesam.answer({ user: sesam.user! }) }
end
