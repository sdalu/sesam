# frozen_string_literal: true

require "fileutils"

require "sesam/forks"
require "sesam/shared_throttle/lines"

module Sesam
    class SharedThrottle < Throttle
        # The file SharedThrottles share: a first line, then one a change
        # (Throttle#change), in order. The first says the window, the
        # file's own id, drawn anew each time it is written whole, by
        # which a process knows that what it read is gone, and the size
        # past which it is written so again. A key is in base64, so that
        # none breaks a line.
        #
        # Read and written at a place said (pread, pwrite), nothing kept
        # in Ruby's buffer: a process forked meanwhile would write it
        # again as it ends. A change is not synced to the disk: lost with
        # the machine, a count costs a guesser one window.
        class Journal
            include Lines

            # The size under which the file is never written anew, in
            # bytes; past it, at twice what it held then: written whole
            # so, each change costs a few others' at most.
            FLOOR = 65_536

            def initialize(path, window)
                @path = path
                @window = window.to_f
                forget
                Forks.known(self)
            end

            # The block run while no other process has the file, opened
            # for it. One written anew (#renew) or removed while the lock
            # was waited for is no longer the one at the path: again.
            def alone
                loop do
                    opened do |file|
                        return yield if File.identical?(file, @path)
                    end
                end
            end

            # In a process just forked (Forks): the file another thread
            # had open is the parent's, and its lock with it, which this
            # copy would hold for as long as the process lives.
            def forked!
                @file&.close
                @file = nil
                forget
            end

            # Nothing read yet: all of it is news.
            def forget
                @id = nil
                @read = 0
                @ahead = false
            end

            # Whether #news met a failure at a moment still to come, of
            # another start of the machine's: to be dropped from the file
            # (#renew), or a process reading it later would count it.
            def ahead? = @ahead

            # The changes written since the last call ([change, key,
            # moment]); the block called first where they are all there
            # is, what was read before being gone.
            def news(&)
                @ahead = false
                return begun(&) if @file.stat.zero? || hollow?
                started(&)
                return begun(&) if @file.size < @read
                ended.filter_map { change_of(it) }
            end

            # `changes` written, or false where the file would pass its
            # bound: #renew is then to be called.
            def add(changes)
                text = text_of(changes)
                return false if @read + text.bytesize > @bound
                put(text, @read)
                @read += text.bytesize
            end

            # The file replaced by one of `changes` alone, whole or not
            # at all: the last thing done of it while it is held.
            def renew(changes)
                text = text_of(changes)
                whole = first_line([FLOOR, 2 * text.bytesize].max) + text
                File.rename(beside(whole), @path)
                forget
            rescue SystemCallError
                FileUtils.rm_f(made)
                raise
            end

            private

            # Where the file's next is written.
            def made = "#{@path}.new"

            # The path of a file holding `whole`, on the disk before it
            # takes the journal's place.
            def beside(whole)
                flags = File::WRONLY | File::CREAT | File::TRUNC
                File.open(made, flags | File::BINARY, 0o600) do |file|
                    file.sync = true
                    file.write(whole)
                    file.fsync
                    file.path
                end
            end

            def opened
                flags = File::RDWR | File::CREAT | File::BINARY
                File.open(@path, flags, 0o600) do |file|
                    @file = file
                    file.flock(File::LOCK_EX)
                    yield file
                ensure
                    file.flock(File::LOCK_UN)
                    @file = nil
                end
            end

            # Whether the file begins with a hole: emptied by someone else
            # as a change was written at its place, or left so by the
            # machine failing. Read whole only then.
            def hollow?
                @file.pread(1, 0) == "\0" &&
                    HOLLOW.match?(@file.pread(@file.size, 0))
            end

            # An empty file (new, emptied, or hollow), or one cut below what was
            # read of it, begun again, with nothing counted.
            def begun
                yield
                forget
                @file.truncate(0)
                put(first_line(FLOOR), 0)
                started { nil }
                []
            rescue SystemCallError
                @file.truncate(0)
                raise
            end

            # The first line read: where the file was written whole since,
            # what was read before is gone.
            def started
                first = @file.pread(HEAD, 0)
                window, id, bound = FIRST.match(first)&.captures
                window!(window)
                @bound = bound.to_i
                return if id == @id
                yield
                @id = id
                @read = first.index("\n") + 1
            end

            # The whole lines not read yet. One a process was stopped
            # within is not read: the next is written over it.
            def ended
                left = @file.size - @read
                return [] if left.zero?
                whole = @file.pread(left, @read)[/.*\n/mn].to_s
                @read += whole.bytesize
                whole.lines
            end

            def put(text, at)
                done = 0
                while done < text.bytesize
                    done += @file.pwrite(text.byteslice(done..), at + done)
                end
            end
        end
    end
end
