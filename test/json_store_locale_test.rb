# frozen_string_literal: true

require "open3"

require "json_store_support"

# JsonStore's document is UTF-8 whatever the locale of the process
# reading or writing it: a label reads back as the text given, and the
# file holds its bytes as they were, however often it is rewritten.
# Each in a process of its own, a locale being the whole process's.
class JsonStoreLocaleTest < Minitest::Test
    include JsonStoreSupport

    # Its bytes: "Telephone" with its two accents, and a euro sign.
    LABEL = "54c3a96cc3a970686f6e6520e282ac"

    # A label written, the document rewritten twice, then read back:
    # its bytes, in hexadecimal.
    REWRITTEN = <<~RUBY
        require "sesam"
        users = Sesam::Users.new(Sesam::JsonStore.new(ARGV.fetch(0)))
        users.add("alice")
        given = [ARGV.fetch(1)].pack("H*").force_encoding("UTF-8")
        users.key("alice", label: given)
        2.times { users.key("alice") }
        label = users.keys_of("alice").first.label
        print label.encoding, " ", label.unpack1("H*")
    RUBY

    def test_an_ascii_locale_reads_and_keeps_the_label
        assert_kept({ "LC_ALL" => "C" })
    end

    def test_a_latin_1_locale_does_not_grow_it
        assert_kept({}, "-E", "ISO-8859-1")
    end

    def test_an_internal_encoding_changes_nothing
        assert_kept({}, "-E", "ISO-8859-1:UTF-8")
        assert_kept({}, "-E", "UTF-8:ISO-8859-1")
    end

    private

    def assert_kept(env, *flags)
        FileUtils.rm_f(@path)
        out, err, = Open3.capture3(env, RbConfig.ruby, *flags, "-Ilib",
                                   "-e", REWRITTEN, @path, LABEL)
        assert_equal "UTF-8 #{LABEL}", out, err
        assert_includes File.binread(@path), [LABEL].pack("H*"),
                        "the file's bytes"
    end
end
