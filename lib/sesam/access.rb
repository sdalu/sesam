# frozen_string_literal: true

module Sesam
    # Who may use the application, decided in one place, from the caller
    # (#client): the socket peer (REMOTE_ADDR, which Rack fills from the
    # socket and a client cannot set), or, when that peer is a proxy
    # trusted to say whom it forwards (Settings#proxy?), the caller the
    # proxies' Forwarded header names, read from the right past each of
    # them. A client writes only to the left of what they add, so no
    # header of theirs claims a LAN address. X-Forwarded-For alone never
    # admits: it is read only to check Forwarded, both read once
    # (#reading) for the LAN verdict and the client counted alike.
    #
    # Four answers. A credential, when the request bears a key or a
    # session (Credential): admitted under its name, LAN or not, so that
    # an audit says who. Else a caller on the LAN and no proxy: admitted
    # without one, as "lan:ADDR", or as the user known at that address.
    # Else the application asking itself (Settings#internal): an env key
    # no request sets. Else refused, which is where a caller off the LAN
    # with nothing, or a wrong key, ends: fail closed.
    #
    # Which name is asked for is another question, the Host header's,
    # left to the application's host authorization: under DNS rebinding
    # the peer really is on the LAN, a remote page driving the visitor's
    # own browser.
    class Access
        PEER = "REMOTE_ADDR"

        # user: the user the caller is, by a key, a session or a LAN
        # address they are known at (Users#address!); nil for none.
        # how: "key", a session's (Session.how?: a cookie saying none
        # it takes reads as no session), "lan", or "app" for the
        # application asking itself, never nil for a caller admitted;
        # by, for a marked session, who gave it; issued, a session's
        # moment (milliseconds), for an application asking
        # how recent its user's proof is; gens, a credential's user's
        # generations as read where it was checked (Users::Gens), which
        # a change of theirs compares with their row: nil for none;
        # session, the id of a session's row, where the application keeps
        # them (Users::Sessions).
        Caller = Data.define(:verdict, :name, :user, :how, :by, :issued,
                             :gens, :session) do
            def initialize(verdict:, name:, **given)
                super(verdict:, name:, user: nil, how: nil, by: nil,
                      issued: nil, gens: nil, session: nil, **given)
            end

            def refused? = verdict == :refused
            def marked? = Session::MARKED.include?(how)

            # The proofs the caller's session says were given (Held#proofs).
            def proofs = Session.proofs_of(how)
        end

        # What a request's peer and forwarding headers say, read once
        # (#reading): the client, and whether the headers conflict
        # through the trusted chain, which leaves the client unknown:
        # none admitted on the LAN, none counted (Web::ThrottleKeys).
        Reading = Data.define(:client, :conflict) do
            def conflict? = conflict
        end

        def initialize(settings)
            @settings = settings
            @credential = Credential.new(settings)
            freeze
        end

        # The verdict and the name together, from one walk of the rules:
        # asked separately, they could disagree.
        def caller_for(env)
            found = @credential.found_for(env)
            return credential(found) if found
            read = reading(env)
            caller = read.client
            return lan(caller) if lan?(caller) && vouched?(env, read)
            internal(env[@settings.internal]) ||
                Caller.new(verdict: :refused, name: nil)
        end

        def allow?(env) = !caller_for(env).refused?

        # The Reading of a request. Its client, who is admitted on the
        # LAN and whose failures are counted: the socket peer; when that
        # peer is a trusted proxy, the Forwarded `for` nearest the right
        # that is no proxy, each trusted proxy adding its own caller
        # there (RFC 7239) and a client able to write only to their
        # left; when every one is a proxy, the leftmost, which is never
        # admitted on the LAN. Its conflict, from a trusted proxy only:
        # a rightmost hop naming no client at all (malformed, an
        # unterminated quote swallowing the proxy's own hop), which
        # would be counted as "", or #conflict?.
        def reading(env)
            peer = Networks.canonical(env[PEER])
            unless @settings.proxy?(peer)
                return Reading.new(client: peer, conflict: false)
            end
            hops = canonical(Forwarded.fors(env["HTTP_FORWARDED"]))
            nearest = nearest(hops)
            Reading.new(client: nearest || hops.first || peer,
                        conflict: hops.last == "" || conflict?(env, nearest))
        end

        private

        # Whether the headers bear the LAN client out. From a peer no
        # proxy, none is sent: one that is an undeclared proxy, or a
        # client writing them. From a trusted proxy, they do not
        # conflict.
        def vouched?(env, read)
            unless @settings.proxy?(Networks.canonical(env[PEER]))
                return env["HTTP_X_FORWARDED_FOR"].nil? &&
                       env["HTTP_FORWARDED"].nil?
            end
            !read.conflict?
        end

        # Whether, from a trusted proxy, an X-Forwarded-For contradicts
        # Forwarded's `caller` (its nearest hop no proxy): one with no
        # Forwarded, or walked the same way to another client, or either
        # walk naming no address. A proxy writing it may have passed the
        # client's Forwarded through, whose caller is then the client's
        # to write.
        def conflict?(env, caller)
            forwarded_for = env["HTTP_X_FORWARDED_FOR"] or return false
            return true if env["HTTP_FORWARDED"].nil? || !address?(caller)
            nearest(canonical(Forwarded.x_fors(forwarded_for))) != caller
        end

        # The hop nearest the right that is no proxy; nil for none.
        def nearest(hops) = hops.reverse.find { !@settings.proxy?(it) }

        def canonical(hops) = hops.map { Networks.canonical(it) }

        # The application asking itself, under its name; nil for a
        # request that is not.
        def internal(name)
            name && Caller.new(verdict: :lan, name: "#{@settings.app}:#{name}",
                               how: "app")
        end

        def credential(found)
            Caller.new(verdict: :credential, user: found.name, **found.to_h)
        end

        # On the LAN, an address, and no proxy: a proxy forwards others.
        def lan?(caller)
            address?(caller) && @settings.lan?(caller) &&
                !@settings.proxy?(caller)
        end

        # A LAN caller: named for the user known at the address, if any.
        # A name, not a proof: what a user does to their own way in still
        # wants a key or a session.
        def lan(caller)
            user = @credential.user_at(caller)
            Caller.new(verdict: :lan, name: user || "lan:#{caller}", user:,
                       how: "lan")
        end

        def address?(text) = !Networks.address(text).nil?
    end
end
