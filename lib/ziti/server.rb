require "io/nonblock"
require "socket"

module Ziti
  # Listens on a Ziti service. The socket is a real one on the loopback: libziti
  # connects to it for every Ziti client, so IO.select and Puma work on it as on
  # any TCPServer.
  class Server < TCPServer
    CALLER_BUFFER_SIZE = 512

    attr_reader :service

    def self.bind(service:, identity:, backlog: 1024)
      context = Native.context(identity)
      fd = Native.Ziti_socket(Socket::SOCK_STREAM)
      Native.raise_error(Native.Ziti_last_error, "cannot create a Ziti socket") if fd.negative?

      begin
        bind_and_listen(fd, context, service, backlog)
      rescue
        Native.close_socket(fd)
        raise
      end
      for_fd(fd).tap do |server|
        server.nonblock = true # for_fd keeps the socket blocking, and Ziti_accept would wait in accept(2)
        server.instance_variable_set(:@service, service)
      end
    end

    # Ziti_bind and Ziti_listen report their failure in errno, which holds a
    # negative Ziti code when the Ziti side failed.
    def self.bind_and_listen(fd, context, service, backlog)
      Native.raise_error(FFI.errno, "cannot bind Ziti service #{service.inspect}") if Native.Ziti_bind(fd, context, service, nil).negative?
      Native.raise_error(FFI.errno, "cannot listen on Ziti service #{service.inspect}") if Native.Ziti_listen(fd, backlog).negative?
    end
    private_class_method :bind_and_listen

    # Ziti_accept drops the connections that did not come through libziti, which
    # a plain accept would hand out: any local process can reach the loopback port.
    def accept_nonblock(exception: true)
      caller_id = FFI::MemoryPointer.new(:char, CALLER_BUFFER_SIZE)
      fd = Native.Ziti_accept(fileno, caller_id, CALLER_BUFFER_SIZE)
      return connection(fd, caller_id) unless fd.negative?

      code = Native.Ziti_last_error
      return would_block(exception) if code == Errno::EAGAIN::Errno

      fail_for_good(code)
    end

    def accept
      loop do
        connection = accept_nonblock(exception: false)
        return connection unless connection == :wait_readable

        wait_readable
      end
    end

    # sysaccept would skip the Ziti filter.
    undef_method :sysaccept

    def close
      return if closed?

      fd = fileno
      self.autoclose = false # Ziti_close closes the fd
      super
      Native.close_socket(fd)
    end

    private

    def connection(fd, caller_id)
      id = caller_id.read_string.force_encoding(Encoding::UTF_8)
      Connection.for_fd(fd).tap { it.caller_id = id unless id.empty? }
    end

    # libziti leaves a connection pending on the socket after the service is lost
    # (the Bind policy is gone, or the service is deleted), so select would wake
    # for ever on a listener that cannot accept. Take that connection off, and
    # fail once instead of on every wake-up.
    def fail_for_good(code)
      drain_pending
      reason = code.negative? ? Native.ziti_errorstr(code) : SystemCallError.new(nil, code).message
      raise Error.new("Ziti service #{service.inspect} failed: #{reason}. It cannot accept again until the app restarts and binds again.", code: (code if code.negative?))
    end

    def drain_pending
      plain_accept = TCPServer.instance_method(:accept_nonblock)
      while (pending = plain_accept.bind_call(self, exception: false)) != :wait_readable
        pending.close
      end
    end

    def would_block(exception)
      raise IO::EAGAINWaitReadable, "Ziti_accept would block" if exception

      :wait_readable
    end
  end
end
