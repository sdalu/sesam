# frozen_string_literal: true

module Sesam
    module Web
        # Every key failures are counted under (Settings#throttle,
        # Settings#recovery_daily), one method a key's shape, the only
        # place it is spelled: a prefix forgotten from every address
        # (Throttle#clear_prefix!) is the same builder's with no address,
        # so that a key and the prefix clearing it cannot drift apart.
        # A name is counted whatever its case, as it signs in. Part of
        # Limits.
        module ThrottleKeys
            # A sign-in's tries of `name`, the text typed, from `peer`,
            # this caller's unless given ("" for the prefix of every
            # address). Never of the user it names (SignInName): a login
            # locked would then say whose an address is. A text that is no
            # user's name is counted as one with any other, so that the
            # body cannot make keys of any length; where an address may be
            # typed, by its digest, or five wrong ones would lock every
            # address out of the network they came from.
            def try_key(name, peer = sign_in_peer)
                "try:#{tried(name)}@#{peer}"
            end

            # A second proof's tries of `name` from `peer`, as #try_key.
            def second_key(name, peer = sign_in_peer)
                "second:#{name.downcase}@#{peer}"
            end

            # A second proof's tries of `name` from anywhere.
            def second_name_key(name) = "second:#{name.downcase}"

            # A confirmation's tries of `name` by a proof of `kind` from
            # `peer`, as #try_key: apart from the sign-in's second step,
            # and from another kind's.
            def confirm_try_key(name, kind, peer = sign_in_peer)
                "confirm-try:#{name.downcase}:#{kind}@#{peer}"
            end

            # A confirmation's tries of `name` by a proof of `kind` and
            # the credential `held` (Limits#confirm_limit).
            def confirm_key(name, kind, held)
                "confirm:#{name.downcase}:#{kind}:#{held}"
            end

            # What this caller's address failed or asked: sign-ins,
            # passkey sign-ins, sign-in challenges, invitation lookups,
            # links asked for.
            def peer_key = "peer:#{sign_in_peer}"
            def passkey_peer_key = "passkey:#{sign_in_peer}"
            def challenge_peer_key = "challenge:#{sign_in_peer}"
            def lookup_key = "invite:#{sign_in_peer}"
            def recover_peer_key = "recover:#{sign_in_peer}"

            # The links mailed `name` (RecoveryRoutes), whatever the case
            # the application names them in: for `peer`'s asks, given as
            # the request counted it, since the outbox's work has no
            # request of its own; and for everyone's.
            def recover_try_key(name, peer)
                "recover-try:#{name.downcase}@#{peer}"
            end

            def recover_name_key(name) = "recover-name:#{name.downcase}"

            # The codes sent `name` for `why` (CodeRoutes).
            def sends_key(name, why) = "send:#{why}:#{name.downcase}"

            # The wrong second proofs given at the invitation `invite`
            # (InviteSecond), by its row and its moment: a row id used
            # again by a later invitation is not the same one.
            def invite_second_key(invite)
                "invite-second:#{invite.id}:#{Stamp.ms(invite.created_at)}"
            end

            # The guesses at the code the token `sent` names, by its
            # digest: a count may be kept in a file (SharedThrottle), and
            # a token read there would be one to present.
            def guesses_key(sent)
                "code:#{OpenSSL::Digest.hexdigest("SHA256", sent)}"
            end

            # The client counted: behind a trusted proxy, the one it
            # forwarded (Access#reading); over IPv6, its /64
            # (Networks.counted). Where the forwarding headers conflict,
            # the client is not known: 400 before any key is made, so
            # that nothing is counted or checked under a client the
            # caller may have written.
            def sign_in_peer
                read = sesam.access.reading(sesam_request.env)
                sesam_request.refuse(400, :forwarded_conflict) if read.conflict?
                Networks.counted(read.client)
            end

            private

            # Longer than a name may be, a digest is never one.
            def tried(name)
                return name.downcase if Users::NAME.match?(name)
                return "?" unless sesam.sign_in_named?
                OpenSSL::Digest.hexdigest("SHA256", name.downcase)
            end
        end
    end
end
