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
                sesam_refuse(401, :sign_in_required)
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
                sesam_refuse(403, :cross_origin)
            end

            def sesam_open?
                OPEN.include?([request.request_method, request.path_info])
            end

            # Who is calling: a user's name, lan:ADDR, or nil before the
            # gate.
            def who = @caller&.name

            # The caller whole (Access::Caller): who, and how they came
            # (how, by, issued), for an application's own rules; nil
            # before the gate.
            def sesam_caller = @caller

            # The caller by their own proof (not the LAN, not a
            # session given on their behalf), given at most `within`
            # seconds ago (Settings#fresh_for unless said): what a
            # grave change asks for (a new mail address, which can
            # reset a password). 403 proof_required else; a key gives
            # no moment, so it is never fresh.
            def sesam_proof!(within: sesam.fresh_for)
                name = named!
                issued = @caller.issued
                fresh = issued && issued >= Stamp.ms(Time.now - within)
                sesam_refuse(403, :proof_required) unless fresh
                name
            end

            # The browser signed in as `name`: a session (the name, signed;
            # no secret in it) scoped to the mount; 404 where there is no
            # session to give. `how` says how (Session::HOWS): an
            # application giving one on a user's behalf says "link" or
            # "as", and `by` whom, which marks it (Session::MARKED).
            def signed_in!(name, how:, by: nil)
                session = sesam.session or sesam_refuse(404, :sign_in_off)
                now = Time.now
                response.set_cookie(session.cookie,
                                    session.cookie_for(name, sesam.mount,
                                                       how:, by:, now:))
                @caller = Access::Caller.new(verdict: :credential, name:,
                                             user: name, how:, by:,
                                             issued: Stamp.ms(now))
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
                own_origins.include?(origin_of(origin))
            end

            # The origins this request was asked by, whole: another port
            # or scheme of the same host is another application, as
            # same-site is. Its Host, which only the application's host
            # authorization vouches for, and the host a proxy says it
            # forwarded, each at the scheme the request came by (a proxy
            # ending TLS says https), and the origin passkeys are bound
            # to, which a proxy renaming the Host still leaves. A page
            # can set none of these headers without a preflight, so none
            # needs a proxy trusted. The port is the one each authority
            # writes, never Rack's #port, which reads the client's own
            # out of a Forwarded `for`.
            def own_origins
                scheme = request.scheme
                [request.host_authority, request.forwarded_authority]
                    .filter_map { origin_of("#{scheme}://#{it}") if it } +
                    [origin_of(sesam.passkey&.origin.to_s)].compact
            end

            # An origin as compared: its scheme, its host in lower case,
            # its port (the scheme's own where none is written); nil for
            # none ("null"), an empty host, or one unreadable.
            def origin_of(uri)
                parsed = URI(uri)
                host = parsed.host&.downcase
                return if parsed.scheme.nil? || host.nil? || host.empty?
                [parsed.scheme.downcase, host, parsed.port]
            rescue URI::InvalidURIError
                nil
            end

            def ways_in
                sesam.accept.sign_in + (sesam.recovery ? ["recover"] : [])
            end
        end
    end
end
