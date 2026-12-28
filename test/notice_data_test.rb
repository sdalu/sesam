# frozen_string_literal: true

require "web_support"

# What a notice carries besides its name and kind: the data the change
# told (sesam.tell, inside sesam.confirm!'s block or sesam.spend!'s
# given kind:), as the change left it, handed to notify after
# the commit as keywords. Several calls merge, a later key winning;
# Symbol keys and plain values only, kept as a frozen copy; outside a
# change with a kind it raises. sesam's own kinds tell none, so a
# hook taking two parameters keeps working for them.
class NoticeDataTest < Minitest::Test
    include WebSupport

    def setup
        super
        signed_in_as_alice
    end

    def app
        @app ||= super.tap do |built|
            told = @told
            built.test_hooks.define_method(:notify) do |_, name, kind, **data|
                told << [:notify, name, kind, data]
            end
            telling_route(built)
            object_route(built)
            string_key_route(built)
            kindless_route(built)
        end
    end

    def test_the_data_told_reaches_the_notice
        assert_equal 200, telling({ "said" => "first" })
        assert_includes @told, [:notify, "alice", :noted,
                                { said: "later", count: 2, none: nil }],
                        "the notice not told the data as the change left it"
    end

    def test_the_data_is_kept_as_told
        assert_equal 200, telling({ "said" => "first", "mutate" => true })
        data = @told.find { it[2] == :noted }.last
        assert_equal "later", data[:said], "the data changed after it was told"
        assert_predicate data[:said], :frozen?, "the data kept not frozen"
    end

    # TypeError, raised as itself on every store.
    def test_a_value_not_plain_is_refused
        error = assert_raises(TypeError) do
            call(:post, "/own/tell-object", { current: PASSWORD })
        end
        assert_match(/tell/, error.message, "refused for another reason")
    end

    # A hook declaring its keywords is never handed a String key.
    def test_a_key_not_a_symbol_is_refused
        error = assert_raises(TypeError) do
            call(:post, "/own/tell-string-key", { current: PASSWORD })
        end
        assert_match(/tell: "said"/, error.message,
                     "refused for another reason")
    end

    def test_telling_outside_a_change_raises
        app.get("/tell-outside") { sesam.tell(said: "nowhere") }
        error = assert_raises(Sesam::Error) { call(:get, "/tell-outside") }
        assert_match(/confirm!/, error.message,
                     "the error does not say where it may be called")
    end

    # A change with no kind tells no notice: there is nothing to
    # carry what its block would tell.
    def test_telling_in_a_change_without_a_kind_raises
        error = assert_raises(Sesam::Error) do
            call(:post, "/own/tell-none", { current: PASSWORD })
        end
        assert_match(/kind:/, error.message,
                     "the error does not say a kind is needed")
    end

    private

    # POST /own/tell: a change of the application's own kind
    # (:noted) whose block tells data twice, the later call winning.
    def telling_route(built)
        built.post("/own/tell") do
            body = sesam.body
            sesam.confirm!(body.slice("current"), kind: :noted) do
                said = +"later"
                sesam.tell(said: body["said"], count: 1)
                sesam.tell(said:, count: 2, none: nil)
                said << " changed" if body["mutate"]
            end
            sesam.answer({})
        end
    end

    # POST /own/tell-object: a change whose block tells an Object.
    def object_route(built)
        built.post("/own/tell-object") do
            sesam.confirm!(sesam.body, kind: :noted) do
                sesam.tell(plain: Object.new)
            end
        end
    end

    # POST /own/tell-string-key: a change whose block tells a String key.
    def string_key_route(built)
        built.post("/own/tell-string-key") do
            sesam.confirm!(sesam.body, kind: :noted) do
                sesam.tell(**{ "said" => "keyed" })
            end
        end
    end

    # POST /own/tell-none: a change with no kind whose block tells.
    def kindless_route(built)
        built.post("/own/tell-none") do
            sesam.confirm!(sesam.body) { sesam.tell(said: "nowhere") }
        end
    end

    def telling(extra)
        call(:post, "/own/tell", { "current" => PASSWORD }.merge(extra))
    end
end
