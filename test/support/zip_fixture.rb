require "zip"

module ZipFixture
  def self.build(files, deflate: true)
    method = deflate ? Zip::Entry::DEFLATED : Zip::Entry::STORED
    Zip::OutputStream.write_buffer do |zip|
      files.each do |name, content|
        zip.put_next_entry(name, "", Zip::ExtraField.new, method)
        zip.write(content)
      end
    end.string
  end
end
