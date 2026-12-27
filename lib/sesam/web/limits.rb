# frozen_string_literal: true

module Sesam
    module Web
        # Failures counted (Settings#throttle) by name and address
        # together and by address, never by name alone: a name alone
        # would let anyone knowing it keep its owner out from elsewhere.
        # Behind trusted proxies the address is the client they
        # forwarded (Access#client); an IPv6 address is counted by its
        # /64, which one subscriber holds whole. A try is counted before
        # it is checked (#counted), so that tries at once are let
        # through the limit at most, and taken back once it held.
        class Limits < Part
            # Failures a window: a name from one address, any name from
            # one address.
            BY_TRY = 5
            BY_PEER = 20

            # Refused passkey sign-ins a window from one client, and
            # sign-in challenges issued to one: looser, since an honest
            # browser asks one at every page showing the sign-in, and
            # most are never answered.
            PASSKEY_BY_PEER = 20
            CHALLENGES_BY_PEER = 60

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
            # sign-in by name and address and by address (#counted).
            def sign_in_counted(name, &)
                counts = { try_key(name) => BY_TRY, peer_key => BY_PEER }
                counted(counts, &)
            end

            # The block, a check of a passkey's answer signing in,
            # counted by client (#counted): past PASSKEY_BY_PEER refused
            # a window, 429 before the answer is checked, so that it
            # spends nothing in the store.
            def passkey_counted(&)
                counted({ passkey_peer_key => PASSKEY_BY_PEER }, &)
            end

            # A sign-in challenge issued, counted by client: 429 past
            # CHALLENGES_BY_PEER a window.
            def challenge_counted!
                key = challenge_peer_key
                wait = sesam.throttle.attempt!(key, CHALLENGES_BY_PEER)
                too_many!(wait) if wait
            end

            # The block, a check, run with each of `counts` (key =>
            # limit) counted first as a failure (Throttle#attempt!) and
            # each of `checked` only looked at: 429 for the longest wait
            # where any is at its limit, what was counted on the others
            # taken back. Its value, whether the check held: false or
            # nil, a failure, kept counted; anything else, or a refusal
            # on the way (a proof not given), and the counts are taken
            # back (Throttle#release!), as if never made.
            def counted(counts, checked = {})
                now = Throttle.now
                keys = attempted!(counts, checked, now)
                failed = false
                held = yield
                failed = !held
                held
            ensure
                released(keys, now) unless failed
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

            # The block, a check of a proof of `name`'s, counted
            # (#counted) as `bound` says (Proof#bound): as a sign-in's
            # or a second's, by name and address and by address; then by
            # name alone where only who holds the first proof reaches it
            # (limit :name, a sign-in's second), or by the credential asking
            # (:credential, a confirmation, which any session or key
            # reaches, and where a name alone would let them lock its owner
            # out). A second's name alone is looked at in either case.
            def bounded(name, bound, &)
                counts = bound_counted(name, bound)
                named = {}
                if bound.keys == :second
                    named[second_name_key(name)] = SECOND_BY_NAME
                end
                return counted(counts.merge(named), &) if bound.limit == :name
                counted(counts.merge(confirm_limit(name)), named, &)
            end

            # A right proof bounded by `bound`: what it forgets of `name`'s
            # failures (Bound#forgets).
            def bound_forgotten!(name, bound)
                forgets = bound.forgets
                if forgets.include?(:credential)
                    confirm_limit(name).each_key { sesam.throttle.clear!(it) }
                end
                tries_forgotten!(name) if forgets.include?(:sign_in)
                second_forgotten!(name) if forgets.include?(:second)
            end

            # Both proofs given: the second's failures forgotten,
            # here and by name.
            def second_forgotten!(name)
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
            def second_forgotten_everywhere!(name)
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
            def passkey_peer_key = "passkey:#{sign_in_peer}"
            def challenge_peer_key = "challenge:#{sign_in_peer}"

            # The client counted: behind a trusted proxy, the one it
            # forwarded (Access#client); over IPv6, its /64
            # (Networks.counted).
            def sign_in_peer
                Networks.counted(sesam.access.client(sesam_request.env))
            end

            private

            # A proof's tries by name and address, as a sign-in's or a
            # second's (Bound#keys), and by address.
            def bound_counted(name, bound)
                counted = if bound.keys == :second
                              { second_key(name) => SECOND_BY_TRY }
                          else
                              { try_key(name) => BY_TRY }
                          end
                counted.merge(peer_key => BY_PEER)
            end

            # Each of `counted` counted at `now`, each of `checked` looked
            # at: the keys counted, or 429 for the longest wait, those
            # taken back.
            def attempted!(counted, checked, now)
                waits = counted.to_h do |key, limit|
                    [key, sesam.throttle.attempt!(key, limit, now:)]
                end
                keys = waits.filter_map { |key, wait| key unless wait }
                longest = (waits.values + waits(checked, now)).compact.max
                return keys unless longest
                released(keys, now)
                too_many!(longest)
            end

            def waits(checked, now)
                checked.map do |key, limit|
                    sesam.throttle.retry_in(key, limit, now:)
                end
            end

            def released(keys, now)
                keys&.each { sesam.throttle.release!(it, now) }
            end
        end
    end
end
