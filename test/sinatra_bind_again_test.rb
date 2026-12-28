# frozen_string_literal: true

require "web_support"

# Bound again with arguments bind does not take (a keyword it does not
# know, no settings:), an application serves no longer under the
# Endpoint it held before: the ArgumentError comes once that Endpoint
# is taken away, as a BindError does.
class SinatraBindAgainTest < Minitest::Test
    include WebSupport

    def test_an_unknown_keyword_leaves_no_endpoint
        bound = WebSupport.bind(app)
        assert_raises(ArgumentError) do
            Sesam::Web::SinatraExtension.bind(bound, settings:, other: 1)
        end
        assert_unbound bound
    end

    def test_no_settings_leaves_no_endpoint
        bound = WebSupport.bind(app)
        assert_raises(ArgumentError) do
            Sesam::Web::SinatraExtension.bind(bound)
        end
        assert_unbound bound
    end

    private

    def assert_unbound(klass)
        assert_raises(Sesam::Web::BindError) do
            Sesam::Web::SinatraExtension.endpoint(klass)
        end
    end
end
