# frozen_string_literal: true

require "sesam/settings/keys_and_sessions"
require "sesam/settings/passwords"
require "sesam/settings/sign_in_named"

module Sesam
    class Settings
        # How the ways in are checked (Checks' rule: refused when the
        # Settings is made): whether a key is one (`api_keys`), the role
        # lists (`sign_in`, `second`, `confirm_only`), and the Passkey
        # and Totp they need, so that nothing advertised answers 404,
        # nothing named is never asked and nothing given goes unused.
        module WayChecks
            include SignInNamed
            include Passwords
            include KeysAndSessions

            # Each role list, and the role its kinds play (Proof::ROLES).
            LISTS = { sign_in: :first, second: :second,
                      confirm_only: :confirm }.freeze

            # Kinds that confirm and are never named in confirm_only: a
            # password confirms where it signs in, and nobody without
            # sign_in holds one; a fresh sign-in is the session's own.
            NOT_CONFIRM_ONLY = %w[password fresh].freeze

            # The kinds `list` (LISTS' keys) may name.
            def self.allowed(list)
                kinds = Proofs::ALL.select { it.plays?(LISTS[list]) }
                                   .map(&:kind)
                list == :confirm_only ? kinds - NOT_CONFIRM_ONLY : kinds
            end

            private

            # The role lists, each as given (#list_of), and what
            # confirms: whatever any of them names, in their order.
            def lists!(set)
                keys_and_sessions!(set)
                @sign_in, @second, @confirm_only =
                    LISTS.keys.map { list_of(set, it) }
                lists_held!
                sign_in_named!(set)
                passwords!(set)
                @confirms = (@sign_in + @second + @confirm_only).uniq.freeze
            end

            # set[list], an Array of Strings, each once, each a kind
            # playing the list's role (WayChecks.allowed); frozen
            # copies: the caller's Strings changed after change nothing.
            def list_of(set, list)
                given = set[list]
                unless given.is_a?(Array) && given.all?(String)
                    raise Error, "#{list}: an Array of Strings, not " \
                                 "#{given.inspect}"
                end
                twice = given.select { given.count(it) > 1 }.uniq
                raise Error, "#{list}: #{twice.join(", ")} twice" if twice.any?
                kinds!(list, given)
                given.map(&:-@).freeze
            end

            def kinds!(list, given)
                allowed = WayChecks.allowed(list)
                stray = given - allowed
                return if stray.empty?
                raise Error, "#{list}: among #{allowed.join(", ")}, not " \
                             "#{stray.join(", ")}"
            end

            # What the lists say together: nothing in confirm_only that
            # another list names, nothing named that no one could be
            # asked, and someone admitted.
            def lists_held!
                both = @confirm_only & (@sign_in + @second)
                unless both.empty?
                    raise Error, "confirm_only: #{both.join(", ")}, named " \
                                 "in sign_in or second already"
                end
                session_held!
                signed_in_held!
                admitted!
            end

            # A kind named signs in to a session, or is asked of a user
            # signed in to one: none named where there is no session.
            def session_held!
                named = LISTS.keys.reject { unnamed?(it) }.first
                return if named.nil? || @session
                raise Error, "#{named}: a proof ends in a session, and " \
                             "there is no session"
            end

            # What is asked of a user signed in wants a way to sign in;
            # a second proof is never the first again (SecondRoutes), so
            # a passkey asked second is asked only after a password. A
            # second naming only what sign_in names is that passkey: no
            # other kind plays both first and second (Proof::ROLES).
            def signed_in_held!
                if @sign_in.empty?
                    asked = %i[second confirm_only].reject { unnamed?(it) }
                                                   .first
                    asked and raise Error, "#{asked}: asked of a user " \
                                           "signed in, and sign_in is empty"
                end
                second_passkey_held!
            end

            def second_passkey_held!
                return unless @second.include?("passkey")
                return if @sign_in.include?("password")
                raise Error, "second: passkey, asked only after a " \
                             "password, and sign_in names no password"
            end

            # Someone is admitted: by a key, a sign-in or the LAN.
            def admitted!
                return if @api_keys || !@sign_in.empty? || !@lan.to_a.empty?
                raise Error, "sign_in: empty, with api_keys false and no " \
                             "lan: nobody is ever admitted"
            end

            # Whether the list `key` (LISTS' keys) names nothing.
            def unnamed?(key) = public_send(key).empty?

            # The list naming `kind` first (LISTS' order).
            def naming(kind)
                LISTS.keys.find { public_send(it).include?(kind) }
            end

            # The Passkey, kept where a list names passkey, and refused
            # where none does (a setting that does nothing).
            def passkey_of(passkey)
                return nil if passkey.nil?
                return passkey!(passkey) if @confirms.include?("passkey")
                raise Error, "passkey: given, and no list names passkey"
            end

            # `given`, a Sesam::Passkey: none is, where sesam/passkey
            # (and webauthn with it) was never loaded.
            def passkey!(given)
                return given if defined?(Sesam::Passkey) &&
                                given.is_a?(Sesam::Passkey)
                raise Error, "passkey: a Sesam::Passkey, not a #{given.class}"
            end

            # The app's Totp where a list names totp; one given where
            # none does is a setting that does nothing.
            def totp_of(given)
                return given if @confirms.include?("totp")
                return nil if given.nil?
                raise Error, "totp: given, and no list names totp"
            end

            # What each kind named wants of the Settings (Proof#wants),
            # refused under the list naming it.
            def wanted!
                @confirms.each do |kind|
                    said = Proofs[kind].wants(self) or next
                    raise Error, "#{naming(kind)}: #{said}"
                end
            end
        end
    end
end
