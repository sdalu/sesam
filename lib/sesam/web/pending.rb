# frozen_string_literal: true

module Sesam
    module Web
        # A sign-in waiting for its second proof (SecondRoutes): a token
        # of the purpose "second" naming the user, carrying the first
        # proof's kind and the second kinds asked, bound to the user's
        # sessions generation the first proof read, given in the body's
        # field "pending" and spent once.
        class Pending < Part
            # The pending sign-in the body names: its user's identity
            # (how: the first proof), read with the token, and the
            # second kinds; 404 pending_closed for one forged, lapsed,
            # spent, or outlived by the user's sessions ended, and for
            # one whose kinds the settings no longer declare
            # (#declared!).
            def read!
                sesam_request.acting_for!(:pending)
                found, identity = store do |store|
                    store.transaction { read(store) }
                end
                closed! unless found
                first, kinds = found.data.split(":", 2)
                kinds = kinds.split
                declared!(first, kinds)
                [identity.as(first), kinds]
            end

            # The pending token for `identity` (its how the first proof)
            # and `kinds`, under the generations the first proof read.
            def issued(identity, kinds)
                data = "#{identity.how}:#{kinds.join(" ")}"
                store do |store|
                    tokens.issue("second", identity.name, store:, data:,
                                                          gens: identity.gens)
                end
            end

            # The body's pending token open still in `store`, not spent;
            # 404 pending_closed where it was meanwhile.
            def open!(store)
                tokens.read("second", token, store:) or closed!
            end

            # The body's pending token spent in `store`; 404
            # pending_closed where it was meanwhile.
            def spent!(store)
                tokens.spend!("second", token, store:) or closed!
            end

            # The pending token the body gives.
            def token = sesam_request.body["pending"].to_s

            private

            # The pending token and the identity of its user, read
            # together; nil where it is not open.
            def read(store)
                found = tokens&.read("second", token, store:)
                identity = found && sesam.users_in(store).identity(
                    found.user, how: "second"
                )
                [found, identity] if identity
            end

            # A token issued under other settings (a redeploy) completes
            # no session they do not allow: its first kind a way in
            # still (Settings#sign_in), each second kind asked second
            # still (Settings#second).
            def declared!(first, kinds)
                return if sesam.sign_in.include?(first) &&
                          (kinds - sesam.second).empty?
                closed!
            end

            def closed! = sesam_request.refuse(404, :pending_closed, "pending")
        end
    end
end
