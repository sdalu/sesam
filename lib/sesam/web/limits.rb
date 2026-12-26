# frozen_string_literal: true

module Sesam
    module Web
        # Failures counted (Settings#throttle) by name and address
        # together and by address, never by name alone: a name alone
        # would let anyone knowing it keep its owner out from elsewhere.
        # Behind trusted proxies the address is the client they
        # forwarded (Access#client); an IPv6 address is counted by its
        # /64, which one subscriber holds whole. A try is counted before
        # it is checked (#sesam_counted), so that tries at once are let
        # through the limit at most, and taken back once it held.
        class Limits < Part
            # Failures a window: a name from one address, any name from
            # one address.
            BY_TRY = 5
            BY_PEER = 20

            # Failures of a second proof (SecondRoutes) a window: a name from
            # one address, a name from anywhere. A name alone is counted
            # here, unlike a sign-in: only who holds the first proof can
            # raise it, and the password must not reset it.
            SECOND_BY_TRY = 5
            SECOND_BY_NAME = 5

            # Wrong proofs at a confirmation a window from one credential
            # (#confirm_limit), whatever addresses it is sent from.
            CONFIRM_BY_CREDENTIAL = 5

            # The block, a check of `name`'s password, counted as a
            # sign-in by name and address and by address (#sesam_counted),
            # and by `also` besides (key => limit).
            def sign_in_counted(name, also = {}, &)
                counted = { try_key(name) => BY_TRY, peer_key => BY_PEER }
                sesam_counted(counted.merge(also), &)
            end

            # The block, a check, run with each of `counted` (key =>
            # limit) counted first as a failure (Throttle#attempt!) and
            # each of `checked` only looked at: 429 for the longest wait
            # where any is at its limit, what was counted on the others
            # taken back. Its value, whether the check held: false or
            # nil, a failure, kept counted; anything else, or a refusal
            # on the way (a proof not given), and the counts are taken
            # back (Throttle#release!), as if never made.
            def sesam_counted(counted, checked = {})
                now = Time.now
                keys = sesam_attempted!(counted, checked, now)
                failed = false
                held = yield
                failed = !held
                held
            ensure
                sesam_released(keys, now) unless failed
            end

            # 429, and when to try again: the seconds until the caller
            # may (Throttle#retry_in), the throttle's window at the most.
            def too_many!(seconds)
                headers("Retry-After" => seconds.to_s)
                sesam_request.refuse(429, :too_many_tries, seconds:)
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

            # The block, a check of a second proof of `name`'s, counted
            # (#sesam_counted) by name and address, by address, by `also`
            # besides, and by name alone where only who holds the first
            # proof reaches it (`by_name`: a sign-in's second, not a
            # confirmation, which any session or key reaches, and where a
            # name alone would let them lock its owner out); the name
            # alone is looked at in either case.
            def second_counted(name, by_name: true, also: {}, &)
                counted = { second_key(name) => SECOND_BY_TRY,
                            peer_key => BY_PEER }.merge(also)
                named = { second_name_key(name) => SECOND_BY_NAME }
                return sesam_counted(counted.merge(named), &) if by_name
                sesam_counted(counted, named, &)
            end

            # Both proofs given: the second's failures forgotten,
            # here and by name.
            def sesam_second_forgotten!(name)
                sesam.throttle.clear!(second_key(name))
                sesam.throttle.clear!(second_name_key(name))
            end

            def second_key(name) = "second:#{name.downcase}@#{sign_in_peer}"

            # A confirmation of `name`'s counted by the credential that
            # asks it: a session by its moment, a key as one. A session
            # or a key left somewhere then guesses CONFIRM_BY_CREDENTIAL
            # times a window, however many addresses it is sent from,
            # and the owner's other sessions are not held up by it.
            def confirm_limit(name)
                admitted = sesam_request.caller
                held = admitted.how == "key" ? "key" : admitted.issued
                { "confirm:#{name.downcase}:#{held}" => CONFIRM_BY_CREDENTIAL }
            end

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
                Networks.counted(sesam.access.client(sesam_request.env))
            end

            private

            # Each of `counted` counted at `now`, each of `checked` looked
            # at: the keys counted, or 429 for the longest wait, those
            # taken back.
            def sesam_attempted!(counted, checked, now)
                waits = counted.to_h do |key, limit|
                    [key, sesam.throttle.attempt!(key, limit, now:)]
                end
                keys = waits.filter_map { |key, wait| key unless wait }
                longest = (waits.values + sesam_waits(checked, now)).compact.max
                return keys unless longest
                sesam_released(keys, now)
                too_many!(longest)
            end

            def sesam_waits(checked, now)
                checked.map do |key, limit|
                    sesam.throttle.retry_in(key, limit, now:)
                end
            end

            def sesam_released(keys, now)
                keys&.each { sesam.throttle.release!(it, now) }
            end
        end
    end
end
