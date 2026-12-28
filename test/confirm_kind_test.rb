# frozen_string_literal: true

require "web_support"

# An application's own change confirmed by sesam_confirm! with a
# `kind` runs as sesam's own changes do: sesam_confirm_by is told the
# kind, and in the block form sesam_changed sees it, the user's
# recovery links are withdrawn with the change, and sesam_notify is told
# it once the change is kept; a proof refused or a change rolled back
# tells and withdraws nothing. Without one, the application's change is
# told nothing and withdraws nothing. A kind of sesam's own is refused
# to the application (ArgumentError): its change never passes as one of
# sesam's.
class ConfirmKindTest < Minitest::Test
    include WebSupport

    # Recovery on, as where a recovery link is mailed: an application
    # bound without it withdraws them all (Sesam::Web.bind).
    def setup
        super
        @given = { recovery: {} }
        signed_in_as_alice
        @link = users.invite("alice", recovery: true)
    end

    def test_confirm_by_is_told_the_kind
        assert_equal 200, confirmed(:email_changed)
        assert_includes @told, %i[confirm_by email_changed],
                        "sesam_confirm_by not told the kind"
    end

    def test_the_change_s_kind_is_handed_to_sesam_changed
        assert_equal 200, changed(:email_changed)
        assert_includes @told, %i[kind email_changed],
                        "sesam_changed does not see the kind"
    end

    def test_a_change_with_a_kind_is_told_once
        assert_equal 200, changed(:email_changed)
        assert_equal 1, notices(:email_changed).size,
                     "the kind told other than once"
    end

    def test_a_change_with_a_kind_withdraws_the_recovery_links
        assert_equal 200, changed(:email_changed)
        assert_nil users.invitation(@link), "the recovery link still opens"
    end

    def test_a_refused_proof_tells_and_withdraws_nothing
        assert_refusal 403, "current_password_refused",
                       changed(:email_changed, current: "wrong")
        assert_empty notices(:email_changed), "a refused change was told"
        refute_nil users.invitation(@link), "a refused change withdrew it"
    end

    def test_a_rollback_tells_and_withdraws_nothing
        assert_refusal 409, "change_refused",
                       changed(:email_changed, rollback: true)
        assert_empty notices(:email_changed), "a rolled back change was told"
        refute_nil users.invitation(@link), "a rolled back change withdrew it"
    end

    def test_without_a_kind_nothing_is_told_or_withdrawn
        assert_equal 200, changed(nil)
        assert_includes @told, [:confirm_by, nil]
        assert_includes @told, [:kind, nil]
        refute(@told.any? { it.first == :notify }, "a change was told")
        refute_nil users.invitation(@link), "the recovery link withdrawn"
    end

    # No block, no change: sesam_confirm_by alone is told.
    def test_a_confirmation_with_a_kind_tells_no_notice
        assert_equal 200, confirmed(:email_changed)
        assert_empty notices(:email_changed), "a confirmation was told"
        refute_nil users.invitation(@link), "a confirmation withdrew it"
    end

    def test_a_kind_of_sesam_s_is_refused
        %i[password_set passkey_added passkey_removed totp_added
           totp_removed sessions_ended link_spent].each do |own|
            assert_refused(/sesam's own/) { changed(own) }
            assert_refused(/sesam's own/) { confirmed(own) }
        end
        refute_nil users.invitation(@link), "a refused kind withdrew it"
    end

    def test_a_kind_that_is_no_symbol_is_refused
        assert_refused(/a Symbol/) { changed("password_set") }
    end

    def app
        @app ||= super.tap do |built|
            @asked = []
            telling(built, @told)
            change_route(built, @asked)
            confirm_route(built, @asked)
        end
    end

    private

    # sesam_confirm_by and sesam_changed writing down the kind they
    # were told.
    def telling(built, told)
        built.define_method(:sesam_confirm_by) do |name, usable, kind|
            told << [:confirm_by, kind]
            super(name, usable, kind)
        end
        built.define_method(:sesam_changed) do |change, _|
            told << [:kind, change.kind]
        end
    end

    # POST /own/change: the caller confirmed for the kind the test
    # asked (`asked`), with a change, rolled back where the body says.
    def change_route(built, asked)
        built.post("/own/change") do
            body = sesam_body
            sesam_confirm!(body, kind: asked.last) do |_, store|
                store.rollback! if body["rollback"]
            end
            sesam_answer({})
        end
    end

    # POST /own/confirm: the caller confirmed for the kind the test
    # asked, with no change.
    def confirm_route(built, asked)
        built.post("/own/confirm") do
            sesam_answer({ name: sesam_confirm!(sesam_body,
                                                kind: asked.last) })
        end
    end

    def changed(kind, current: PASSWORD, rollback: false)
        asked(kind)
        call(:post, "/own/change", { current:, rollback: })
    end

    def confirmed(kind)
        asked(kind)
        call(:post, "/own/confirm", { current: PASSWORD })
    end

    # The kind the next call's route confirms for, once the app that
    # holds them (@asked) is built.
    def asked(kind) = app.then { @asked << kind }

    def assert_refused(said, &)
        refused = assert_raises(ArgumentError, &)
        assert_match said, refused.message, "refused for another reason"
    end

    def notices(kind) = @told.select { it == [:notify, "alice", kind] }
end
