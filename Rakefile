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
