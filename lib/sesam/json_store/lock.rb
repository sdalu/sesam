# frozen_string_literal: true

module Sesam
    class JsonStore
        # The lock beside the document, PATH.lock: one flock, held for a
        # whole transaction (Transactions), that one process has at a
        # time. JsonStore holds @path, and @lock its open file.
        module Lock
            private

            # The block run while no other process has the lock.
            def alone
                path = "#{@path}.lock"
                lock_made(path) unless File.exist?(path)
                File.open(path, File::RDWR) do |lock|
                    @lock = lock
                    lock.flock(File::LOCK_EX)
                    yield
                ensure
                    unlocked
                end
            end

            # The lock let go of before its file is closed: closing alone
            # would leave it to a process forked meanwhile until that one
            # has closed its copy. None in the child, whose copy #forked!
            # closed.
            def unlocked
                @lock&.flock(File::LOCK_UN)
                @lock = nil
            end

            # The lock file made with the document's access (Disk.given),
            # so that whoever the document is shared with locks it too,
            # and its owner always; 0600 where there is no document. One
            # another process made meanwhile is left as it is.
            def lock_made(path)
                old = File.exist?(@path) ? File.stat(@path) : nil
                flags = File::RDWR | File::CREAT | File::EXCL
                File.open(path, flags, 0o600) do |lock|
                    Disk.given(lock, old, least: 0o600)
                end
            rescue Errno::EEXIST
                nil
            end
        end
    end
end
