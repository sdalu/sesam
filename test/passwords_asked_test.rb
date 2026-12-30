# frozen_string_literal: true

require "passwords_asked_support"

# A password sign-in asked of who keeps the passwords, and what is
# counted, refused or passed on of it.
class PasswordsAskedTest < Minitest::Test
    include PasswordsAskedSupport

    def test_who_keeps_it_says_whether_it_is_right
        assert_equal 200, sign_in
        call(:get, "/session")
        assert_equal %w[alice password], reply["data"].values_at("name", "how")
        assert_equal 403, sign_in("alice", "not that password")
        assert_equal "sign_in_refused", reply["code"]
    end

    def test_one_left_in_the_store_is_not_read
        users.password!("alice", "the one kept before")
        assert_equal 403, sign_in("alice", "the one kept before")
        assert_equal 200, sign_in
    end

    def test_the_user_is_asked_for_as_kept
        assert_equal 200, sign_in("ALICE")
        assert_equal ["alice"], @asked
    end

    def test_a_wrong_one_is_counted
        assert_equal [403] * 5, Array.new(5) { sign_in("alice", "wrong") }
        assert_equal 429, sign_in
        assert_equal 5, @asked.size
    end

    # An outage locks no one out.
    def test_one_not_checked_is_refused_and_not_counted
        kept = @directory
        @directory = nil
        assert_equal [503], Array.new(7) { sign_in }.uniq
        assert_refusal 503, "password_unavailable"
        @directory = kept
        assert_equal 200, sign_in
    end

    # A directory may take a bind without a password for anonymous.
    def test_an_empty_one_is_never_asked
        ["", nil, ["x"], 1].each { assert_equal 403, sign_in("alice", it) }
        assert_empty @asked
    end

    # The time taken does not say who has an account.
    def test_a_name_nobody_has_is_asked_and_refused
        @directory["zed"] = PASSWORD
        assert_equal 403, sign_in("zed")
        assert_equal "sign_in_refused", reply["code"]
        assert_equal ["zed"], @asked
    end

    def test_what_no_user_can_be_named_is_not_asked
        ["a)(uid=*", "a,ou=x", "", nil, { "a" => 1 }].each do |name|
            assert_equal 403, sign_in(name), name.inspect
        end
        assert_empty @asked
    end

    def test_any_other_answer_is_no_yes
        [true, nil, "right", 1].each do |said|
            asking { |*| said }
            failed = assert_raises(Sesam::Error) { sign_in }
            assert_match(/check_password returned a #{said.class} /,
                         failed.message)
        end
        assert_equal 401, call(:get, "/session")
    end

    # Edited in place, sesam's own name would sign another in.
    def test_what_the_hook_is_given_is_no_one_else_s
        given = nil
        asking do |_ctx, *said|
            given = said
            :right
        end
        sign_in
        assert_equal [["alice", PASSWORD], [true, true]],
                     [given, given.map(&:frozen?)]
    end

    def test_no_store_is_held_meanwhile
        held = nil
        asking do |*|
            held = @store.in_transaction?
            :right
        end
        sign_in
        refute held
    end
end
