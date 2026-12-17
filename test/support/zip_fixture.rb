require "zlib"

# Builds a zip archive in memory, to test the zip reader of Ziti::Libziti.
module ZipFixture
  def self.build(files, deflate: true)
    local = +"".b
    directory = +"".b
    files.each do |name, content|
      method = deflate ? 8 : 0
      stored = deflate ? Zlib::Deflate.new(Zlib::DEFAULT_COMPRESSION, -Zlib::MAX_WBITS).deflate(content, Zlib::FINISH) : content
      crc = Zlib.crc32(content)
      offset = local.bytesize
      local << ["PK\x03\x04", 20, 0, method, 0, 0, crc, stored.bytesize, content.bytesize, name.bytesize, 0].pack("a4v5V3v2")
      local << name.b << stored
      directory << ["PK\x01\x02", 20, 20, 0, method, 0, 0, crc, stored.bytesize, content.bytesize, name.bytesize, 0, 0, 0, 0, 0, offset].pack("a4v6V3v5V2")
      directory << name.b
    end
    local + directory + ["PK\x05\x06", 0, 0, files.size, files.size, directory.bytesize, local.bytesize, 0].pack("a4v4V2v")
  end
end
