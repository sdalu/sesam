# frozen_string_literal: true

module Sesam
    # What admits a caller off the LAN: a user (Users), named by an API
    # key the request bears (`Authorization: Bearer KEY`, a program's
    # way) or by the session a browser holds (Session, left by a
    # password or a passkey), as long as that user still exists and has
    # not ended their sessions since: removing one ends their sessions
    # at the next request.
    #
    # A key is looked up by its digest, not compared: what is kept is
    # SHA-256 of 256 random bits, so the lookup tells a guesser nothing a
    # guess would not.
    class Credential
        # The scheme's name is case-insensitive (RFC 7235).
        BEARER = /\ABearer\s+(\S+)\z/i

        # Who a credential names, and how it was given: "key", or the
        # session's how (Session::Held; nil for one given before sesam
        # said), by whom, and when (milliseconds; nil for a key).
        Found = Data.define(:name, :how, :by, :issued)

        def initialize(settings)
            @settings = settings
            freeze
        end

        # The user the request's key is, else the user its session
        # names, as Found; nil. A key in the query string is never read:
        # a link must not act; nor one in the header where keys are not
        # accepted.
        def found_for(env)
            key = key_in(env)
            held = @settings.session&.held_from(env)
            return nil unless key || held
            @settings.with_users { found(it, key, held) }
        end

        def name_for(env) = found_for(env)&.name

        # The user known at the LAN address `peer`, or nil.
        def user_at(peer) = @settings.with_users { it.address_owner(peer) }

        private

        def key_in(env)
            return nil unless @settings.accept.include?("key")
            env["HTTP_AUTHORIZATION"].to_s[BEARER, 1]
        end

        def found(users, key, held)
            owner = key && users.key_owner(key)
            return Found.new(name: owner, how: "key", by: nil, issued: nil) if
                owner
            return nil unless held && valid?(users, held)
            Found.new(**held.to_h)
        end

        # A session given on its user's behalf ends with what was given
        # so (Users#end_given!), their own with their sessions.
        def valid?(users, held)
            check = held.marked? ? :given_valid? : :session_valid?
            users.public_send(check, held.name, held.issued)
        end
    end
end
