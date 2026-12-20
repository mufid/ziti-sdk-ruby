require_relative "lib/ziti/version"

jvm = RUBY_PLATFORM.include?("java")

Gem::Specification.new do |spec|
  spec.name = "ziti"
  spec.version = Ziti::VERSION
  spec.authors = ["Mufid"]
  spec.summary = "Serve a Rack or Rails app on an OpenZiti service through Puma"
  spec.license = "Apache-2.0"
  spec.required_ruby_version = ">= 4.0"
  spec.homepage = "https://github.com/mufid/ziti-sdk-ruby"
  spec.metadata = {
    "source_code_uri" => spec.homepage,
    "bug_tracker_uri" => "#{spec.homepage}/issues",
    "rubygems_mfa_required" => "true"
  }

  cruby_only = Dir["lib/ziti/{libziti,native,server}.rb"]
  jvm_only = Dir["lib/ziti/jvm.rb", "lib/ziti/jvm/**/*.rb"]

  if jvm
    spec.platform = "java"
    spec.description = "Binds a Puma listener to an OpenZiti service through ziti-sdk-jvm, " \
                       "so the app needs no open TCP port."
    spec.files = Dir["lib/**/*.rb"] - cruby_only + Dir["lib/ziti/jars/**/*.jar"] + ["LICENSE", "README.md"]
    # The SDK POM leaks clikt (used only by its samples) at runtime scope, and clikt brings the Kotlin 1.3
    # stdlib-common. The SDK never loads either.
    spec.requirements << "jar org.openziti:ziti, 0.36.1, " \
                         "[com.github.ajalt:clikt, org.jetbrains.kotlin:kotlin-stdlib-common]"
  else
    spec.description = "Binds a Puma listener to an OpenZiti service by calling the prebuilt " \
                       "libziti (ziti-sdk-c) over FFI, so the app needs no open TCP port."
    spec.files = Dir["lib/**/*.rb"] - jvm_only + Dir["ext/**/*"] + ["LICENSE", "README.md"]
    spec.extensions = ["ext/libziti/Rakefile"]

    spec.add_dependency "ffi", "~> 1.17"
    spec.add_dependency "rubyzip", "~> 3.7"
    # The extension Rakefile needs it at install time.
    spec.add_dependency "rake"
  end
end
