# frozen_string_literal: true

require "cli_support"

# The changes the application is told, and the user no command finds.
class CLIToldTest < Minitest::Test
    include CLISupport

    def test_each_change_is_told_in_its_transaction
        [%w[add carol], %w[invite alice], %w[uninvite alice],
         %w[signout alice], %w[key add alice],
         %w[remove alice]].each { |words| assert_equal 0, cli(*words) }
        assert_equal ["add", "invite", "uninvite", "signout", "key add",
                      "remove"], changes.map(&:first)
        assert_equal [true], @told.map(&:last).uniq
    end

    def test_a_user_unknown_is_refused_wherever_named
        [%w[show zed], %w[remove zed], %w[invite zed], %w[uninvite zed],
         %w[signout zed], %w[password zed], %w[key add zed], %w[key list zed],
         %w[passkey list zed], %w[passkey remove zed x], %w[app remove zed],
         %w[address add zed 192.0.2.1], %w[address list zed]].each do |words|
            assert_equal 1, cli(*words), words.join(" ")
            assert_match(/\Aapp user: no user zed$/, err, words.join(" "))
        end
        assert_empty @told
    end
end
