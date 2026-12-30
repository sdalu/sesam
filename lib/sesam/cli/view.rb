# frozen_string_literal: true

module Sesam
    class CLI
        # How text is drawn: tables, titles, and what a word is (STYLES),
        # in colour on a terminal unless NO_COLOR is set (no-color.org)
        # or it is a dumb one. No meaning rests on colour alone. An
        # application whose command draws otherwise answers a View of its
        # own (CLI#view), overriding #paint, #table, #title or #usage:
        # sesam's commands say what a word is, never a colour.
        class View
            # What a word may be, and how it shows here (SGR codes):
            # a user's name, a title, yes, nothing there, an invitation
            # waiting, a secret to copy, what went wrong.
            STYLES = { name: "1", title: "1", yes: "32", none: "2",
                       waiting: "33", secret: "36", error: "31" }.freeze

            NONE = "-"

            # `data` as JSON holds it: a moment in ISO 8601.
            def self.json(data)
                case data
                when Hash
                    data.to_h { |name, held| [json(name), json(held)] }
                when String then Text.shown(data)
                when Array then data.map { json(it) }
                when Time then data.getutc.iso8601(3)
                when Float then number(data)
                else data
                end
            end

            # JSON has no NaN nor infinity.
            def self.number(float) = float.finite? ? float : float.to_s

            # [text, style] of a cell: nothing there, "-"; a list the
            # application holds, its members. The class's own, since an
            # application's View may well name a helper `cell`.
            def self.cell(given)
                given = [given.join(", ")] if given.is_a?(Array) &&
                                              !worded?(given)
                text, style = given
                text = plain(text)
                text.empty? ? [NONE, :none] : [text, style]
            end

            # Whether `given` is [text, style].
            def self.worded?(given)
                given.size == 2 && (given[1].nil? || STYLES.key?(given[1]))
            end

            # `text` with what a terminal would act on taken out.
            def self.plain(text) = Text.shown(text).gsub(/[[:cntrl:]]/, " ")

            def initialize(out, color: View.color?(out))
                @out = out
                @color = color
            end

            def self.color?(out)
                out.respond_to?(:tty?) && out.tty? &&
                    ENV.fetch("NO_COLOR", "").empty? &&
                    ENV.fetch("TERM", "") != "dumb"
            end

            def color? = @color

            # `text` drawn as the `style` it is, one of STYLES.
            def paint(text, style)
                return text.to_s unless color?
                "\e[#{STYLES.fetch(style)}m#{text}\e[0m"
            end

            def title(text) = paint(text, :title)

            # The usage's `lines` as they are drawn on `out`: the output
            # for a help asked for, standard error below a line not read,
            # where #color? (the output's) does not say.
            def usage(lines, _out) = lines

            # What `program` refuses, and why.
            def complaint(program, said)
                "#{program}: #{plain(said)}"
            end

            # Lines of `rows` under `header`, each cell a text or [text,
            # style], columns aligned.
            def table(header, rows)
                rows = rows.map { |row| row.map { View.cell(it) } }
                all = [header.map { [plain(it), :none] }, *rows]
                wide = all.transpose.map do |cells|
                    cells.map { |text, _| text.size }.max
                end
                all.map { |row| line(row, wide) }
            end

            # `header` and `rows` as #table takes them, but the columns
            # where no row holds anything; the first, which names the
            # row, is kept.
            def filled(header, rows)
                kept = header.each_index.select do |at|
                    at.zero? || rows.any? { View.cell(it[at]).first != NONE }
                end
                [header.values_at(*kept), rows.map { it.values_at(*kept) }]
            end

            # Lines of `pairs` ([title, value]...), a value a text or
            # [text, style].
            def pairs(pairs)
                pairs = pairs.map { |title, value| [plain(title), value] }
                wide = pairs.map { |title, _| title.size }.max
                pairs.map do |title, value|
                    text, style = View.cell(value)
                    "#{title.ljust(wide)}  #{styled(text, style)}"
                end
            end

            # `text` with what a terminal would act on taken out: a label
            # or a name comes from its user.
            def plain(text) = View.plain(text)

            # Cells and words the commands are written with.
            def yes(given) = given ? ["yes", :yes] : [NONE, :none]
            def count(number) = number.zero? ? [NONE, :none] : number.to_s
            def moment(time) = time&.strftime("%F %H:%M")
            def day(time) = time&.strftime("%F")

            private

            def styled(text, style) = style ? paint(text, style) : text

            def line(row, wide)
                row.zip(wide).map.with_index(1) do |((text, style), size), at|
                    pad = at == row.size ? "" : " " * (size - text.size)
                    styled(text, style) + pad
                end.join("  ")
            end
        end
    end
end
