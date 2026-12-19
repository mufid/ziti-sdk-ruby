require "rake/testtask"

jruby = RUBY_ENGINE == "jruby"

# libziti and its FFI bindings exist only on CRuby, where Puma also has cluster mode.
cruby_only_tests = %w[
  test/unit/libziti_test.rb
  test/unit/native_test.rb
  test/integration/libziti_accept_test.rb
]
jruby_only_tests = %w[test/unit/jvm_test.rb]

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.test_files = FileList["test/{unit,integration}/**/*_test.rb"].exclude(*(jruby ? cruby_only_tests : jruby_only_tests))
end

if jruby
  desc "Vendor the jars of the ziti-sdk-jvm dependency tree into lib/ziti/jars and write ziti-jars.lock"
  task :jars do
    require "bundler"
    require "tmpdir"

    # lock_jars also collects the jar requirements of every gem in the bundle (nokogiri, rbs). Hide the
    # Gemfile from it, and it takes the requirement of ziti.gemspec only.
    # A file named Jars.lock in the working directory is loaded by every require_jar call of every gem (jruby-openssl
    # among them), and fails on a machine that has not downloaded those jars. So the lock gets another name.
    env = {"BUNDLE_GEMFILE" => File.join(Dir.tmpdir, "no-gemfile"), "JARS_LOCK" => "ziti-jars.lock"}
    Bundler.with_unbundled_env { sh env, "lock_jars", "--force", "--vendor-dir", "lib/ziti/jars" }
  end

  task test: :jars
else
  desc "Download libziti into vendor/"
  task :libziti do
    $LOAD_PATH.unshift File.expand_path("lib", __dir__)
    require "ziti"
    puts Ziti::Libziti.fetch!
  end

  task test: :libziti
end

task default: :test

desc "Build the gem, install it into a temp dir and load libziti (CRuby) or ziti-sdk-jvm (JRuby) from there"
task :gem_check do
  require "bundler"
  require "rbconfig"
  require "tmpdir"

  check = if jruby
    <<~RUBY
      require "ziti"
      jar = Ziti::Jvm::Sdk.java_class.protection_domain.code_source.location.to_s
      abort "loaded from outside the installed gem: \#{jar}" unless jar.start_with?("file:" + File.realpath(ENV["GEM_HOME"]))
      puts "\#{Ziti::Jvm::Sdk.java_class.name} loaded from \#{jar}"
    RUBY
  else
    <<~RUBY
      require "ziti"
      path = Ziti::Libziti.path
      abort "loaded from outside the installed gem: \#{path}" unless path.start_with?(File.realpath(ENV["GEM_HOME"]))
      puts "libziti \#{Ziti::Native.version} loaded from \#{path}"
    RUBY
  end

  Dir.mktmpdir("ziti-gem-check") do |dir|
    gem_file = File.join(dir, "ziti.gem")
    home = File.join(dir, "home")
    sh "gem", "build", "ziti.gemspec", "--output", gem_file
    Bundler.with_unbundled_env do
      env = {"GEM_HOME" => home, "GEM_PATH" => [home, *Gem.path].join(File::PATH_SEPARATOR)}
      # --local with --install-dir looks for dependencies only in the install dir. ffi comes from GEM_PATH.
      sh env, "gem", "install", "--local", gem_file, "--install-dir", home, "--ignore-dependencies", "--no-document"
      sh env, RbConfig.ruby, "-e", check, chdir: dir
    end
  end
end
