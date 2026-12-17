require "digest"
require "fileutils"
require "net/http"
require "rbconfig"
require "uri"
require "zlib"

module Ziti
  # Finds, and on request downloads, the prebuilt libziti from the ziti-sdk-c releases.
  module Libziti
    VERSION = "1.24.0"

    # sha256 of each release asset ("ziti-sdk-<platform>.zip")
    PLATFORMS = {
      "Darwin-arm64" => "a380cd58cbe74da854ce9a1d8f9e87cbcca97913bfc002d9bd6ebdf28f908fbd",
      "Darwin-x86_64" => "af05fbd6321df95cf91b995ec84c2eecf3ef3b284b1623bc97e75d2e4691e6ab",
      "Linux-arm64" => "a1967b39f6afdda7893f558c9ecd33db44454b64fd025c94558d03d062858d51",
      "Linux-x86_64" => "f8e9e8f803bbf80d1f98fdfc7d4c12caeb3ff70dd9178ef130ad5fc9eeec97a5"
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
      def fetch!(platform: self.platform, url: asset_url(platform), sha256: PLATFORMS.fetch(platform), root: ROOT)
        target = vendored_path(platform:, root:)
        return target if File.file?(target)

        archive = download(url)
        actual = Digest::SHA256.hexdigest(archive)
        raise Error, "sha256 mismatch for #{url}: expected #{sha256}, got #{actual}" unless actual == sha256

        FileUtils.mkdir_p(File.dirname(target))
        partial = "#{target}.#{Process.pid}.part"
        File.binwrite(partial, Zip.read(archive, "lib/#{library_name(platform)}"))
        File.chmod(0o755, partial)
        File.rename(partial, target)
        target
      end

      def platform
        os = RbConfig::CONFIG["host_os"][/darwin|linux/]&.capitalize
        cpu = RbConfig::CONFIG["host_cpu"].sub("aarch64", "arm64").sub("amd64", "x86_64")
        "#{os}-#{cpu}".tap do |name|
          raise Error, "no prebuilt libziti for #{RbConfig::CONFIG["host"]}" unless PLATFORMS.key?(name)
        end
      end

      def asset_url(platform)
        "https://github.com/openziti/ziti-sdk-c/releases/download/#{VERSION}/ziti-sdk-#{platform}.zip"
      end

      private

      def library_name(platform) = platform.start_with?("Darwin") ? "libziti.dylib" : "libziti.so"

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

    # Reads one file out of a zip archive with the standard library only: slim
    # Docker images have no `unzip`, and a gem install must not need one.
    module Zip
      END_OF_CENTRAL_DIRECTORY = "PK\x05\x06".b
      CENTRAL_ENTRY = "PK\x01\x02".b
      STORED = 0
      DEFLATED = 8

      def self.read(archive, name)
        eocd = archive.rindex(END_OF_CENTRAL_DIRECTORY) or raise Error, "not a zip archive"
        count, directory_offset = archive.unpack("@#{eocd + 10}v@#{eocd + 16}V")
        entry_at = directory_offset
        count.times do
          raise Error, "corrupt zip directory" unless archive.byteslice(entry_at, 4) == CENTRAL_ENTRY

          method, crc, compressed_size, name_length, extra_length, comment_length, local_offset =
            archive.unpack("@#{entry_at + 10}v@#{entry_at + 16}V@#{entry_at + 20}V@#{entry_at + 28}v3@#{entry_at + 42}V")
          entry_name = archive.byteslice(entry_at + 46, name_length)
          return extract(archive, local_offset, method, compressed_size, crc, name) if entry_name == name

          entry_at += 46 + name_length + extra_length + comment_length
        end
        raise Error, "#{name} is not in the archive"
      end

      def self.extract(archive, local_offset, method, compressed_size, crc, name)
        name_length, extra_length = archive.unpack("@#{local_offset + 26}v2")
        data = archive.byteslice(local_offset + 30 + name_length + extra_length, compressed_size)
        content =
          case method
          when STORED then data
          when DEFLATED then Zlib::Inflate.new(-Zlib::MAX_WBITS).inflate(data)
          else raise Error, "#{name} uses unsupported zip compression #{method}"
          end
        raise Error, "#{name} is corrupt (crc mismatch)" unless Zlib.crc32(content) == crc

        content
      end
    end
  end
end
