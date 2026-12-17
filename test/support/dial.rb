require "ffi"
require "ziti"
require "socket"

# Test-only dialing side: the gem hosts services and has no dial API.
module Dial
  extend FFI::Library

  ffi_lib Ziti::Libziti.path
  attach_function :Ziti_connect, [:int, :uint32, :string, :string], :int, blocking: true

  # An IO connected to +service+ through Ziti, as the identity in +identity+.
  def self.connect(service, identity:)
    context = Ziti::Native.context(identity)
    fd = Ziti::Native.Ziti_socket(Socket::SOCK_STREAM)
    code = Ziti_connect(fd, context, service, nil)
    unless code.zero?
      IO.for_fd(fd).close
      Ziti::Native.raise_error(code, "dial #{service}")
    end
    TCPSocket.for_fd(fd)
  end
end
