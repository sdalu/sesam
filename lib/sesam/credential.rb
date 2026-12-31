# frozen_string_literal: true

module Sesam
    # What admits a caller off the LAN: a user (Users), named by an API
    # key the request bears (`Authorization: Bearer KEY`, a program's
    # way) or by the session a browser holds (Session, left by a
    # password or a passkey), as long as that user still exists and the
    # session was given under their generations (Users#gens): ending
    # their sessions, or removing them, ends it at the next request.
    #
    # A key is looked up by its digest, not compared: what is kept is
    # SHA-256 of 256 random bits, so the lookup tells a guesser nothing a
    # guess would not.
    class Credential
        # The scheme's name is case-insensitive (RFC 7235).
        BEARER = /\ABearer\s+(\S+)\z/i

        # Who a credential names, as their row does now, whatever case
        # a session was given under, and how it was given: "key", or the
        # session's how (Session::Held), by whom, when (milliseconds;
        # nil for a key), the user's generations as read to check it
        # (Users::Gens), and the id of its row (Users::Sessions), nil
        # for a key or where sessions are not kept.
        Found = Data.define(:name, :how, :by, :issued, :gens, :session)

        # How long a session goes on being used before its row says so
        # again, in seconds: a write for each request would make every
        # reader a writer.
        SEEN_EVERY = 900

        def initialize(settings)
            @settings = settings
            freeze
        end

        # The user the request's key is, else the user its session
        # names, as Found; nil. A key in the query string is never read:
        # a link must not act; nor one in the header where keys are no
        # way in (Settings#api_keys?).
        def found_for(env)
            key = key_in(env)
            held = @settings.session&.held_from(env, @settings.cookie_path)
            return nil unless key || held
            @settings.with_users { found(it, key, held) }
        end

        def name_for(env) = found_for(env)&.name

        # The user known at the LAN address `peer`, or nil; one locked
        # (Users#lock!) is no one there, the device still on the network.
        def user_at(peer)
            @settings.with_users do |users|
                owner = users.address_owner(peer)
                row = owner && users.row_named(owner)
                owner if row && row[:locked_at].nil?
            end
        end

        private

        def key_in(env)
            return nil unless @settings.api_keys?
            env["HTTP_AUTHORIZATION"].to_s.b[BEARER, 1]
        end

        # A key's user as Users#key_identity reads them: the key and
        # its owner's row in one transaction, nil for an owner gone.
        def found(users, key, held)
            owner = key && users.key_identity(key)
            if owner
                return Found.new(name: owner.name, how: "key", by: nil,
                                 issued: nil, gens: owner.gens,
                                 session: nil)
            end
            identity = held && valid(users, held) or return nil
            Found.new(**held.to_h.slice(:how, :by, :issued),
                      name: identity.name, gens: identity.gens,
                      session: held.id)
        end

        # The user's identity (Identity), read plainly as a key's owner
        # is, where the session was given under their sessions
        # generation, and for one given on their behalf, under their
        # given generation too (Users#end_given!); nil else.
        # No moment compared, so a session given the millisecond its
        # user's sessions end ends too. One held by another acting as the
        # user ("as") is that other's to use: nil where they are locked.
        def valid(users, held)
            row = users.row_named(held.name) or return nil
            identity = Identity.admitted(row, how: held.how) or return nil
            identity if under?(held, identity.gens) &&
                        in_hand?(users, held) &&
                        kept?(users, identity.name, held.id)
        end

        # Whether the session was given under `gens`.
        def under?(held, gens)
            held.sessions == gens.sessions &&
                (!held.marked? || held.given == gens.given)
        end

        # Whether the session of row `id` (nil for none) still has it,
        # where the application keeps them (Settings#own_sessions?): one
        # without is ended, or was given before they were kept. Where it
        # keeps none, one with a row is no session: ended alone, it would
        # come back with nothing to tell.
        def kept?(users, name, id)
            return id.nil? unless @settings.own_sessions?
            row = id && users.session_row(name, id) or return false
            seen(row)
            true
        end

        # The session of `row` said seen now (Users#session_seen!), where
        # it last was long ago: by the outbox, so that no request waits
        # for the write, nor fails with it.
        def seen(row)
            now = Time.now
            return if row[:seen_at] > Stamp.ms(now - SEEN_EVERY)
            saying = -> { @settings.with_users { it.session_seen!(row, now:) } }
            @settings.outbox.deliver(Outbox::Event.new(kind: :seen,
                                                       work: saying))
        end

        # Whether a session acting as its user ("as") is still its
        # giver's: under the sessions generation of the user they were,
        # who is not locked; given by who is no user, always.
        def in_hand?(users, held)
            return true unless held.how == "as"
            row = users.row_named(held.by)
            return held.giver.nil? if row.nil?
            row[:locked_at].nil? && row[:sessions_gen] == held.giver
        end
    end
end
