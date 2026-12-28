# frozen_string_literal: true

require "open3"

require "web_support"

# What the application defines is its own: registering sesam adds the
# helper `sesam` alone, a helper of the application's of another name
# kept. The shared layer needs no framework: `require "sesam/web"`
# loads Rack alone, and Sinatra comes with sesam/web/sinatra_extension.
class ExtensionTest < Minitest::Test
    include WebSupport

    def test_an_application_s_own_answer_is_kept
        app = Class.new(Sinatra::Base) do
            helpers(Module.new { def answer(data) = "mine:#{data.to_json}" })
            register Sesam::Web::SinatraExtension
        end
        assert_equal "mine:1", app.new!.answer(1)
    end

    # Neither /secret nor its gate declares its own rendering, so
    # both must carry sesam's own Content-Type, not Sinatra's text/html
    # default for an untyped body.
    def test_default_replies_are_json
        assert_equal 200, call(:get, "/secret", peer: LAN)
        assert_match(%r{\Aapplication/json}, last_response.content_type)

        assert_equal 401, call(:get, "/secret")
        assert_equal "sign_in_required", reply["code"]
        assert_match(%r{\Aapplication/json}, last_response.content_type)
    end

    def test_without_sinatra_the_require_says_so
        hide = <<~RUBY
            module Kernel
                alias_method :was, :require
                def require(n) = n == "sinatra/base" ? raise(LoadError, n) : was(n)
            end
            require "sesam/web/sinatra_extension"
        RUBY
        _, err, = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", hide)
        assert_match(/needs the sinatra gem/, err)
    end

    def test_the_shared_layer_loads_no_sinatra
        script = 'require "sesam/web"; print defined?(::Sinatra).inspect'
        out, err, status = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", script)
        assert status.success?, err
        assert_equal "nil", out, "sesam/web loaded Sinatra"
    end
end
