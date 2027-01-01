# frozen_string_literal: true

require "sesam/throttle"
require "sesam/shared_throttle/journal"

module Sesam
    # A Throttle the processes of one machine share (puma's `workers N`),
    # by a file each is given the path of: a key's limit is then one for
    # them all, where a Throttle each would multiply it by N.
    #
    # Each process keeps the counts in memory as a Throttle does, and the
    # file is the journal of what changed them (Journal): under its lock,
    # a call reads what the others wrote since, rules, and writes its own
    # change. So a count and the check before it are one step for every
    # process, a try past its limit writes nothing, and the whole is read
    # again only where it was written anew. Nothing is asked of the
    # store: a count is no part of the change it guards, which a refusal
    # rolls back, and a store locked by that change would keep the count
    # waiting for it.
    #
    # The moments are the monotonic clock's, which the processes of one
    # machine share, and those of another do not: never on a file served
    # to several. A machine started again starts its clock again: what
    # the file holds from before then is dropped where it is ahead of the
    # clock, and else counts one window at most.
    class SharedThrottle < Throttle
        # path: the file, made where there is none (0600), in a directory
        # only the application writes. One that is no journal is refused
        # and left as it is, as is one of another window (Error), whose
        # failures do not count for as long.
        def initialize(path, window:)
            super(window:)
            @path = File.realdirpath(path)
            @journal = Journal.new(@path, window)
            @said = []
            turn { nil }
            writable!(File.dirname(@path))
        end

        # The file, links followed: what it is replaced by (Journal#renew)
        # then takes its place for all who were given it by one.
        attr_reader :path

        # Two on one file count as one (Settings' DAILY_SHARED).
        def ==(other) = other.is_a?(SharedThrottle) && path == other.path

        # A key is its bytes, as the file gives them back, whatever
        # encoding it is given in.
        %i[blocked? retry_in failed! attempt! release! clear!
           clear_prefix!].each do |name|
            define_method(name) do |key, *given, **named|
                super(key.b, *given, **named)
            end
        end

        private

        # Error for a directory the file could not be written anew in,
        # which would be met only once it has grown.
        def writable!(dir)
            return if File.writable?(dir)
            raise Error, "#{dir}: a directory to write in, for #{@path}"
        end

        # The block run with no other thread nor process counting, the
        # counts as they all left them. One that fails on the way (the
        # disk full, a Timeout) leaves memory and file apart: all is read
        # again at the next.
        def turn(&)
            super do
                whole = false
                value = @journal.alone { in_step(&) }
                whole = true
                value
            ensure
                @journal.forget unless whole
            end
        end

        def in_step
            @said.clear
            caught_up
            value = yield
            write if @journal.ahead? || @said.any?
            value
        end

        # What the others changed since, done here too.
        def caught_up
            lines = @journal.news { @hits.clear }
            lines.each { |what, key, at| send(what, key, *at) }
        end

        def change(what, *given)
            super.tap { @said << [what, *given] unless it.nil? }
        end

        # What changed, added to the journal; the journal made anew of
        # the counts alone where it has grown past its bound, or holds
        # failures no clock has reached.
        def write
            return if !@journal.ahead? && @journal.add(@said)
            sweep(Throttle.now)
            @journal.renew(@hits.to_a.flat_map do |key, kept|
                kept.map { [:record, key, it] }
            end)
        end
    end
end
