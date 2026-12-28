# frozen_string_literal: true

require "web_support"

# What sesam_confirm_by and sesam_second_by are told the user can give
# is a frozen copy of sesam's own list, and what they return is
# narrowed to that list: a hook appending to what it is told ("fresh",
# a kind the user does not hold) widens nothing that is enforced.
class HookUsableCopiedTest < Minitest::Test
    include WebSupport

    # A password holder signed in is asked their password: "fresh"
    # appended by the hook does not confirm them with an empty body.
    def test_confirm_by_appending_fresh_does_not_widen
        signed_in_as_alice
        widening(:sesam_confirm_by, "fresh") { |_, usable, _| usable }
        assert_refusal 403, "confirmation_required",
                       call(:post, "/confirm", {})
    end

    # alice holds no passkey: one appended by the hook is not asked of
    # her, so no pending sign-in waits on a proof she cannot give.
    def test_second_by_appending_a_kind_does_not_widen
        @given = { second: %w[passkey] }
        widening(:sesam_second_by, "passkey") { |_, _, usable| usable }
        assert_refusal 403, "second_unavailable", signed_in_as_alice
    end

    private

    # `hook` defined on the application to append `kind` to the list
    # the block picks out of its arguments, and to return it widened.
    def widening(hook, kind, &picked)
        app.define_method(hook) do |*given|
            usable = picked.call(*given)
            begin
                usable << kind
            rescue FrozenError
                usable += [kind]
            end
            usable
        end
    end
end
