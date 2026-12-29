# frozen_string_literal: true

require "uri"

module Sesam
    module Web
        # The gate, as the request's Request runs it (Request#admit!,
        # Request#same_origin!, each once a request): who is calling,
        # and whether a write was asked by a page of this application's.
        class Gate < Part
            # What a browser's Sec-Fetch-Site says of a request made for
            # this application: by its own page, or by the person (an
            # address typed, a bookmark). same-site is another origin:
            # a sibling under the same domain is not this application.
            OWN_FETCH = %w[same-origin none].freeze

            # The scheme of the page a WebSocket's request comes from,
            # as its Origin writes it, by the one a server or a proxy
            # may give the handshake.
            PAGE_SCHEMES = { "ws" => "http", "wss" => "https" }.freeze

            # The caller, or a refusal of them (401): WWW-Authenticate,
            # and the browser's ways in for a sign-in screen to offer
            # (empty for none), `recover` among them where a link may be
            # asked for (Settings#recovery).
            def caller!
                found = sesam.access.caller_for(env)
                return found unless found.refused?
                refused!
            end

            # The 401 a caller refused is answered, its headers with it
            # (the refusal's own: Output#kept_headers):
            # at the gate, or where the caller's user was removed since
            # (Request#gone!).
            def refused!
                kept_headers("WWW-Authenticate" => sesam.realm,
                             sesam.sign_in_header => ways_in.join(" "))
                sesam_request.refuse(401, :sign_in_required)
            end

            # A write a browser makes for a page of another origin is
            # refused (403), open route or not: a page elsewhere must not
            # drive a LAN browser into acting, nor sign it in as someone
            # else. The browser says where the page is in Sec-Fetch-Site,
            # which it sends over https only (and Chrome on no
            # WebSocket's handshake), and in Origin, which it sends over
            # plain http too; no page can set either. A program sends
            # neither and passes. A read asking an upgrade is a write
            # here (#read?).
            def same_origin!
                return if read? || own_origin?
                sesam_request.refuse(403, :cross_origin)
            end

            private

            def http = sesam_request.http

            def env = sesam_request.env

            # Whether the request reads alone: a GET, HEAD or OPTIONS, but
            # one asking an upgrade (a WebSocket's handshake), which a page
            # elsewhere may open with the browser's cookie and then write
            # through. Told by Upgrade alone, never by Connection beside
            # it, which a proxy rewrites; HTTP/2's handshake is a CONNECT,
            # unless its server gives it as a GET (#upgrade?).
            def read?
                return false if upgrade?
                http.get? || http.head? || http.options?
            end

            # Whether the request asks an upgrade: by its Upgrade header,
            # or by the protocols a Rack 3 server read of it (or of
            # HTTP/2's :protocol), which may be all it hands over.
            def upgrade?
                [env["HTTP_UPGRADE"], *env["rack.protocol"]]
                    .any? { !it.to_s.empty? }
            end

            # Whether the page asking is this application's: by
            # Sec-Fetch-Site where the browser sends it, its own verdict;
            # else by Origin, absent for no page at all (a program, a
            # link followed), "null" for one that hides where it is.
            def own_origin?
                fetch = env["HTTP_SEC_FETCH_SITE"]
                return OWN_FETCH.include?(fetch) if fetch
                origin = env["HTTP_ORIGIN"] or return true
                own_origins.include?(origin_of(origin))
            end

            # The origins this request was asked by, whole: another port
            # or scheme of the same host is another application, as
            # same-site is. Its Host, which only the application's host
            # authorization vouches for, and the host a proxy says it
            # forwarded, each at the scheme the request came by (a proxy
            # ending TLS says https), and the origin passkeys are bound
            # to, which a proxy renaming the Host still leaves. A
            # WebSocket's scheme is its page's (PAGE_SCHEMES). A page
            # can set none of these headers without a preflight, so none
            # needs a proxy trusted. The port is the one each authority
            # writes, never Rack's #port, which reads the client's own
            # out of a Forwarded `for`.
            def own_origins
                scheme = page_scheme
                [http.host_authority, http.forwarded_authority]
                    .filter_map { origin_of("#{scheme}://#{it}") if it } +
                    [origin_of(sesam.passkey&.origin.to_s)].compact
            end

            # The scheme the request came by, as a page's Origin says it.
            def page_scheme = PAGE_SCHEMES.fetch(http.scheme, http.scheme)

            # An origin as compared: its scheme, its host in lower case,
            # its port (the scheme's own where none is written); nil for
            # none ("null"), an empty host, or one URI refuses, as text
            # or as its scheme's (mailto:x).
            def origin_of(uri)
                parsed = URI(uri)
                host = parsed.host&.downcase
                return if parsed.scheme.nil? || host.nil? || host.empty?
                [parsed.scheme.downcase, host, parsed.port]
            rescue URI::Error
                nil
            end

            def ways_in
                sesam.sign_in + (sesam.recovery ? ["recover"] : [])
            end
        end
    end
end
