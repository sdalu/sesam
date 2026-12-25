# frozen_string_literal: true

begin
    require "sequel"
rescue LoadError
    raise LoadError, "sesam/sequel needs the sequel gem: add it to the " \
                     "application's Gemfile"
end

require "sesam"
require "sesam/schema"
require "sesam/sequel_store"
