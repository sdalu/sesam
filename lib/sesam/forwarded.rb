# frozen_string_literal: true

require "strscan"

module Sesam
    # The Forwarded request header (RFC 7239): each proxy's hop, left
    # to right, its `for` the caller it saw; and X-Forwarded-For's hops,
    # read only to check it (Access), each as a node is.
    module Forwarded
        # A parameter's name; a value written bare (lenient: a bare
        # IPv6 is read whole), or as a quoted-string, its backslash
        # escapes taken off.
        NAME = /[!#$%&'*+\-.^_`|~0-9A-Za-z]+/
        BARE = /[^\s",;]+/
        QUOTED = /"((?:[^"\\]|\\.)*)"/m

        # What is left of a malformed element, up to the comma that ends
        # it outside quotes, an unterminated quote running to the end.
        REST = /(?:[^",]|"(?:[^"\\]|\\.)*")*/m

        # A node's port (RFC 7239 section 6): digits, or an obfuscated
        # one, "_" and a name.
        PORT = /\A(?:\d{1,5}|_[A-Za-z0-9._-]+)\z/

        # A bracketed IPv6 and what follows it.
        BRACKETED = /\A\[([^\]]+)\](?::(.*))?\z/m

        module_function

        # The `for` of each hop, as an address: quotes, an IPv6's
        # brackets and a port taken off. A comma or a semicolon inside
        # quotes splits nothing. A hop without one, or whose element is
        # malformed (an unterminated quote, a parameter twice, a pair
        # with no value), is "". One naming no address ("unknown", an
        # obfuscated "_name") is kept as written: being no address, it
        # stops a walk and admits nothing, and the failures of the
        # callers behind it are counted under it, apart for each
        # obfuscated name, which a proxy keeps for one client, together
        # for every "unknown".
        def fors(header)
            hops_of(header) do |bytes|
                scanner = StringScanner.new(bytes)
                hops = []
                hops << element(scanner)&.fetch("for", nil) until scanner.eos?
                hops
            end
        end

        # The hops of an X-Forwarded-For, left to right, each read as a
        # Forwarded `for` is, its brackets and port taken off: an empty
        # one kept, naming no address.
        def x_fors(header) = hops_of(header) { it.split(",", -1) }

        # The node of each hop the block reads off `header`, "" for a nil
        # one. Read as bytes, every delimiter being ASCII: bytes that are
        # no text spoil the hop holding them alone, not those the proxies
        # add after it.
        def hops_of(header)
            text = header.to_s
            yield(text.b).map do |hop|
                (hop ? node(hop) : "").dup.force_encoding(text.encoding)
            end
        end

        # The next element's parameters (names downcased), its comma
        # taken; nil for one malformed, skipped whole.
        def element(scanner)
            pairs = {}
            loop do
                break if ended?(scanner)
                name, value = pair(scanner)
                return skipped(scanner) if name.nil? || pairs.key?(name)
                pairs[name] = value
                break if ended?(scanner)
                return skipped(scanner) unless scanner.skip(/[ \t]*;/)
            end
            pairs
        end

        # One name=value, or nil.
        def pair(scanner)
            scanner.skip(/[ \t]*/)
            name = scanner.scan(NAME) or return nil
            return nil unless scanner.skip(/=/)
            value = scanner.scan(BARE) ||
                    (scanner.scan(QUOTED) && scanner[1].gsub(/\\(.)/m, '\1'))
            value && [name.downcase, value]
        end

        # Whether the element ends here: its comma taken, or the header's
        # end.
        def ended?(scanner)
            scanner.skip(/[ \t]*/)
            scanner.eos? || !scanner.skip(/,/).nil?
        end

        def skipped(scanner)
            scanner.skip(REST)
            scanner.check(/"/) ? scanner.terminate : scanner.skip(/,/)
            nil
        end

        # "1.2.3.4", "1.2.3.4:80", "[2001:db8::1]:4711" => the address;
        # "" for anything but nothing or a PORT after it (a malformed
        # hop). A bare IPv6, colons and all, is kept whole.
        def node(value)
            text = value.strip
            return bracketed(text) if text.start_with?("[")
            return text unless text.count(":") == 1
            address, port = text.split(":", 2)
            PORT.match?(port) ? address : ""
        end

        def bracketed(text)
            found = BRACKETED.match(text) or return ""
            address, port = found.captures
            port.nil? || PORT.match?(port) ? address : ""
        end
    end
end
