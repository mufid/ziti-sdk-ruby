require "socket"

module Ziti
  # A client of a Ziti service. It is a plain TCP socket to the loopback end
  # of the bridge, so servers and parsers that expect a TCPSocket work as is.
  class Connection < TCPSocket
    # Name of the Ziti identity that dialed, or nil when libziti cannot tell
    # (Puma cluster workers: the loop that knows runs in the parent).
    attr_accessor :caller_id
  end
end
