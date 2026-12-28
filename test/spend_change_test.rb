# frozen_string_literal: true

require "web_support"

# sesam_spend! given `kind:` (a Symbol, the application's own, as
# sesam_confirm!'s kind is): the spend and its block run as a
# Change of that kind for the token's user, so that sesam_changed sees
# it, the user's recovery links are withdrawn with it, and
# sesam_notify is told once it is kept. A block refusing keeps none of
# it and tells nothing; a kind of sesam's own is refused.
class SpendChangeTest < Minitest::Test
    include WebSupport

    # Tokens#read running `once` (a lambda) after its first read that
    # opens, then never again: the moment between the spend's read of
    # the token and its change.
    module ReadThen
        class << self
            attr_accessor :once
        end

        def read(...)
            found = super
            ReadThen.once.tap { ReadThen.once = nil }&.call if found
            found
        end
    end
    Sesam::Tokens.prepend(ReadThen)

    # Recovery on, as where a recovery link is mailed: an application
    # bound without it withdraws them all (Sesam::Web.bind).
    def setup
        super
        @given = { recovery: {} }
        @link = users.invite("bruno", recovery: true)
    end

    def app
        @app ||= super.tap do |built|
            telling(built, @told)
            change_route(built)
        end
    end

    def test_sesam_changed_sees_the_spend_s_kind
        assert_equal 200, spent("fresh")
        assert_includes @told, [:changed, "bruno", :email_changed],
                        "sesam_changed does not see the spend"
    end

    def test_the_spend_withdraws_the_recovery_links
        assert_equal 200, spent("fresh")
        assert_nil users.invitation(@link), "the recovery link still opens"
    end

    def test_the_spend_is_told_once_kept
        assert_equal 200, spent("fresh")
        assert_equal 1, @told.count([:notify, "bruno", :email_changed]),
                     "the spend not told once"
    end

    def test_a_spend_refused_keeps_and_tells_nothing
        token = email_token("stale")
        assert_refusal 409, "change_conflict", spent_token(token)
        refute(@told.any? { it.first == :notify }, "a refused spend was told")
        refute_nil users.invitation(@link), "a refused spend withdrew it"
        assert_equal 200, call(:post, "/email/confirm", { token: }, peer: LAN),
                     "the token spent though its change was refused"
    end

    # The token's user removed after the token is read to name them and
    # before the spend: the token is closed, as it is without kind:.
    def test_a_user_removed_before_the_spend_closes_the_token
        token = email_token("fresh")
        ReadThen.once = -> { users.remove("bruno") }
        assert_equal 404, spent_token(token), "not answered as a closed token"
        assert_equal "token_closed", reply["code"]
    end

    def test_a_kind_of_sesam_s_is_refused
        refused = assert_raises(ArgumentError) do
            spent("fresh", kind: :password_set)
        end
        assert_match(/sesam's own/, refused.message,
                     "refused for another reason")
    end

    private

    # sesam_changed writing down whom and what it was handed.
    def telling(built, told)
        built.define_method(:sesam_changed) do |change, _|
            told << [:changed, change.name, change.kind]
        end
    end

    # POST /email/change: the token spent as a change of the body's
    # kind, refused by its block for a stale revision.
    def change_route(built)
        built.post("/email/change") do
            kind = sesam_body["kind"]&.to_sym
            found = sesam_spend!("email", sesam_body["token"],
                                 kind:) do |_, at|
                sesam_refuse(409, :change_conflict) if at.data == "stale"
            end
            sesam_answer({ email: found.data })
        end
    end

    def spent(data, kind: :email_changed)
        spent_token(email_token(data), kind:)
    end

    def spent_token(token, kind: :email_changed)
        call(:post, "/email/change", { token:, kind: }, peer: LAN)
    end

    def email_token(data)
        call(:post, "/email/ask/bruno?data=#{data}", {}, peer: LAN)
        reply.dig("data", "token")
    end
end
