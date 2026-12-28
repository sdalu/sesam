# frozen_string_literal: true

require "test_helper"

# docs/refusals.md opens with a table of every code of MESSAGES, the
# status its route answers it at and its English; this reads the table
# back out of the Markdown and compares it with the code: the codes and
# English with MESSAGES, the statuses with where each code is refused
# in lib/.
class RefusalsTableTest < Minitest::Test
    ROOT = File.expand_path("..", __dir__)
    GUIDE = File.join(ROOT, "docs/refusals.md")
    ROW = /\A\| `(\w+)` \| ([^|]*?) \| `(.*)` \|\z/

    # The table's rows by code: [status, English].
    def table(text = File.read(GUIDE))
        glance = text[/^## At a glance\n(.*?)^## /m, 1]
        refute_nil glance, "no 'At a glance' part in docs/refusals.md"
        glance.lines.map(&:chomp).filter_map do |line|
            next unless line.start_with?("| `")
            row = ROW.match(line)
            refute_nil row, "a row the test cannot read: #{line}"
            [row[1].to_sym, [row[2], row[3].gsub('\|', "|")]]
        end.to_h
    end

    def sources
        (Dir["#{ROOT}/lib/**/*.rb"] - [File.join(ROOT, "lib/sesam/message.rb")])
            .to_h { [it, File.read(it)] }
    end

    def every(pattern)
        sources.values.flat_map { |text| text.scan(pattern) }
    end

    # The statuses each code is answered at, read where it is refused:
    # a refuse(STATUS, :code) call; a Proof's `off`, which Part#offered!
    # answers 404; a Proof's `refusal:`, which the confirmation and the
    # second step answer 403; a new password's refusal, which a change of
    # password answers 422. A code of the core's Users alone is raised
    # as Users::Error, never answered by a route of its own.
    def answered
        found = Hash.new { |hash, code| hash[code] = [] }
        %i[refused off refusal password].each do |kind|
            send(kind).each { |code, status| found[code] << status }
        end
        found.transform_values { it.uniq.sort.join(", ") }
    end

    def refused
        every(/refuse\((\d{3}),\s*:(\w+)/).map { |s, c| [c.to_sym, s] }
    end

    def off = every(/def off = :(\w+)/).flatten.map { [it.to_sym, "404"] }

    def refusal = every(/refusal: :(\w+)/).flatten.map { [it.to_sym, "403"] }

    def password
        text = File.read("#{ROOT}/lib/sesam/password.rb")
        text.scan(/Message\.new\(code: :(\w+)/).flatten
            .map { [it.to_sym, "422"] }
    end

    def test_the_routes_answer_as_the_statuses_are_read
        text = sources.values.join
        assert_includes text, "refuse(404, proof.off)"
        assert_includes text, "refuse(403, bound.refusal)"
        assert_includes text, "refuse(422, said.code"
    end

    def test_every_code_has_a_row_and_no_other_has
        assert_equal Sesam::MESSAGES.keys.sort, table.keys.sort
    end

    def test_each_english_is_the_codes
        table.each do |code, (_, english)|
            assert_equal Sesam::MESSAGES.fetch(code), english, code.to_s
        end
    end

    def test_each_status_is_where_the_code_is_refused
        seen = answered
        table.each do |code, (status, _)|
            assert_equal seen.fetch(code, "none"), status, code.to_s
        end
    end
end
