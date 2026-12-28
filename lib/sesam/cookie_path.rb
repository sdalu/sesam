# frozen_string_literal: true

module Sesam
    # What a cookie may be scoped to (Settings#cookie_path, and the
    # path Session's cookies are given): a path a browser asks for, and
    # one Rack writes into Set-Cookie as given without ending it.
    module CookiePath
        # Segments from "/", each of a URI path's characters (RFC 3986)
        # but ";" and ",", where they would end the Path or the cookie.
        SHAPE = %r{\A(?:/[A-Za-z0-9\-._~!$&'()*+=:@%]*)+\z}

        # A "." or ".." segment, written "%2e" too: a browser removes
        # them from every path it asks for, so that a cookie scoped
        # under one would never be sent back.
        DOT_SEGMENT = %r{/(?:\.|%2e){1,2}(?=/|\z)}i

        # Whether `path` is a String SHAPE takes, holding no
        # DOT_SEGMENT.
        def self.taken?(path)
            path.is_a?(String) && SHAPE.match?(path) &&
                !DOT_SEGMENT.match?(path)
        end
    end
end
