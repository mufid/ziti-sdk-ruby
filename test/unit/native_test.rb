require "test_helper"
require "open3"
require "rbconfig"

class NativeTest < Minitest::Test
  def test_negative_code_becomes_a_ziti_error_with_the_library_text
    error = assert_raises(Ziti::Error) { Ziti::Native.raise_error(-18, "cannot bind") }

    assert_equal "cannot bind: service not available", error.message
    assert_equal(-18, error.code)
  end

  def test_positive_code_becomes_an_errno
    error = assert_raises(Errno::EACCES) { Ziti::Native.raise_error(Errno::EACCES::Errno, "cannot listen") }

    assert_includes error.message, "cannot listen"
  end

  def test_missing_identity_file_is_named_in_the_error
    error = assert_raises(Ziti::Error) { Ziti::Native.context("/no/such/identity.json") }

    assert_includes error.message, "/no/such/identity.json"
  end

  def test_inline_identity_json_is_not_echoed_in_errors
    error = assert_raises(Ziti::Error) { Ziti::Native.context('{"id": {"key": "secret-key"}}') }

    refute_includes error.message, "secret-key"
  end

  def test_loads_the_pinned_library
    assert_equal Ziti::Libziti::VERSION, Ziti::Native.version
  end

  def test_requiring_ziti_does_not_load_libziti
    output, status = ruby_with_missing_library(<<~RUBY)
      require "ziti"
      puts $LOADED_FEATURES.grep(/ffi|ziti\\/native/).empty?
      begin
        Ziti::Native
      rescue Ziti::Error => e
        puts e.message
      end
    RUBY

    assert status.success?, output
    assert_match(/\Atrue\n.*ZITI_LIBRARY/m, output)
  end

  private

  def ruby_with_missing_library(code)
    Open3.capture2e({"ZITI_LIBRARY" => "/no/such/libziti.so"}, RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), "-e", code)
  end
end
