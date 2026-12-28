# frozen_string_literal: true

require "roda"

require "sesam/web/roda_plugin"

# An application on Roda behind sesam: sesam's sign-in routes before
# its routing tree (POST /session/password, DELETE /session, GET
# /session), and one route of its own for a user alone. sesam's plugin
# is loaded by config.ru, with the Settings it builds, on a class of
# its own made from this one: there every request that is not one of
# sesam's routes is admitted before this tree runs, and r.sesam is the
# request's Api.
class RodaExampleApp < Roda
    route do |r|
        # A user by a credential of their own: a session here.
        r.get("secret") { r.sesam.answer({ user: r.sesam.user! }) }
    end
end
