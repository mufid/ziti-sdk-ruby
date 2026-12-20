require "ffi"
require "ziti"
require "socket"

module Dial
  extend FFI::Library

  ffi_lib Ziti::Libziti.path
  attach_function :Ziti_connect, [:int, :uint32, :string, :string], :int, blocking: true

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
