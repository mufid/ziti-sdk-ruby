require "socket"

module Ziti
  # Listens on a Ziti service. The socket is a real one on the loopback, as in the CRuby edition,
  # so IO.select and Puma work on it as on any TCPServer. The SDK cannot hand out a file descriptor,
  # so a bridge thread takes each Ziti connection from the SDK and relays it to that socket.
  class Server < TCPServer
    # The caller of a Ziti connection that the bridge made to the loopback socket.
    Dial = Data.define(:caller_id)

    attr_reader :service

    def self.bind(service:, identity:, backlog: 1024)
      channel = Jvm.bind(Jvm.context(identity), service, backlog)
      new(service, channel, backlog)
    rescue
      channel&.close
      raise
    end

    def initialize(service, channel, backlog)
      super("127.0.0.1", 0)
      listen(backlog)
      @service = service
      @channel = channel
      @expected = {} # loopback port of a connection the bridge made => its Dial, or the Error that ends the service
      @expected_lock = Mutex.new
      Thread.new { bridge_connections }
    end

    def accept_nonblock(exception: true)
      loop do
        socket = super(exception: false)
        return would_block(exception) if socket == :wait_readable

        expected = expected_by_peer_port(socket)
        return connection(socket, expected) if expected

        socket.close # a local process dialed the loopback port: only the bridge makes Ziti connections
      end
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

      @channel.close
      super
      @expected_lock.synchronize { @expected.clear }
      @lost&.close
    end

    private

    def bridge_connections
      loop { bridge(@channel.accept.get) }
    rescue Java::JavaNioChannels::ClosedChannelException
      nil # close ran
    rescue Java::JavaUtilConcurrent::ExecutionException => e
      case e.cause
      when Java::JavaNioChannels::ClosedChannelException then nil
      # Only a BindException means the service is gone: the SDK stops hosting it and fails every accept
      # from then on. Any other failure is one dial lost halfway, and the service goes on.
      when Java::JavaNet::BindException then lose(e.cause)
      else retry
      end
    end

    def bridge(channel)
      Thread.new do
        socket = connect_to_self(Dial.new(channel.remote_address.caller_id))
        Jvm::Relay.new(channel, socket).run
      rescue IOError, SystemCallError, Java::JavaLang::Exception
        channel.close
      end
    end

    # The listener keeps one connection pending after the service is lost, so select wakes once, and
    # accept raises the error in place of returning the connection.
    def lose(cause)
      @lost = connect_to_self(Error.new("Ziti service #{service.inspect} failed: #{cause.message}. " \
                                        "It cannot accept again until the app restarts and binds again."))
    rescue IOError, SystemCallError
      nil
    end

    # Records the port before the connect: accept could run first, and would drop the connection.
    def connect_to_self(expected)
      socket = Socket.new(:INET, :STREAM)
      socket.bind(Addrinfo.tcp("127.0.0.1", 0))
      port = socket.local_address.ip_port
      @expected_lock.synchronize { @expected[port] = expected }
      socket.connect(local_address)
      socket
    rescue
      @expected_lock.synchronize { @expected.delete(port) }
      socket&.close
      raise
    end

    def expected_by_peer_port(socket)
      @expected_lock.synchronize { @expected.delete(socket.remote_address.ip_port) }
    rescue SystemCallError
      nil # the peer is already gone
    end

    def connection(socket, expected)
      if expected.is_a?(Error)
        socket.close
        raise expected
      end

      Connection.for_fd(socket.fileno).tap do |connection|
        socket.autoclose = false
        connection.caller_id = expected.caller_id unless expected.caller_id.to_s.empty?
      end
    end

    def would_block(exception)
      raise IO::EAGAINWaitReadable, "the Ziti listener would block" if exception

      :wait_readable
    end
  end
end
