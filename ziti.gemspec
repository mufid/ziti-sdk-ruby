require_relative "lib/ziti/version"

Gem::Specification.new do |spec|
  spec.name = "ziti"
  spec.version = Ziti::VERSION
  spec.authors = ["Mufid"]
  spec.summary = "Serve a Rack or Rails app on an OpenZiti service through Puma"
  spec.description = "Binds a Puma listener to an OpenZiti service by calling the prebuilt " \
                     "libziti (ziti-sdk-c) over FFI, so the app needs no open TCP port."
  spec.license = "Apache-2.0"
  spec.required_ruby_version = ">= 4.0"

  spec.files = Dir["lib/**/*.rb", "ext/**/*", "LICENSE", "README.md"]
  spec.extensions = ["ext/libziti/Rakefile"]

  spec.add_dependency "ffi", "~> 1.17"
  spec.add_dependency "rubyzip", "~> 3.7"
  # The extension Rakefile needs it at install time.
  spec.add_dependency "rake"
end
