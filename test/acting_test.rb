# frozen_string_literal: true

require "web_support"

# One acting as another (`how: "as"`): the session is theirs to use, and
# ends with their own (locked, removed, signed out), for good. One given
# by who is no user is held to its own end alone.
class ActingTest < Minitest::Test
    include WebSupport

    def setup
        super
        users.password!("bruno", PASSWORD)
        call(:post, "/session/password", { name: "bruno", password: PASSWORD })
        call(:post, "/as/alice")
        assert_equal %w[alice as bruno], acting
    end

    def test_it_ends_with_what_ends_the_giver_s_own
        ends { users.lock!("bruno") }
        users.unlock!("bruno")
        assert_equal 401, call(:get, "/session"), "it came back"
    end

    def test_it_ends_as_the_giver_is_removed
        ends { users.remove("bruno") }
        users.add("bruno")
        assert_equal 401, call(:get, "/session"), "it is another bruno's"
    end

    def test_locked_then_removed_it_does_not_come_back
        ends { users.lock!("bruno") }
        users.remove("bruno")
        assert_equal 401, call(:get, "/session")
    end

    def test_it_ends_as_the_giver_is_signed_out
        ends { users.end_sessions!("bruno") }
    end

    # And as before with what ends hers.
    def test_it_ends_with_what_was_given_for_the_user
        ends { users.end_given!("alice") }
    end

    # Ended by another process once the application's guard let him
    # through, before the session is given: given under what the guard
    # read, it has ended too.
    %i[end_sessions! lock! remove].each do |ending|
        define_method("test_one_given_after_#{ending}_is_ended") do
            acting_after { users.public_send(ending, "bruno") }
            assert_equal 401, call(:get, "/session")
        end
    end

    def test_one_given_by_no_user_goes_on
        clear_cookies
        call(:post, "/as/alice", peer: LAN)
        assert_equal ["alice", "as", "lan:#{LAN}"], acting
        users.lock!("bruno")
        assert_equal 200, call(:get, "/session")
    end

    # A link is its user's to follow, whoever gave it.
    def test_a_link_outlives_who_gave_it
        clear_cookies
        token = Sesam::Tokens.new(SECRET)
                             .issue("link", "alice", store: @store,
                                                     data: "bruno")
        assert_equal 200, call(:post, "/session/link", { token: })
        users.remove("bruno")
        assert_equal 200, call(:get, "/session")
    end

    # Without its giver's generation, one a user gives is no session: an
    # application making its own cookie says it.
    def test_a_cookie_of_the_core_s_says_its_giver_s
        gens = gens_of("alice")
        [[nil, false], [users.gens("bruno"), true]].each do |giver, open|
            value = session.cookie_for("alice", "/", gens:, how: "as",
                                                     by: "bruno", giver:)
            env = { "HTTP_COOKIE" => "#{session.cookie}=#{value[:value]}" }
            assert_equal open, access.allow?(from(WAN, **env)), giver.inspect
        end
    end

    private

    # bruno's request to act as alice, the block run once it is let in.
    def acting_after(&meanwhile)
        app.post("/slow") do
            name = sesam.who
            meanwhile.call
            sesam.sign_in("alice", how: "as", by: name)
            sesam.answer({})
        end
        call(:post, "/session/password", { name: "bruno", password: PASSWORD })
        assert_equal 200, call(:post, "/slow")
    end

    # The session, open until the block, ends by it.
    def ends
        assert_equal 200, call(:get, "/session")
        yield
        assert_equal 401, call(:get, "/session")
    end

    def acting
        call(:get, "/session")
        reply["data"].values_at("name", "how", "by")
    end
end
