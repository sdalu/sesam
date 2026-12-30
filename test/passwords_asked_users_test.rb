# frozen_string_literal: true

require "passwords_asked_support"

# Whom a password asked elsewhere lets in: a user of sesam's, not
# locked, one the hook adds among them; and what it confirms, and what
# no route sets.
class PasswordsAskedUsersTest < Minitest::Test
    include PasswordsAskedSupport

    def test_a_locked_user_is_refused_as_by_a_wrong_one
        users.lock!("alice")
        assert_equal 403, sign_in
        assert_equal "sign_in_refused", reply["code"]
    end

    def test_one_locked_or_removed_while_it_is_asked_is_not_let_in
        %i[lock! remove].each do |gone|
            asking do |*|
                users.public_send(gone, "alice")
                :right
            end
            assert_equal 403, sign_in, gone
        end
    end

    # As with a password kept here: signed out everywhere, by whatever
    # ends their sessions, while the directory answers.
    def test_sessions_ended_while_it_is_asked_end_this_one
        ended = { end_sessions!: [], lock!: [:unlock!], remove: [:add] }
        ended.each do |first, then_|
            asking do |*|
                [first, *then_].each { users.public_send(it, "alice") }
                :right
            end
            sign_in
            assert_equal 401, call(:get, "/session"), first
        end
    end

    def test_one_the_hook_adds_is_let_in
        asking do |ctx, name, _|
            ctx.settings.with_users { it.add(name) unless it.exists?(name) }
            :right
        end
        assert_equal 200, sign_in("carol")
        assert_equal "carol", reply.dig("data", "name")
    end

    def test_an_address_is_its_user_s_and_another_is_asked_as_typed
        @given = { passwords: :asked, sign_in_named: true,
                   reserved: %w[root] }
        app = asked_app
        app.test_hooks.define_method(:named) do |_ctx, text|
            "alice" if text == MAIL
        end
        @app = WebSupport.bind(app)
        assert_equal 200, sign_in(MAIL)
        %w[zed@example.org root].each { assert_equal 403, sign_in(it) }
        assert_equal %w[alice zed@example.org], @asked
    end

    def test_it_confirms_a_change
        sign_in
        assert_equal %w[password], confirmed_by
        [[{}, "confirmation_required"],
         [{ current: "wrong" }, "current_password_refused"]]
            .each do |body, code|
            assert_equal 403, call(:delete, "/sessions", body)
            assert_equal code, reply["code"]
        end
        assert_equal 200, call(:delete, "/sessions", { current: PASSWORD })
    end

    def test_none_is_set_here
        sign_in
        body = { current: PASSWORD, password: "another long one" }
        call(:put, "/session/password", body)
        assert_refusal 404, "password_elsewhere"
        token = users.invite("alice")
        call(:post, "/session/invite", { token:, password: PASSWORD })
        assert_refusal 404, "password_elsewhere"
        call(:post, "/session/invite/check", { token: })
        assert_equal %w[passkey], reply.dig("data", "sign_in")
    end

    # Kept from before, it would open again if passwords were kept anew.
    def test_an_administrator_s_invitation_drops_the_one_left
        users.password!("alice", PASSWORD)
        invite = users.invitation(users.invite("alice"))
        Sesam::Proofs::Password.new.reset(invite, @store,
                                          settings(**@given))
        refute users.password?("alice")
    end

    private

    def confirmed_by
        call(:get, "/session")
        reply.dig("data", "confirm")
    end
end
