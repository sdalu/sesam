# frozen_string_literal: true

require "sign_in_by_address_support"

# Who a typed text signs in, where the application's `named` is asked
# (SignInByAddressSupport): the login where it is one, else whom the hook
# names, and nobody told apart by a refusal.
class SignInByAddressTest < Minitest::Test
    include SignInByAddressSupport

    def test_an_address_signs_its_user_in_under_their_name
        assert_equal 200, sign_in(" Alice@Example.org ")
        assert_equal "alice", reply.dig("data", "name")
        assert_equal 200, call(:get, "/secret")
        assert_equal "alice", reply.dig("data", "who")
    end

    # Asked for a login too, so that its time says nothing of who has
    # one; what it answers then is not heard.
    def test_a_login_wins_the_hook_asked_all_the_same
        @known["bruno"] = "alice"
        assert_equal 200, sign_in("bruno")
        assert_equal ["bruno", %w[bruno]], [reply.dig("data", "name"), @asked]
    end

    def test_a_refusal_tells_no_one_apart
        refusals = [["zed@example.org", PASSWORD], [MAIL, WRONG],
                    ["alice", WRONG], ["zed", WRONG]].map do |name, password|
            sign_in(name, password)
            told
        end
        assert_equal 403, refusals.first.first
        assert_equal 1, refusals.uniq.size, refusals.uniq.inspect
    end

    # A name no user has, one no user may have, none, and a name in
    # another case.
    def test_the_hook_s_answer_is_a_user_s_name_or_nobody
        { "a@x" => "gone", "b@x" => "not a name", "c@x" => 7,
          "d@x" => "" }.each do |text, answer|
            @known[text] = answer
            assert_equal 403, sign_in(text), text
        end
        @known["e@x"] = "ALICE"
        assert_equal [200, "alice"], [sign_in("e@x"), reply.dig("data", "name")]
    end

    # An application looking an address up by equality would find the
    # first user who has none.
    def test_a_text_of_no_shape_is_nobody_s_and_not_asked
        @known.default = "alice"
        ["", "  ", nil, 12, [MAIL], { "a" => MAIL },
         "a" * 255].each_with_index do |name, at|
            assert_equal 403, sign_in(name, peer: "203.0.113.#{at + 20}"),
                         name.inspect
        end
        assert_empty @asked
        assert_equal 200, sign_in("a" * 254)
    end

    # The users table is read as often for an address of nobody's.
    def test_the_same_reads_whoever_it_is
        reads = [MAIL, "zed@example.org", "alice", "zed"].map do |name|
            counting { sign_in(name, WRONG) }
        end
        assert_equal 1, reads.uniq.size, reads.inspect
    end

    def test_an_address_is_asked_the_second_proof_of_its_user
        @given = { sign_in_named: true, second: %w[passkey] }
        knowing { |_ctx, _text| "alice" }
        Sesam::Passkeys.new(@store).add("alice", id: "k", public_key: "pk",
                                                 sign_count: 0, label: nil)
        assert_equal [202, "alice"],
                     [sign_in(MAIL), reply.dig("data", "name")]
    end

    # Its failure is the application's to hear, and no guess.
    def test_a_hook_that_raises_fails_the_sign_in_and_counts_nothing
        failing = true
        knowing { |*| failing ? raise(IOError, "the directory") : "alice" }
        6.times { assert_raises(IOError) { sign_in("alice", WRONG) } }
        failing = false
        assert_equal 200, sign_in("alice")
    end

    def test_a_hook_that_halts_is_an_error
        knowing { |*| throw(:halt, 200) }
        catch(:halt) do
            assert_raises(Sesam::Error) { sign_in("alice") }
        end
    end

    # Off, as it is unless given: an address is nobody's.
    def test_unless_told_an_address_signs_no_one_in
        asked = []
        @given = { recovery: {} }
        knowing { |_ctx, text| (asked << text) && "alice" }
        assert_equal [403, []], [sign_in(MAIL), asked]
        assert_equal 403, sign_in(" alice")
    end

    private

    # A store noting each read of one user's row.
    class Reading < SimpleDelegator
        def reads = @reads ||= []

        def first(table, **equal)
            reads << equal if table == :users
            super
        end
    end

    # How many times the block has a user's row read.
    def counting
        kept = @store
        @store = Reading.new(kept)
        yield
        @store.reads.size
    ensure
        @store = kept
    end
end
