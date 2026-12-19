require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.pattern = "test/{unit,integration}/**/*_test.rb"
end

desc "Download libziti into vendor/"
task :libziti do
  $LOAD_PATH.unshift File.expand_path("lib", __dir__)
  require "ziti"
  puts Ziti::Libziti.fetch!
end

task test: :libziti
task default: :test

desc "Build the gem, install it into a temp dir and load libziti from there"
task :gem_check do
  require "bundler"
  require "rbconfig"
  require "tmpdir"

  Dir.mktmpdir("ziti-gem-check") do |dir|
    gem_file = File.join(dir, "ziti.gem")
    home = File.join(dir, "home")
    sh "gem", "build", "ziti.gemspec", "--output", gem_file
    Bundler.with_unbundled_env do
      env = {"GEM_HOME" => home, "GEM_PATH" => [home, *Gem.path].join(File::PATH_SEPARATOR)}
      # --local with --install-dir looks for dependencies only in the install dir. ffi comes from GEM_PATH.
      sh env, "gem", "install", "--local", gem_file, "--install-dir", home, "--ignore-dependencies", "--no-document"
      check = <<~RUBY
        require "ziti"
        path = Ziti::Libziti.path
        abort "loaded from outside the installed gem: \#{path}" unless path.start_with?(File.realpath(ENV["GEM_HOME"]))
        puts "libziti \#{Ziti::Native.version} loaded from \#{path}"
      RUBY
      sh env, RbConfig.ruby, "-e", check, chdir: dir
    end
  end
end
