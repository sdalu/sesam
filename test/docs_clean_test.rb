# frozen_string_literal: true

require "minitest/autorun"

# The guides hold prose, tables and samples, never what a command
# printed: a test run's output pasted into one (its seed line, its
# failures, its tally) reads as part of the guide and passes every
# check of its tables.
class DocsCleanTest < Minitest::Test
    ROOT = File.expand_path("..", __dir__)
    PRINTED = [/^Run options: --seed \d+/,
               /^\d+ runs, \d+ assertions, \d+ failures/,
               /^  \d+\) (Failure|Error):$/].freeze

    def test_no_guide_holds_a_test_run_s_output
        files = Dir[File.join(ROOT, "{README.md,DESIGN.md,docs/*.md}")]
        refute_empty files
        printed = files.flat_map do |file|
            File.foreach(file).with_index(1).filter_map do |line, number|
                next unless PRINTED.any? { line.match?(it) }
                "#{File.basename(file)}:#{number}"
            end
        end
        assert_empty printed, "a test run's output in the guides"
    end
end
