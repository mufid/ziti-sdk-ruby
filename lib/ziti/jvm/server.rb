require "socket"

module Ziti
  # Listens on a Ziti service. The socket is a real one on the loopback, so IO.select and Puma work on it
  # as on any TCPServer. ziti-sdk-jvm has no file descriptor to hand out, so a bridge thread relays each
  # Ziti connection to that socket.
  class Server < TCPServer
    Dial = Data.define(:caller_id) do
      def accepted(socket)
        Connection.for_fd(socket.fileno).tap do |connection|
          socket.autoclose = false
          connection.caller_id = caller_id unless caller_id.to_s.empty?
        end
      end
    end

    ServiceLost = Data.define(:error) do
      def accepted(socket)
        socket.close
        raise error
      end
    end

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
      @bridged_by_port = {}
      @bridged_lock = Mutex.new
      Thread.new { bridge_connections }
    end

    def accept_nonblock(exception: true)
      loop do
        socket = super(exception: false)
        return would_block(exception) if socket == :wait_readable

        bridged = take_bridged(socket)
        return bridged.accepted(socket) if bridged

        socket.close
      end
    end

    def accept
      loop do
        connection = accept_nonblock(exception: false)
        return connection unless connection == :wait_readable

        wait_readable
      end
    end

    undef_method :sysaccept

    def close
      return if closed?

      @channel.close
      super
      @bridged_lock.synchronize { @bridged_by_port.clear }
      @failing_connection&.close
    end

    private

    def bridge_connections
      loop { bridge(@channel.accept.get) }
    rescue Java::JavaNioChannels::ClosedChannelException
      nil
    rescue Java::JavaUtilConcurrent::ExecutionException => e
      case e.cause
      when Java::JavaNioChannels::ClosedChannelException then nil
      # Only a BindException means the service is gone: the SDK stops hosting it and fails every accept
      # from then on. Any other failure is one dial lost halfway, and the service goes on.
      when Java::JavaNet::BindException then fail_next_accept(e.cause)
      else retry
      end
    end

    def bridge(channel)
      Thread.new do
        dial = Dial.new(channel.remote_address.caller_id)
        Jvm::Relay.new(channel, connect_from_recorded_port(dial)).run
      rescue IOError, SystemCallError, Java::JavaLang::Exception
        channel.close
      ensure
        forget(dial)
      end
    end

    def fail_next_accept(cause)
      error = Error.new("Ziti service #{service.inspect} failed: #{cause.message}. " \
                        "It cannot accept again until the app restarts and binds again.")
      @failing_connection = connect_from_recorded_port(ServiceLost.new(error))
    rescue IOError, SystemCallError
      nil
    end

    def connect_from_recorded_port(bridged)
      socket = Socket.new(:INET, :STREAM)
      socket.bind(Addrinfo.tcp("127.0.0.1", 0))
      record(socket.local_address.ip_port, bridged)
      socket.connect(local_address)
      socket
    rescue
      forget(bridged)
      socket&.close
      raise
    end

    def record(port, bridged)
      @bridged_lock.synchronize { @bridged_by_port[port] = bridged }
    end

    def take_bridged(socket)
      @bridged_lock.synchronize { @bridged_by_port.delete(socket.remote_address.ip_port) }
    rescue SystemCallError
      nil
    end

    def forget(bridged)
      @bridged_lock.synchronize { @bridged_by_port.delete_if { |_, entry| entry.equal?(bridged) } }
    end

    def would_block(exception)
      raise IO::EAGAINWaitReadable, "the Ziti listener would block" if exception

      :wait_readable
    end
  end
end
