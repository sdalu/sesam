# frozen_string_literal: true

require "web_support"

# A Sinatra setting named for sesam (`set :sesam`, `set
# :sesam_replies`) is read by no sesam: bind takes the Settings and
# the renderer as its arguments (settings:, replies:), and refuses a
# class holding such a setting, by a BindError naming it and what
# takes its place, as it refuses a sesam_* method of the class's.
class SinatraBindSettingsTest < Minitest::Test
    include WebSupport

    def test_a_sesam_setting_is_refused
        built = bare
        built.set :sesam, settings
        assert_refused(/set :sesam.*bind's settings:/) { bind(built) }
    end

    def test_a_sesam_replies_setting_is_refused
        built = bare
        built.set :sesam_replies, Sesam::Web::Replies.new
        assert_refused(/set :sesam_replies.*bind's replies:/) { bind(built) }
    end

    # Inherited from a parent class, it is the class's setting too.
    def test_a_parent_s_setting_is_refused
        parent = Class.new(Sinatra::Base) { set :sesam_replies, nil }
        built = Class.new(parent) { register Sesam::Web::SinatraExtension }
        assert_refused(/set :sesam_replies/) { bind(built) }
    end

    private

    def bind(klass) = Sesam::Web::SinatraExtension.bind(klass, settings:)

    def bare
        Class.new(Sinatra::Base) { register Sesam::Web::SinatraExtension }
    end

    def assert_refused(said, &)
        failed = assert_raises(Sesam::Web::BindError, &)
        assert_match(said, failed.message, "refused for another reason")
    end
end
