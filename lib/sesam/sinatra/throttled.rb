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

            def sign_in_throttled!(name)
                throttle = sesam.throttle
                tried = throttle.blocked?(try_key(name), BY_TRY)
                from = throttle.blocked?(peer_key, BY_PEER)
                too_many! if tried || from
            end

            # 429, and when to try again: within the throttle's window,
            # the longest a failure is counted.
            def too_many!
                seconds = sesam.throttle.window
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
