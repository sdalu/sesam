# frozen_string_literal: true

module Sesam
    class Passkey
        # The origin passkeys are bound to, as the application configures
        # it: one a browser writes and signs at, or an Error saying what
        # to write.
        module Origin
            # A scheme, then a host and its port; no user, path, query or
            # fragment.
            SHAPE = %r{\A(https?)://([^/?#@]+)\z}i

            # A host (an IPv6 address in its brackets), then a port.
            AUTHORITY = /\A(\[[^\]]*\]|[^:]*)(?::(.*))?\z/m

            # What an origin is written as.
            FORM = "https://HOST[:PORT] (http on localhost alone), no " \
                   "user, path, query or fragment"

            # An address as a browser reads one: IPv6 in brackets, or a
            # last label that is a number, which makes the whole an IPv4.
            ADDRESS = /\A\[|(?:\A|\.)(?:\d+|0x\h*)\.?\z/i

            # A DNS name: labels of letters, digits, underscores (no host
            # name's, but browsers sign at one) and inner hyphens.
            LABEL = /[a-z0-9_](?:[a-z0-9_-]{0,61}[a-z0-9_])?/i
            NAME = /\A(?=.{1,254}\z)#{LABEL}(?:\.#{LABEL})*\.?\z/

            # A port in plain decimal, and the ones there are.
            DECIMAL = /\A[1-9]\d{0,4}\z/
            PORTS = (1..65_535)

            # The port a scheme's origin leaves unwritten.
            DEFAULT_PORT = { "https" => ":443", "http" => ":80" }.freeze

            module_function

            # `given`, a trailing slash taken off; Error for one no
            # browser would sign at, and for one written otherwise than
            # a browser writes it.
            def of(given)
                text = given.to_s.strip.chomp("/")
                right = instead(text) or return text
                raise Passkey::Error, "origin: #{right}, " \
                                      "not #{given.inspect}"
            end

            # What to write instead of `text`, nil where it is right.
            def instead(text)
                scheme, authority = SHAPE.match(text)&.captures
                return FORM unless scheme
                host, port = AUTHORITY.match(authority)&.captures
                host_instead(host.to_s) || port_instead(port) ||
                    scheme_instead(scheme, host) || written_instead(text)
            end

            def host_instead(host)
                if ADDRESS.match?(host)
                    "a host name, WebAuthn taking no IP address"
                elsif !host.ascii_only?
                    "its host in punycode (xn--...), as a browser writes it"
                elsif !NAME.match?(host)
                    "a host that is a DNS name (letters, digits, - _ and .)"
                end
            end

            def port_instead(port)
                return if port.nil? ||
                          (DECIMAL.match?(port) && PORTS.cover?(port.to_i))
                "a port from 1 to 65535, in plain decimal"
            end

            # Plain http is refused but on localhost, which browsers
            # count as secure.
            def scheme_instead(scheme, host)
                FORM if scheme.casecmp?("http") && !host.casecmp?("localhost")
            end

            # The origin as a browser writes it (scheme and host in lower
            # case, the scheme's default port left out) where `text` is
            # not: the gem compares exactly, so every ceremony would be
            # refused.
            def written_instead(text)
                origin = text.downcase
                scheme = origin[/\A[a-z]+/]
                written = origin.delete_suffix(DEFAULT_PORT.fetch(scheme))
                "#{written.inspect}, as a browser writes it" unless
                    written == text
            end
        end
    end
end
