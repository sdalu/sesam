# frozen_string_literal: true

require "sesam/web"

module Sesam
    module Web
        # sesam's own routes, listed for an application: to hold its API's
        # description against, to write a proxy's rules from, to find a
        # path of its own that sesam answers first.
        #
        # Asked for apart (`require "sesam/web/routes"`): serving needs
        # none of it.
        module Routes
            # A route: its verb ("GET"), its path as sesam writes it
            # ("/passkeys/:id"), whether a caller not signed in reaches it
            # (open), and whether the settings turn on what it is for
            # (on). One that is off is sesam's all the same: an
            # application's own route there is never reached.
            Listed = Data.define(:verb, :path, :open, :on) do
                alias_method :open?, :open
                alias_method :on?, :on
            end

            # What turns each route on, by its action: a question to the
            # Settings (`true` for one always on).
            ALWAYS = ->(_) { true }
            SESSION = ->(settings) { !settings.session.nil? }
            PASSWORD = ->(settings) { settings.sign_in.include?("password") }
            PASSWORD_SET = lambda do |settings|
                PASSWORD.call(settings) && !settings.passwords_asked?
            end
            PASSKEY = ->(settings) { !settings.passkey.nil? }
            PASSKEY_IN = ->(settings) { settings.sign_in.include?("passkey") }
            TOTP = ->(settings) { !settings.totp.nil? }
            INVITED = ->(settings) { !settings.invitation.nil? }
            SECOND = ->(settings) { !settings.second.empty? }
            CODE = ->(settings) { settings.confirms.include?("code") }
            RECOVERY = ->(settings) { !settings.recovery.nil? }
            SECOND_PASSKEY = lambda do |settings|
                settings.second.include?("passkey")
            end
            SECOND_CODE = ->(settings) { settings.second.include?("code") }
            # A recovery link asks the passkey a second step asks
            # (Proofs::Passkey#guards_invitation?).
            INVITE_KEY = lambda do |settings|
                RECOVERY.call(settings) && SECOND_PASSKEY.call(settings)
            end

            ON = {
                whoami: ALWAYS, sign_out: ALWAYS, sessions_end: SESSION,
                password_sign_in: PASSWORD, password_change: PASSWORD_SET,
                sign_in_options: PASSKEY_IN, sign_in: PASSKEY_IN,
                passkeys_read: PASSKEY, registration_options: PASSKEY,
                passkey_add: PASSKEY, passkey_remove: PASSKEY,
                confirm_challenge: PASSKEY, second_challenge: SECOND_PASSKEY,
                second_given: SECOND, second_code: SECOND_CODE,
                confirm_code: CODE,
                totp_read: TOTP, totp_secret: TOTP, totp_enrol: TOTP,
                totp_remove: TOTP,
                keys_read: ALWAYS, key_add: ALWAYS, key_remove: ALWAYS,
                sessions_read: ALWAYS, session_end: ALWAYS,
                invitation_read: INVITED, invitation_accept: PASSWORD_SET,
                invited_options: PASSKEY_IN, invited_passkey: PASSKEY_IN,
                invite_key_options: INVITE_KEY,
                recover: RECOVERY, link_spend: SESSION
            }.freeze
            private_constant(*constants(false) - %i[Listed])

            # Every route of sesam's (Listed) under `settings` (a
            # Settings), on or off, in the order of docs/routes.md; one
            # not there under them (Route#there?), its path then the
            # application's, left out.
            def self.of(settings)
                unless settings.is_a?(Settings)
                    raise ArgumentError, "settings: a Sesam::Settings, " \
                                         "not a #{settings.class}"
                end
                SETS.flat_map { it::ROUTES }
                    .select { it.there?(settings) }
                    .map { listed(it, settings) }.freeze
            end

            def self.listed(route, settings)
                Listed.new(verb: route.verb.to_s.upcase, path: route.path,
                           open: route.open,
                           on: ON.fetch(route.action).call(settings))
            end
            private_class_method :listed
        end
    end
end
