require_relative "ziti/version"

module Ziti
  class Error < StandardError
    attr_reader :code

    def initialize(message = nil, code: nil)
      super(message)
      @code = code
    end
  end

  # CRuby calls libziti over FFI. JRuby has no way to adopt a native file descriptor, so it calls ziti-sdk-jvm.
  if RUBY_ENGINE == "jruby"
    autoload :Jvm, "ziti/jvm"
    autoload :Server, "ziti/jvm/server"
  else
    autoload :Libziti, "ziti/libziti"
    autoload :Native, "ziti/native"
    autoload :Server, "ziti/server"
  end
  autoload :Connection, "ziti/connection"
end
