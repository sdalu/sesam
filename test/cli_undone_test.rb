# frozen_string_literal: true

require "cli_programs"

# What a command that failed says of the change it made: kept, undone, or
# not undone, for a command of the application's as for sesam's.
class CLIUndoneTest < Minitest::Test
    include CLIPrograms

    # The one there before is not this run's to remove.
    def test_a_name_taken_is_left_as_it_was
        assert_equal 0, program
        assert_equal 1, program
        assert_match(/program-backup exists already/, err)
        assert_equal 1, @users.keys_of("program-backup").size
        assert_equal [["program add", "program-backup"]], changes
    end

    def test_one_removed_meanwhile_is_not_undone
        Programs.meanwhile = lambda do |name|
            @users.remove(name)
            raise Sesam::CLI::Error, "too late"
        end
        assert_equal 1, program
        assert_equal "app user: too late\n", err
        assert_equal ["program add"], changes.map(&:first)
    end

    def test_a_change_undone_is_not_said_to_be_kept
        Programs.failing = ["program add"]
        assert_equal 1, program
        assert_match(/failed: the notice; the change is undone/, err)
        assert_equal %w[alice], @users.names
    end

    # The undoing kept, and its own notice failing: the first failure is
    # what is said.
    def test_an_undoing_whose_notice_fails_is_done
        Programs.failing = ["program remove"]
        assert_equal 1, closed("program", "add", "backup", klass: Programs)
        assert_equal "app user: Broken pipe\n", err
        assert_equal %w[alice], @users.names
    end

    def test_a_change_not_printed_is_said_to_be_kept
        [%w[lock alice], %w[unlock alice], %w[signout alice],
         %w[remove alice]].each do |words|
            assert_equal 1, closed(*words)
            assert_equal "app user: the change is kept, but was not " \
                         "printed: Broken pipe\n", err, words.join(" ")
        end
        assert_empty @users.names
    end

    # Mailed: its link works.
    def test_an_invitation_mailed_is_said_to_be_kept
        @known["alice"] = "alice@example.org"
        assert_equal 1, closed("invite", "alice")
        assert_match(/the change is kept, but was not printed/, err)
        assert_equal 1, @store.count(:invites)
    end

    def test_what_changed_nothing_is_not
        [%w[unlock alice], %w[uninvite alice], %w[list]].each do |words|
            assert_equal 1, closed(*words)
            assert_equal "app user: Broken pipe\n", err
        end
    end

    def test_a_link_or_a_key_not_printed_is_said_to_be_gone
        assert_equal 1, closed("invite", "alice")
        assert_match(/handed over \(Broken pipe\), and is withdrawn/, err)
        assert_equal 1, closed("key", "add", "alice")
        assert_match(/not shown \(Broken pipe\), and is removed/, err)
    end
end
