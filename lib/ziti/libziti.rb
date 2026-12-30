require "digest"
require "fileutils"
require "net/http"
require "rbconfig"
require "uri"
require "zip"

module Ziti
  # Finds, and on request downloads, the prebuilt libziti from the ziti-sdk-c releases.
  module Libziti
    VERSION = "1.25.0"

    ASSET_SHA256 = {
      "Darwin-arm64" => "cb303726727c31982174c3f095323f84d3df9d88e9d5a75c361a3177e002be9e",
      "Darwin-x86_64" => "99ac00bb6309a1bdda22e1a8e86fb023846856aea5a088d7a35ac19e6d7cf436",
      "Linux-arm64" => "49f38c95143f12d7425bb76238d5d21b52e01ea05867fa37eaf9c14fd0596d57",
      "Linux-x86_64" => "0fab8f095aa4d714790ca6cee00c367e16777df99f24d91472ce756efc7e7776"
    }.freeze

    ROOT = File.expand_path("../..", __dir__)
    MAX_REDIRECTS = 5

    class << self
      def path
        file = ENV["ZITI_LIBRARY"] || vendored_path
        return file if File.file?(file)

        raise Error, "libziti #{VERSION} not found at #{file}. " \
                     "Run `ruby -rziti -e 'Ziti::Libziti.fetch!'` to download it, " \
                     "or set ZITI_LIBRARY to the path of a libziti file."
      end

      def vendored_path(platform: self.platform, root: ROOT)
        File.join(root, "vendor", "libziti", VERSION, library_name(platform))
      end

      # Downloads the pinned release asset and stores its libziti under vendor/. Safe to rerun.
      def fetch!(platform: self.platform, url: asset_url(platform), sha256: ASSET_SHA256.fetch(platform), root: ROOT)
        target = vendored_path(platform:, root:)
        return target if File.file?(target)

        archive = download(url)
        actual = Digest::SHA256.hexdigest(archive)
        raise Error, "sha256 mismatch for #{url}: expected #{sha256}, got #{actual}" unless actual == sha256

        FileUtils.mkdir_p(File.dirname(target))
        partial = "#{target}.#{Process.pid}.part"
        File.binwrite(partial, read_entry(archive, "lib/#{library_name(platform)}"))
        File.chmod(0o755, partial)
        File.rename(partial, target)
        target
      end

      def platform
        os = RbConfig::CONFIG["host_os"][/darwin|linux/]&.capitalize
        cpu = RbConfig::CONFIG["host_cpu"].sub("aarch64", "arm64").sub("amd64", "x86_64")
        "#{os}-#{cpu}".tap do |name|
          raise Error, "no prebuilt libziti for #{RbConfig::CONFIG["host"]}" unless ASSET_SHA256.key?(name)
        end
      end

      def asset_url(platform)
        "https://github.com/openziti/ziti-sdk-c/releases/download/#{VERSION}/ziti-sdk-#{platform}.zip"
      end

      private

      def library_name(platform) = platform.start_with?("Darwin") ? "libziti.dylib" : "libziti.so"

      def read_entry(archive, name)
        entry = Zip::File.open_buffer(archive).find_entry(name) or raise Error, "#{name} is not in the archive"
        entry.get_input_stream.read
      end

      def download(url, redirects_left = MAX_REDIRECTS)
        uri = URI(url)
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") { it.get(uri.request_uri) }
        case response
        when Net::HTTPSuccess then response.body.b
        when Net::HTTPRedirection
          raise Error, "too many redirects fetching #{url}" if redirects_left.zero?

          download(URI.join(url, response["location"]).to_s, redirects_left - 1)
        else
          raise Error, "downloading #{url} failed: HTTP #{response.code}"
        end
      end
    end
  end
end
