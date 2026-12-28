# frozen_string_literal: true

require "minitest/autorun"

# The guides hold prose, tables and samples, never what a command
# printed: a test run's output pasted into one (its seed line, its
# failures, its timing, its tally) reads as part of the guide and
# passes every check of its tables.
class DocsCleanTest < Minitest::Test
    ROOT = File.expand_path("..", __dir__)

    # Each shape of a run's output, at any indentation: pasted under a
    # list item or in an indented block it is as much in the guide.
    PRINTED = [/^\s*Run options: --seed \d+/,
               /^\s*Finished in \d+(\.\d+)?s/,
               /^\s*\d+ runs, \d+ assertions, \d+ failures/,
               /^\s*\d+\) (Failure|Error):$/].freeze

    # What a run prints, a line each, as pasted unindented and indented.
    SAMPLES = ["Run options: --seed 4217",
               "Finished in 0.067423s, 14.8317 runs/s, 0.0000 assertions/s.",
               "1 runs, 0 assertions, 0 failures, 0 errors, 0 skips",
               "  1) Failure:"].freeze

    def test_no_guide_holds_a_test_run_s_output
        files = Dir[File.join(ROOT, "{README.md,DESIGN.md,docs/*.md}")]
        refute_empty files
        printed = files.flat_map do |file|
            File.foreach(file).with_index(1).filter_map do |line, number|
                next unless printed?(line)
                "#{File.basename(file)}:#{number}"
            end
        end
        assert_empty printed, "a test run's output in the guides"
    end

    def test_the_guard_reads_a_run_s_output_however_it_is_indented
        ["", "  ", "    ", "\t"].product(SAMPLES).each do |indent, sample|
            line = "#{indent}#{sample}\n"
            assert printed?(line), "not read as printed: #{line.inspect}"
        end
    end

    def test_the_guard_leaves_prose_alone
        prose = ["The run options are in the Rakefile.",
                 "A test finished in time.",
                 "2) The second step asks a passkey:"]
        prose.each { refute printed?("#{it}\n"), "read as printed: #{it}" }
    end

    private

    def printed?(line) = PRINTED.any? { line.match?(it) }
end
