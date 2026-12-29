# frozen_string_literal: true

require "sign_in_by_address_support"

# How a sign-in by an address is counted (ThrottleKeys#try_key): by the
# text typed, never by whom it names, so that no count tells whose an
# address is; before the hook is asked.
class SignInByAddressCountsTest < Minitest::Test
    include SignInByAddressSupport

    OTHER = "198.51.100.8"

    def test_a_login_locked_says_nothing_of_its_address
        assert_equal [403] * 5, wrong("alice")
        assert_equal 429, sign_in("alice")
        assert_equal 403, sign_in(MAIL, WRONG)
    end

    def test_an_address_locked_leaves_its_login
        wrong(MAIL)
        assert_equal 429, sign_in(MAIL)
        assert_operator last_response["retry-after"].to_i, :>, 0
        assert_equal 200, sign_in("alice")
    end

    # One office: an address locked there locks no other.
    def test_an_address_locked_locks_no_other
        @known["bruno@example.org"] = "bruno"
        wrong("zed@example.org")
        assert_equal 429, sign_in("ZED@example.org ")
        assert_equal 200, sign_in("bruno@example.org")
    end

    def test_a_try_past_the_limit_asks_nobody
        wrong(MAIL)
        @asked.clear
        assert_equal 429, sign_in(MAIL)
        assert_empty @asked
    end

    # Whatever the texts, an address of the network tries twenty times.
    def test_the_texts_of_one_user_are_bounded_by_the_client
        tried = Array.new(4) { |at| "alias#{at}@example.org" }
        tried.each { @known[it] = "alice" }
        answers = tried.flat_map { wrong(it) }
        assert_equal [403] * 20, answers
        assert_equal 429, sign_in("alice")
        assert_equal 200, sign_in("alice", peer: OTHER)
    end

    def test_a_right_password_forgets_the_text_s_and_the_login_s
        [WAN, OTHER].each { |peer| wrong("alice", 4, peer:) }
        wrong(MAIL, 4)
        assert_equal 200, sign_in(MAIL)
        assert_equal [403] * 10, wrong("alice") + wrong(MAIL)
        assert_equal [403, 429], wrong("alice", 2, peer: OTHER)
    end

    # The text the try is counted by is not the hook's to change: its
    # failures would outlive a right password.
    def test_the_hook_is_handed_a_frozen_text
        handed = nil
        knowing { |_ctx, text| (handed = text) && "alice" }
        sign_in(" #{MAIL} ")
        assert_equal [MAIL, true], [handed, handed.frozen?]
    end

    # A text that is a login's shape and an address's digest are never
    # one key; the address is not in the counter's keys.
    def test_the_counter_holds_no_address
        throttle = Noting.new(Sesam::Throttle.new(window: 900))
        @given = { sign_in_named: true, throttle: }
        knowing { |*| "alice" }
        sign_in(MAIL, WRONG)
        assert_equal 2, throttle.keys.size
        refute_includes throttle.keys.join(" "), "alice"
    end

    # A throttle noting the keys counted.
    class Noting < SimpleDelegator
        def keys = @keys ||= []

        def attempt!(key, *, **)
            keys << key
            super
        end
    end
end
