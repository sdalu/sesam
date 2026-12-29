# frozen_string_literal: true

require "rack/builder"

require "web_support"

# docs/upgrading.md's application moved to this sesam, its config.ru and
# app.rb run as they are written, under a class name of its own (one of
# the examples' is the sample's): it boots, signs alice in, and answers
# her its route.
class UpgradingSampleTest < Minitest::Test
    include WebSupport

    GUIDE = File.read(File.expand_path("../docs/upgrading.md", __dir__))
    SAMPLES = GUIDE[/^## A Sinatra application, before and after\n.*?(?=^## )/m]
              .gsub("MinimalApp", "UpgradedApp")
              .scan(/^```ruby\n(.*?)^```/m).flatten.freeze

    # The two samples after the upgrade, by what each holds.
    CONFIG = SAMPLES.find { it.include?("SinatraExtension.bind(") }
    APP = SAMPLES.find { it.include?("register Sesam::Web::SinatraExtension") }

    def setup
        @dir = Dir.mktmpdir("sesam-upgrading")
        @secret = ENV.fetch("SESSION_SECRET", nil)
        ENV["SESSION_SECRET"] = SECRET
        File.write(File.join(@dir, "app.rb"), APP)
        File.write(File.join(@dir, "config.ru"), CONFIG)
        @store = Sesam::JsonStore.new(File.join(@dir, "users.json"))
        users.add("alice")
        users.password!("alice", PASSWORD)
    end

    def teardown
        ENV["SESSION_SECRET"] = @secret
        FileUtils.remove_entry(@dir)
        Object.send(:remove_const, :UpgradedApp) if defined?(UpgradedApp)
    end

    # The store's path is relative, as config.ru writes it.
    def app
        @app ||= Dir.chdir(@dir) { Rack::Builder.parse_file("config.ru") }
    end

    def test_the_sample_boots_and_answers_alice
        assert_equal 200, asked(:post, "/session/password",
                                { name: "alice", password: PASSWORD })
        assert_equal 200, asked(:get, "/secret")
        assert_equal "alice", reply.dig("data", "user")
    end

    private

    def asked(verb, path, body = nil)
        Dir.chdir(@dir) do
            send(verb, "https://#{HOST}#{path}", body && JSON.generate(body),
                 "CONTENT_TYPE" => "application/json")
        end
        last_response.status
    end
end
