require_relative "ziti/version"

module Ziti
  class Error < StandardError
    attr_reader :code

    def initialize(message = nil, code: nil)
      super(message)
      @code = code
    end
  end

  # JRuby cannot wrap a native listening socket (TCPServer.for_fd raises IOError),
  # so it cannot use the fd libziti hands out.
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
