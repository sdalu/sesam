# frozen_string_literal: true

module Sesam
    module Web
        # A user removed while one of sesam's routes runs for them
        # (Request's): the core's Users::Error user_unknown answered as
        # the refusal of whom the route acts for, as if the request had
        # never been admitted, never a 500.
        module Gone
            # What the route acts for besides its caller, once it read
            # it: :invitation, :pending (a sign-in waiting for its second
            # proof), :sign_in (a first proof given, `refused` the code a
            # wrong credential gets there), whose user removed while the
            # route runs closes it (#gone!).
            def acting_for!(subject, refused: nil)
                @acting_for = subject
                @refused = refused
            end

            # Whether `error` left the application's own code (#theirs:
            # a hook, its Replies), not one of sesam's store operations:
            # a Users::Error of its own (a user it names, a call of its
            # own refused) is its failure, raised as any other is, never
            # translated into a refusal of sesam's (#gone!, a password
            # refused).
            def theirs?(error) = @theirs&.key?(error) || false

            private

            # A core call refusing a user removed while the route ran
            # (Users::Error user_unknown, `error`), answered as if the
            # request had never been admitted: 404 invitation_closed or
            # pending_closed, or a first proof's 403, for what it acts
            # for (#acting_for!), else the gate's 401 where the caller's
            # own user is gone. Raised again where none is: sesam's own
            # failure.
            def gone!(error)
                case @acting_for
                when :invitation then refuse(404, :invitation_closed, "token")
                when :pending then refuse(404, :pending_closed, "pending")
                when :sign_in then refuse(403, @refused)
                end
                user = @caller&.user
                raise error unless user && !with_users { it.exists?(user) }
                part(Gate).refused!
            end

            # `name` of `target` called with the rest, the application's
            # own code: a Users::Error leaving it kept as its own
            # (#theirs?).
            def theirs(target, name, ...)
                target.public_send(name, ...)
            rescue Users::Error => e
                (@theirs ||= {}.compare_by_identity)[e] = true
                raise
            end
        end
    end
end
