require "test_helper"
require "tmpdir"
require "digest"
require "zip_fixture"
require "http_fixture"

class LibzitiTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("libziti-test")
    @platform = Ziti::Libziti.platform
    @library = "libziti content".b
    @archive = ZipFixture.build({"include/ziti.h" => "header", "lib/#{library_name}" => @library})
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_path_error_names_both_fixes
    with_env("ZITI_LIBRARY" => File.join(@root, "missing.dylib")) do
      error = assert_raises(Ziti::Error) { Ziti::Libziti.path }
      assert_includes error.message, "ZITI_LIBRARY"
      assert_includes error.message, "Ziti::Libziti.fetch!"
      assert_includes error.message, File.join(@root, "missing.dylib")
    end
  end

  def test_path_prefers_ziti_library
    file = File.join(@root, "custom.so")
    File.write(file, "x")
    with_env("ZITI_LIBRARY" => file) { assert_equal file, Ziti::Libziti.path }
  end

  def test_fetch_downloads_verifies_and_extracts
    serving("/asset.zip" => [200, {}, @archive]) do
      target = Ziti::Libziti.fetch!(url: url("/asset.zip"), sha256: Digest::SHA256.hexdigest(@archive), root: @root)

      assert_equal Ziti::Libziti.vendored_path(root: @root), target
      assert_equal @library, File.binread(target)
      assert File.executable?(target)
    end
  end

  def test_fetch_follows_redirects
    serving("/old" => [302, {"location" => "/asset.zip"}, ""], "/asset.zip" => [200, {}, @archive]) do
      target = Ziti::Libziti.fetch!(url: url("/old"), sha256: Digest::SHA256.hexdigest(@archive), root: @root)

      assert_equal @library, File.binread(target)
    end
  end

  def test_fetch_reads_stored_entries
    archive = ZipFixture.build({"lib/#{library_name}" => @library}, deflate: false)
    serving("/asset.zip" => [200, {}, archive]) do
      target = Ziti::Libziti.fetch!(url: url("/asset.zip"), sha256: Digest::SHA256.hexdigest(archive), root: @root)

      assert_equal @library, File.binread(target)
    end
  end

  def test_fetch_refuses_a_wrong_checksum_and_installs_nothing
    serving("/asset.zip" => [200, {}, @archive]) do
      error = assert_raises(Ziti::Error) { Ziti::Libziti.fetch!(url: url("/asset.zip"), sha256: "0" * 64, root: @root) }

      assert_includes error.message, "sha256"
      refute File.exist?(Ziti::Libziti.vendored_path(root: @root))
    end
  end

  def test_fetch_reports_http_errors
    serving({}) do
      error = assert_raises(Ziti::Error) { Ziti::Libziti.fetch!(url: url("/gone.zip"), sha256: "0" * 64, root: @root) }

      assert_includes error.message, "404"
    end
  end

  def test_fetch_reports_a_library_missing_from_the_archive
    archive = ZipFixture.build({"include/ziti.h" => "header"})
    serving("/asset.zip" => [200, {}, archive]) do
      error = assert_raises(Ziti::Error) do
        Ziti::Libziti.fetch!(url: url("/asset.zip"), sha256: Digest::SHA256.hexdigest(archive), root: @root)
      end

      assert_includes error.message, "lib/#{library_name}"
    end
  end

  def test_fetch_keeps_an_existing_library
    target = Ziti::Libziti.vendored_path(root: @root)
    FileUtils.mkdir_p(File.dirname(target))
    File.write(target, "already here")

    assert_equal target, Ziti::Libziti.fetch!(url: "http://127.0.0.1:1/unreachable.zip", root: @root)
    assert_equal "already here", File.read(target)
  end

  def test_every_platform_has_a_pinned_checksum
    assert_equal %w[Darwin-arm64 Darwin-x86_64 Linux-arm64 Linux-x86_64], Ziti::Libziti::PLATFORMS.keys.sort
    assert Ziti::Libziti::PLATFORMS.values.all? { it.match?(/\A\h{64}\z/) }
  end

  private

  def library_name = @platform.start_with?("Darwin") ? "libziti.dylib" : "libziti.so"

  def serving(routes)
    @http = HttpFixture.new(routes)
    yield
  ensure
    @http&.close
  end

  def url(path) = @http.url(path)

  def with_env(vars)
    saved = vars.keys.to_h { [it, ENV[it]] }
    vars.each { |k, v| ENV[k] = v }
    yield
  ensure
    saved.each { |k, v| ENV[k] = v }
  end
end
