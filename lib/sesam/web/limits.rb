# frozen_string_literal: true

module Sesam
    module Web
        # Failures counted (Settings#throttle) by name and address
        # together and by address, never by name alone: a name alone
        # would let anyone knowing it keep its owner out from elsewhere.
        # Behind trusted proxies the address is the client they
        # forwarded (Access#reading); an IPv6 address is counted by its
        # /64, which one subscriber holds whole. A try is counted before
        # it is checked (#counted), so that tries at once are let
        # through the limit at most, and taken back once it held.
        # Each limit is the settings' (Settings#limits).
        class Limits < Part
            include ThrottleKeys

            # The block, a check of `name`'s password, counted as a
            # sign-in by name and address and by address (#counted).
            def sign_in_counted(name, &)
                counts = { try_key(name) => bounds.sign_in_by_try,
                           peer_key => bounds.sign_in_by_peer }
                counted(counts, &)
            end

            # The block, a check of a passkey's answer signing in,
            # counted by client (#counted): past passkey_by_peer refused
            # a window, 429 before the answer is checked, so that it
            # spends nothing in the store.
            def passkey_counted(&)
                counted({ passkey_peer_key => bounds.passkey_by_peer }, &)
            end

            # A sign-in challenge issued, counted by client: 429 past
            # challenges_by_peer a window.
            def challenge_counted!
                key = challenge_peer_key
                wait = sesam.throttle.attempt!(key, bounds.challenges_by_peer)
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

            # 429, and when to try again (a header the refusal owns:
            # Output#kept_headers): the seconds until the caller
            # may (Throttle#retry_in), the throttle's window at the most.
            def too_many!(seconds)
                kept_headers("Retry-After" => seconds.to_s)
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
                sesam.throttle.clear_prefix!(try_key(name, ""))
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
                unless bound.keys == :sign_in
                    named[second_name_key(name)] = bounds.second_by_name
                end
                return counted(counts.merge(named), &) if bound.limit == :name
                counted(counts.merge(confirm_limit(name, bound.kind)), named, &)
            end

            # A right proof bounded by `bound`: what it forgets of `name`'s
            # failures (Bound#forgets).
            def bound_forgotten!(name, bound)
                forgets = bound.forgets
                confirm_forgotten!(name, bound.kind, forgets)
                tries_forgotten!(name) if forgets.include?(:sign_in)
                second_forgotten!(name) if forgets.include?(:second)
            end

            # A right confirmation of `kind`: its kind's counts among
            # `forgets` forgotten, by the credential (:credential) and by
            # name and address (:confirm).
            def confirm_forgotten!(name, kind, forgets)
                keys = []
                if forgets.include?(:credential)
                    keys.concat(confirm_limit(name, kind).keys)
                end
                tried = confirm_try_key(name, kind)
                keys << tried if forgets.include?(:confirm)
                keys.each { sesam.throttle.clear!(it) }
            end

            # Both proofs given: the second's failures forgotten,
            # here and by name.
            def second_forgotten!(name)
                sesam.throttle.clear!(second_key(name))
                sesam.throttle.clear!(second_name_key(name))
            end

            # A confirmation of `name`'s by a proof of `kind` counted by
            # the credential that asks it: a session by its moment, a key
            # as one. A session or a key left somewhere then guesses
            # confirm_by_credential times a window each kind, however
            # many addresses it is sent from, and the owner's other
            # sessions are not held up by it; a wrong proof of one kind
            # does not lock another out.
            def confirm_limit(name, kind)
                admitted = sesam_request.caller
                held = admitted.how == "key" ? "key" : admitted.issued
                key = confirm_key(name, kind, held)
                { key => bounds.confirm_by_credential }
            end

            # An invitation spent: the second's failures forgotten from
            # every address, as a sign-in's are.
            def second_forgotten_everywhere!(name)
                sesam.throttle.clear_prefix!(second_key(name, ""))
                sesam.throttle.clear!(second_name_key(name))
            end

            # The limits counted against (Settings#limits).
            def bounds = sesam.limits

            private

            # A proof's tries by name and address, as a sign-in's, a
            # second's or its kind's confirmation's (Bound#keys), and by
            # address.
            def bound_counted(name, bound)
                counted = case bound.keys
                          when :second
                              { second_key(name) => bounds.second_by_try }
                          when :confirm
                              { confirm_try_key(name, bound.kind) =>
                                    bounds.second_by_try }
                          else
                              { try_key(name) => bounds.sign_in_by_try }
                          end
                counted.merge(peer_key => bounds.sign_in_by_peer)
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
