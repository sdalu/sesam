# frozen_string_literal: true

require "uri"

module Sesam
    module Sinatra
        # The application's door, run before every route but those open to
        # all (#sesam_open?): who is calling (Access), refused with a 401
        # and the ways past it; and the session a browser is given once it
        # has proved who it is (a password, a passkey), the one thing it
        # cannot keep for itself.
        module Gate
            # What a browser's Sec-Fetch-Site says of a request made for
            # this application: by its own page, or by the person (an
            # address typed, a bookmark). same-site is another origin:
            # a sibling under the same domain is not this application.
            OWN_FETCH = %w[same-origin none].freeze

            # Admits the caller, remembered for the route (#who), or
            # refuses it: WWW-Authenticate, and the browser's ways in for
            # a sign-in screen to offer (empty for none), `recover` among
            # them where a link may be asked for (Settings#recovery).
            def admit!
                @caller = sesam.access.caller_for(request.env)
                return unless @caller.refused?
                headers("WWW-Authenticate" => sesam.realm,
                        sesam.sign_in_header => ways_in.join(" "))
                refuse(401, "sign in, or send a key from this network: " \
                            "Authorization: Bearer KEY")
            end

            # A write a browser makes for a page of another origin is
            # refused (403), open route or not: a page elsewhere must not
            # drive a LAN browser into acting, nor sign it in as someone
            # else. The browser says where the page is in Sec-Fetch-Site,
            # which it sends over https only, and in Origin, which it
            # sends over plain http too; no page can set either. A
            # program sends neither and passes.
            def same_origin!
                return if request.get? || request.head? || request.options?
                return if own_origin?
                refuse(403, "a write from another origin is refused")
            end

            def sesam_open?
                OPEN.include?([request.request_method, request.path_info])
            end

            # Who is calling: a user's name, lan:ADDR, or nil before the
            # gate.
            def who = @caller&.name

            # The browser signed in as `name`: a session (the name, signed;
            # no secret in it) scoped to the mount; 404 where there is no
            # session to give.
            def signed_in!(name)
                session = sesam.session or
                    refuse(404, "signing in is not configured here")
                @caller = Access::Caller.new(verdict: :credential, name:,
                                             user: name)
                response.set_cookie(session.cookie,
                                    session.cookie_for(name, sesam.mount))
            end

            private

            def sesam = settings.sesam

            # Whether the page asking is this application's: by
            # Sec-Fetch-Site where the browser sends it, its own verdict;
            # else by Origin, absent for no page at all (a program, a
            # link followed), "null" for one that hides where it is.
            def own_origin?
                fetch = request.env["HTTP_SEC_FETCH_SITE"]
                return OWN_FETCH.include?(fetch) if fetch
                origin = request.env["HTTP_ORIGIN"] or return true
                own_hosts.include?(host_of(origin))
            end

            # The names this request was asked by: its Host, which the
            # host authorization has let in, the host a proxy says it
            # forwarded, and the origin passkeys are bound to, which a
            # proxy renaming the Host still leaves. Neither header can be
            # set by a page, so neither needs a proxy trusted. A port is
            # not compared: a proxy changes it.
            def own_hosts
                [request.host_authority, request.forwarded_authority]
                    .filter_map { host_of("//#{it}") if it } +
                    [host_of(sesam.passkey&.origin.to_s)].compact
            end

            # The host `uri` names, in lower case; nil for none ("null")
            # or one unreadable.
            def host_of(uri)
                URI(uri).host&.downcase
            rescue URI::InvalidURIError
                nil
            end

            def ways_in
                sesam.accept.sign_in + (sesam.recovery ? ["recover"] : [])
            end
        end
    end
end
