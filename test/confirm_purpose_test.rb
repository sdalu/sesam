# frozen_string_literal: true

require "web_support"

# An application's own change confirmed by sesam_confirm! with a
# `purpose` runs as sesam's own changes do: sesam_confirm_by is told the
# purpose, and in the block form sesam_changed sees it, the user's
# recovery links are withdrawn with the change, and sesam_notify is told
# it once the change is kept; a proof refused or a change rolled back
# tells and withdraws nothing. Without one, the application's change is
# told nothing and withdraws nothing. A purpose of sesam's own is refused
# to the application (ArgumentError): its change never passes as one of
# sesam's.
class ConfirmPurposeTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
        @link = users.invite("alice", recovery: true)
    end

    def test_confirm_by_is_told_the_purpose
        assert_equal 200, confirmed(:email_changed)
        assert_includes @told, %i[confirm_by email_changed],
                        "sesam_confirm_by not told the purpose"
    end

    def test_the_change_s_purpose_is_handed_to_sesam_changed
        assert_equal 200, changed(:email_changed)
        assert_includes @told, %i[purpose email_changed],
                        "sesam_changed does not see the purpose"
    end

    def test_a_change_with_a_purpose_is_told_once
        assert_equal 200, changed(:email_changed)
        assert_equal 1, notices(:email_changed).size,
                     "the purpose told other than once"
    end

    def test_a_change_with_a_purpose_withdraws_the_recovery_links
        assert_equal 200, changed(:email_changed)
        assert_nil users.invitation(@link), "the recovery link still opens"
    end

    def test_a_refused_proof_tells_and_withdraws_nothing
        assert_equal 403, changed(:email_changed, current: "wrong")
        assert_empty notices(:email_changed), "a refused change was told"
        refute_nil users.invitation(@link), "a refused change withdrew it"
    end

    def test_a_rollback_tells_and_withdraws_nothing
        assert_equal 409, changed(:email_changed, rollback: true)
        assert_empty notices(:email_changed), "a rolled back change was told"
        refute_nil users.invitation(@link), "a rolled back change withdrew it"
    end

    def test_without_a_purpose_nothing_is_told_or_withdrawn
        assert_equal 200, changed(nil)
        assert_includes @told, [:confirm_by, nil]
        assert_includes @told, [:purpose, nil]
        refute(@told.any? { it.first == :notify }, "a change was told")
        refute_nil users.invitation(@link), "the recovery link withdrawn"
    end

    # No block, no change: sesam_confirm_by alone is told.
    def test_a_confirmation_with_a_purpose_tells_no_notice
        assert_equal 200, confirmed(:email_changed)
        assert_empty notices(:email_changed), "a confirmation was told"
        refute_nil users.invitation(@link), "a confirmation withdrew it"
    end

    def test_a_purpose_of_sesam_s_is_refused
        %i[password_set passkey_added passkey_removed totp_added
           totp_removed sessions_ended link_spent].each do |own|
            assert_refused(/sesam's own/) { changed(own) }
            assert_refused(/sesam's own/) { confirmed(own) }
        end
        refute_nil users.invitation(@link), "a refused purpose withdrew it"
    end

    def test_a_purpose_that_is_no_symbol_is_refused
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

    # sesam_confirm_by and sesam_changed writing down the purpose they
    # were told.
    def telling(built, told)
        built.define_method(:sesam_confirm_by) do |name, usable, purpose|
            told << [:confirm_by, purpose]
            super(name, usable, purpose)
        end
        built.define_method(:sesam_changed) do |change, _|
            told << [:purpose, change.purpose]
        end
    end

    # POST /own/change: the caller confirmed for the purpose the test
    # asked (`asked`), with a change, rolled back where the body says.
    def change_route(built, asked)
        built.post("/own/change") do
            body = sesam_body
            sesam_confirm!(body, purpose: asked.last) do |_, store|
                store.rollback! if body["rollback"]
            end
            sesam_answer({})
        end
    end

    # POST /own/confirm: the caller confirmed for the purpose the test
    # asked, with no change.
    def confirm_route(built, asked)
        built.post("/own/confirm") do
            sesam_answer({ name: sesam_confirm!(sesam_body,
                                                purpose: asked.last) })
        end
    end

    def changed(purpose, current: PASSWORD, rollback: false)
        asked(purpose)
        call(:post, "/own/change", { current:, rollback: })
    end

    def confirmed(purpose)
        asked(purpose)
        call(:post, "/own/confirm", { current: PASSWORD })
    end

    # The purpose the next call's route confirms for.
    def asked(purpose)
        app
        @asked << purpose
    end

    def assert_refused(said, &)
        refused = assert_raises(ArgumentError, &)
        assert_match said, refused.message, "refused for another reason"
    end

    def notices(kind) = @told.select { it == [:notify, "alice", kind] }
end
