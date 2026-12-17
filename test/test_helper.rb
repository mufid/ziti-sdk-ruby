require "minitest/autorun"

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
$LOAD_PATH.unshift File.expand_path("support", __dir__)

require "ziti"

module EnvHelper
  def with_env(vars)
    saved = vars.keys.to_h { [it, ENV[it]] }
    vars.each { |name, value| ENV[name] = value }
    yield
  ensure
    saved.each { |name, value| ENV[name] = value }
  end
end

Minitest::Test.include(EnvHelper)
