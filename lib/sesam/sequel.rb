# frozen_string_literal: true

begin
    require "sequel"
rescue LoadError
    raise LoadError, "sesam/sequel needs the sequel gem: add it to the " \
                     "application's Gemfile"
end

module Sesam
    # The least Sequel the store is taken with: the line the suite runs
    # on. What the store counts on is older (after_commit's :savepoint,
    # which a rolled-back savepoint needs, is from 5.20), but nothing
    # shows sesam right on a Sequel the suite never ran.
    SEQUEL_LEAST = "5.100"
end

if Gem::Version.new(Sequel::VERSION) < Gem::Version.new(Sesam::SEQUEL_LEAST)
    raise LoadError, "sesam/sequel needs sequel #{Sesam::SEQUEL_LEAST} or " \
                     "later, not #{Sequel::VERSION}"
end

require "sesam"
require "sesam/schema"
require "sesam/sequel_store"
