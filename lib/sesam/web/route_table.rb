# frozen_string_literal: true

module Sesam
    module Web
        # sesam's own routes compiled once into one matcher (Web::TABLE,
        # of Web::SETS), which every front asks: a request's verb and
        # path are one of sesam's routes, or none. A path matches
        # exactly, a trailing slash added being another path, so that
        # every front serves the same routes; a HEAD is matched as its
        # GET (the front answers it with no body); a capture (`:id`) is
        # one segment of the path, the query string never read, so that
        # `?id=` names nothing. What it matches serves the dispatch, the
        # gate's openness (Web.open?) and no-store alike.
        class RouteTable
            # A route of sesam's a request asks: its route set (a Part),
            # its Route, and its captures by name (a String each).
            Match = Data.define(:set, :route, :params) do
                def action = route.action
                def open = route.open
            end

            # A segment of a path that captures: `:` and a name.
            CAPTURE = /\A:(\w+)\z/

            # `sets`: Parts, each answering its ROUTES.
            def initialize(sets)
                @fixed = {}
                @captured = []
                sets.each do |set|
                    set::ROUTES.each { compiled(set, it) }
                end
                @fixed.freeze
                @captured.freeze
                freeze
            end

            # The Match of `verb` (a request method, "HEAD" as "GET")
            # and `path` (the request's path, its query apart), nil
            # where they are none of sesam's routes.
            def match(verb, path)
                verb = "GET" if verb == "HEAD"
                fixed = @fixed[[verb, path]]
                return Match.new(*fixed, {}) if fixed
                @captured.each do |on, pattern, set, route|
                    found = on == verb && pattern.match(path)
                    return Match.new(set, route, captures(found)) if found
                end
                nil
            end

            private

            def compiled(set, route)
                verb = route.verb.to_s.upcase
                segments = route.path.split("/", -1)
                if segments.none?(CAPTURE)
                    @fixed[[verb, route.path].freeze] = [set, route].freeze
                else
                    @captured << [verb, pattern(segments), set, route].freeze
                end
            end

            # The segments as a pattern: each capture one segment, never
            # empty, named by the capture.
            def pattern(segments)
                parts = segments.map do |segment|
                    name = segment[CAPTURE, 1]
                    name ? "(?<#{name}>[^/]+)" : Regexp.escape(segment)
                end
                Regexp.new("\\A#{parts.join("/")}\\z")
            end

            # A match's captures by name, each unescaped as a path
            # segment is (%XX).
            def captures(found)
                found.named_captures.transform_values do |text|
                    ::Rack::Utils.unescape_path(text)
                end
            end
        end
    end
end
