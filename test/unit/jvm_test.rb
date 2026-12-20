require "test_helper"
require "open3"
require "rbconfig"

class JvmTest < Minitest::Test
  def test_a_missing_identity_file_is_named_in_the_error
    error = assert_raises(Ziti::Error) { Ziti::Jvm.context("/no/such/identity.json") }

    assert_includes error.message, "/no/such/identity.json"
  end

  def test_inline_identity_json_is_not_echoed_in_errors
    json = '{"ztAPI":"x","id":"secret-key"}'
    sdk_error = assert_raises(Java::JavaLang::Exception) { Ziti::Jvm::Identity.load(json) }
    assert_includes sdk_error.message, "secret-key", "the SDK no longer quotes the value, so this test proves nothing"

    error = assert_raises(Ziti::Error) { Ziti::Jvm.context(json) }

    refute_includes error.message, "secret-key"
  end

  def test_loads_the_sdk_from_the_vendored_jars
    assert_equal "org.openziti.Ziti", Ziti::Jvm::Sdk.java_class.name
  end

  def test_requiring_ziti_loads_no_jar_until_the_app_binds
    output, status = Open3.capture2e(RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), "-e", <<~RUBY)
      require "ziti"
      puts $LOADED_FEATURES.grep(/\\.jar\\z/).empty?
      Ziti::Jvm
      puts $LOADED_FEATURES.grep(/\\.jar\\z/).any?
    RUBY

    assert status.success?, output
    assert_match(/\Atrue\ntrue\n/, output)
  end
end
