# frozen_string_literal: true

module Sesam
    module Web
        # A user removed while one of sesam's routes runs for them
        # (Request's), between any two of its reads: the core's
        # Users::Error user_unknown, and whatever refusal the route made
        # of what it no longer found, answered as the refusal of whom the
        # route acts for, as if the request had never been admitted,
        # never a 500.
        module Gone
            # What the route acts for besides its caller, once it read
            # it: :invitation, :pending (a sign-in waiting for its second
            # proof), :sign_in (a first proof given, `refused` the code a
            # wrong credential gets there), whose user removed while the
            # route runs closes it (#gone!); `user` its user, once read.
            def acting_for!(subject, refused: nil, user: nil)
                @acting_for = subject
                @refused = refused
                @acting_user = user
            end

            # Whether `error` left the application's own code (#theirs:
            # a hook, its Replies), not one of sesam's store operations:
            # a Users::Error of its own (a user it names, a call of its
            # own refused) is its failure, raised as any other is, never
            # translated into a refusal of sesam's (#gone!, a password
            # refused).
            def theirs?(error) = @theirs&.key?(error) || false

            private

            # `error`, what ended the route: where its user was removed
            # while it ran (#gone?), answered as if the request had never
            # been admitted (#closed!): 404 invitation_closed or
            # pending_closed, or a first proof's 403, for what it acts
            # for (#acting_for!), else the gate's 401. Raised again else:
            # a refusal of someone there, or a failure.
            def gone!(error)
                gone?(error) ? closed! : raise(error)
            end

            # Whether `error` is of a user removed while the route ran: a
            # core call refusing one (Users::Error user_unknown), but the
            # application's own (#theirs?); or a refusal (#left_none?).
            def gone?(error)
                return left_none? if error.is_a?(Refused)
                return false if theirs?(error) ||
                                error.said.code != :user_unknown
                !@acting_for.nil? || removed?(@caller&.user)
            end

            # Whether the user a refusing route acts for is gone, read
            # again: what it no longer found (a password that is no
            # one's, a change in conflict with no row) it refused as it
            # would another's. A caller on the LAN is admitted by it
            # still.
            def left_none?
                return removed?(@acting_user) if @acting_for
                credential? && removed?(@caller.user)
            end

            def removed?(user)
                !user.nil? && !with_users { it.exists?(user) }
            end

            # Whom the route acts for (#acting_for!) refused as gone; the
            # caller, by the gate, where it acts for no other.
            def closed!
                case @acting_for
                when :invitation then refuse(404, :invitation_closed, "token")
                when :pending then refuse(404, :pending_closed, "pending")
                when :sign_in then refuse(403, @refused)
                else part(Gate).refused!
                end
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
