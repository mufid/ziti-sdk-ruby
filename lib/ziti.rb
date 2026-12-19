require_relative "ziti/version"

module Ziti
  class Error < StandardError
    attr_reader :code

    def initialize(message = nil, code: nil)
      super(message)
      @code = code
    end
  end

  autoload :Libziti, "ziti/libziti"
  autoload :Native, "ziti/native"
  autoload :Server, "ziti/server"
  autoload :Connection, "ziti/connection"
end
