# frozen_string_literal: true

require "securerandom"

module Sesam
    class SharedThrottle < Throttle
        # What the Journal's lines say, and how they are read: the first,
        # then one a change. Journal holds @path,
        # @window and @ahead.
        module Lines
            NAME = "sesam-throttle"
            FIRST = /\A#{NAME} 1 (\S+) (\h{16}) (\d+)\n/

            # Nothing, then changes alone: no other's file.
            LINE = %r{[-+xp] [\w+/=]* [\d.e+-]*\n}n
            HOLLOW = /\A\0+(?:#{LINE})*(?:[-+xp][^\n]*)?\z/n

            # Bytes the first line never reaches.
            HEAD = 256

            # Each change's letter.
            LETTERS = { record: "+", take: "-", drop: "x",
                        drop_prefix: "p" }.freeze
            CHANGES = LETTERS.invert.freeze

            # The changes told with a moment.
            DATED = %i[record take].freeze

            private

            def first_line(bound)
                "#{NAME} 1 #{@window} #{SecureRandom.hex(8)} #{bound}\n"
            end

            # Error where the `window` a first line says is none, or
            # another than the one counted over.
            def window!(window)
                return if window == @window.to_s
                raise Error, "#{@path} is no throttle's file" if window.nil?
                raise Error, "#{@path} counts over #{window} seconds, not " \
                             "#{@window}: a file for each window, or " \
                             "delete it"
            end

            def text_of(changes)
                changes.map do |what, key, at|
                    "#{LETTERS.fetch(what)} #{[key].pack("m0")} #{at&.to_f}\n"
                end.join
            end

            # The change `line` tells; nil for none, or for a failure
            # ahead of the clock (#ahead?).
            def change_of(line)
                letter, key, at = line.chomp.split(/ /, 3)
                what = CHANGES[letter] or return
                key = key.to_s.unpack1("m")
                return [what, key] unless DATED.include?(what)
                moment = Float(at, exception: false) or return
                return [what, key, moment] unless
                    what == :record && moment > Throttle.now
                @ahead = true
                nil
            end
        end
    end
end
