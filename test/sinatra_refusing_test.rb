# frozen_string_literal: true

require "web_support"

# A Refused is no Sinatra error: SinatraExtension answers it as
# sesam's refusal before Sinatra's own handling of an exception, which
# would raise it again (raise_errors) or show its exception page
# (show_exceptions, development's default), and no error block of the
# application's runs over it. The override is read against this
# Sinatra's handle_exception!, which the first test pins: moving
# Sinatra means reading it again.
class SinatraRefusingTest < Minitest::Test
    include WebSupport

    def test_the_override_is_read_against_this_sinatra
        assert_equal "4.2.2", Sinatra::VERSION,
                     "Sinatra moved: read handle_exception! again"
        method = Sinatra::Base.instance_method(:handle_exception!)
        assert_includes Sinatra::Base.private_instance_methods,
                        :handle_exception!
        assert_equal [%i[req boom]], method.parameters
    end

    # Development's settings: every exception shown as its page,
    # raised again too. The refusal is the route's own (a LAN peer is
    # no user), past the gate in front of the application.
    def test_a_refusal_is_sesam_s_where_exceptions_are_shown
        app.set :show_exceptions, true
        app.set :raise_errors, true
        assert_refusal 403, "user_required", mine
        assert_match(%r{\Aapplication/json}, last_response.content_type)
    end

    def test_no_error_block_of_the_application_s_runs_over_it
        app.error(403) { "the application's own 403" }
        assert_refusal 403, "user_required", mine
    end

    # Any other exception is Sinatra's to handle, as before.
    def test_another_exception_is_left_to_sinatra
        app.get("/broken") { raise IOError, "broken" }
        assert_raises(IOError) { call(:get, "/broken", peer: LAN) }
    end

    private

    # A route of the application's refusing a LAN peer, who is no
    # user (sesam.user!).
    def mine
        app.get("/mine") { sesam.answer({ user: sesam.user! }) }
        call(:get, "/mine", peer: LAN)
    end
end
