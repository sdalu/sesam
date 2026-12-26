# frozen_string_literal: true

module Sesam
    module Sinatra
        # Failures counted (Settings#throttle) by name and address
        # together and by address, never by name alone: a name alone
        # would let anyone knowing it keep its owner out from elsewhere.
        # Behind trusted proxies the address is the client they
        # forwarded (Access#client); an IPv6 address is counted by its
        # /64, which one subscriber holds whole.
        module Throttled
            # Failures a window: a name from one address, any name from
            # one address.
            BY_TRY = 5
            BY_PEER = 20

            # Failures of a second proof (Second) a window: a name from
            # one address, a name from anywhere. A name alone is counted
            # here, unlike a sign-in: only who holds the first proof can
            # raise it, and the password must not reset it.
            SECOND_BY_TRY = 5
            SECOND_BY_NAME = 5

            # 429 while the name from here, or anything from here, is
            # past its limit: the longer wait of the two.
            def sign_in_throttled!(name)
                throttle = sesam.throttle
                waits = [throttle.retry_in(try_key(name), BY_TRY),
                         throttle.retry_in(peer_key, BY_PEER)].compact
                too_many!(waits.max) unless waits.empty?
            end

            # 429, and when to try again: the seconds until the caller
            # may (Throttle#retry_in), the throttle's window at the most.
            def too_many!(seconds)
                headers("Retry-After" => seconds.to_s)
                sesam_refuse(429, :too_many_tries, seconds:)
            end

            def sign_in_failed!(name, code)
                sesam.throttle.failed!(try_key(name))
                sesam.throttle.failed!(peer_key)
                sesam_refuse(403, code)
            end

            # Proof that the caller is `name` (their password, current or
            # not, a passkey of theirs): their failures from this address
            # forgotten. Only from here: a user signing in often would
            # otherwise lift a guesser elsewhere past the limit.
            def tries_forgotten!(name) = sesam.throttle.clear!(try_key(name))

            # An invitation of `name`'s spent, a stronger proof: their
            # failures forgotten from every address, since a link is
            # often opened on another device than the one that failed.
            # The addresses' own counts stay.
            def tries_forgotten_everywhere!(name)
                sesam.throttle.clear_prefix!("try:#{name.downcase}@")
            end

            # 429 while `name`'s second proofs from here, from
            # anywhere, or anything from here, are past their limit.
            def sesam_second_throttled!(name)
                throttle = sesam.throttle
                waits = [
                    throttle.retry_in(second_key(name), SECOND_BY_TRY),
                    throttle.retry_in(second_name_key(name), SECOND_BY_NAME),
                    throttle.retry_in(peer_key, BY_PEER)
                ].compact
                too_many!(waits.max) unless waits.empty?
            end

            # A wrong second proof counted: by name and address, by
            # address, and by name alone where only who holds the first
            # proof reached it (`by_name`: a sign-in's second, not a
            # confirmation, which any session or key reaches, and where a
            # name alone would let them lock its owner out).
            def sesam_second_failed!(name, by_name: true)
                keys = [second_key(name), peer_key]
                keys << second_name_key(name) if by_name
                keys.each { sesam.throttle.failed!(it) }
                sesam_refuse(403, :second_refused)
            end

            # Both proofs given: the second's failures forgotten,
            # here and by name.
            def sesam_second_forgotten!(name)
                sesam.throttle.clear!(second_key(name))
                sesam.throttle.clear!(second_name_key(name))
            end

            def second_key(name) = "second:#{name.downcase}@#{sign_in_peer}"

            def second_name_key(name) = "second:#{name.downcase}"

            # An invitation spent: the second's failures forgotten from
            # every address, as a sign-in's are.
            def sesam_second_forgotten_everywhere!(name)
                sesam.throttle.clear_prefix!("second:#{name.downcase}@")
                sesam.throttle.clear!(second_name_key(name))
            end

            # A name that is no user's name is counted as one, so that
            # the body cannot make keys of any length; a name is counted
            # whatever its case, as it signs in.
            def try_key(name)
                tried = Users::NAME.match?(name) ? name.downcase : "?"
                "try:#{tried}@#{sign_in_peer}"
            end

            def peer_key = "peer:#{sign_in_peer}"

            # The client counted: behind a trusted proxy, the one it
            # forwarded (Access#client); over IPv6, its /64
            # (Networks.counted).
            def sign_in_peer
                Networks.counted(sesam.access.client(request.env))
            end
        end
    end
end
