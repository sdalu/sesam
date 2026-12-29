# frozen_string_literal: true

require "web_support"

# Bytes that are no UTF-8, in a String a server or a middleware tags
# as UTF-8 (Puma's are binary): a header, a cookie or a path holding
# them is read as bytes, and names no one and no route.
class UnreadableBytesTest < Minitest::Test
    include WebSupport

    BAD = "\xFF"

    def test_a_bearer_header_names_no_one
        ["#{BAD}#{ALICE}", "Bearer #{ALICE}#{BAD}"].each do |text|
            assert_nil named("HTTP_AUTHORIZATION" => text), text.inspect
        end
        assert_equal "alice", named("HTTP_AUTHORIZATION" => "Bearer #{ALICE}")
    end

    def test_a_cookie_beside_a_ceremony_s_hides_nothing
        session = settings.session
        name = session.ceremony_name("sign_in")
        kept = ["x=#{BAD}; #{name}=abc", "x=#{BAD}"].map do |cookies|
            session.ceremony_in({ "HTTP_COOKIE" => cookies }, "sign_in")
        end
        assert_equal ["abc", ""], kept
    end

    def test_a_path_is_no_route
        ["/passkeys/#{BAD}", "/#{BAD}"].each do |path|
            assert_nil Sesam::Web::TABLE.match("DELETE", path), path.inspect
        end
    end

    private

    def named(env) = Sesam::Credential.new(settings).name_for(env)
end
