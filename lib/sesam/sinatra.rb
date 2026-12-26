# frozen_string_literal: true

begin
    require "sinatra/base"
rescue LoadError
    raise LoadError, "sesam/sinatra needs the sinatra gem: add it to the " \
                     "application's Gemfile"
end

require "sesam"
require "sesam/sinatra/replies"
require "sesam/sinatra/gate"
require "sesam/sinatra/proofs"
require "sesam/sinatra/throttled"
require "sesam/sinatra/sessions"
require "sesam/sinatra/ceremonies"
require "sesam/sinatra/passkeys"
require "sesam/sinatra/passkey_proofs"
require "sesam/sinatra/second"
require "sesam/sinatra/time_codes"
require "sesam/sinatra/mailed_codes"
require "sesam/sinatra/invitations"
require "sesam/sinatra/recovery"
require "sesam/sinatra/tokens"

module Sesam
    # The sign-in routes and the gate's helpers, as a Sinatra extension:
    # `register Sesam::Sinatra` in the application, `set :sesam,` its
    # Settings, and `same_origin!` then `admit! unless sesam_open?` in a
    # before filter.
    #
    # What the application may define, else sesam's default is used
    # (Replies, Hooks): `answer`, `refuse` (handed a Message, raising: a
    # refusal must roll back the transaction it crosses), `refusal` (what
    # a Refused answers), `parsed_body`, and the hooks
    # `sesam_changed(name, store)` (in the transaction where a user changed
    # their way in), `sesam_notify(name, kind)` (after it, :password or
    # :passkey set, :passkey_removed, :totp, :totp_removed; :link for a
    # one-shot link spent) and
    # `sesam_profile(name)` (a Hash merged into what
    # GET /session and an invitation's check answer). A method the
    # application already has is never replaced, whichever comes first.
    module Sinatra
        # What a caller reaches without being admitted: signing in is
        # what a browser with no session does, and one whose session
        # lapsed must still be able to drop it.
        OPEN = [%w[POST /session/challenge], %w[POST /session],
                %w[POST /session/password], %w[POST /session/invite/check],
                %w[POST /session/invite], %w[POST /session/invite/challenge],
                %w[POST /session/invite/passkey], %w[POST /session/recover],
                %w[POST /session/link], %w[POST /session/second/challenge],
                %w[POST /session/second], %w[POST /session/second/code],
                %w[DELETE /session]].freeze

        def self.registered(app)
            app.set :sesam, nil unless app.respond_to?(:sesam)
            app.helpers(missing(app, Replies), missing(app, Hooks))
            app.helpers Gate, Proofs, Refusing
            app.error(Refused) { refusal(env["sinatra.error"]) }
            [Sessions, Passkeys, PasskeyProofs, Second, TimeCodes, MailedCodes,
             Invitations, Recovery, Tokens].each do |part|
                app.register part
            end
        end

        # What an answer to a passkey that does not verify is: WebAuthn's
        # error, which exists only where sesam/passkey was loaded.
        def self.unverified
            defined?(::WebAuthn::Error) ? [::WebAuthn::Error] : []
        end

        # `defaults`' methods the app does not have yet, as a module.
        def self.missing(app, defaults)
            methods = defaults.instance_methods(false).reject do |name|
                app.method_defined?(name) || app.private_method_defined?(name)
            end
            Module.new do
                methods.each { define_method(it, defaults.instance_method(it)) }
            end
        end
    end
end
