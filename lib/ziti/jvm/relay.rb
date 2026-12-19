require "socket"

module Ziti
  module Jvm
    # Copies bytes both ways between an accepted Ziti channel and the loopback socket that
    # reaches Puma, and passes the end of a stream on as a half-close.
    class Relay
      CHUNK = 16 * 1024

      def initialize(channel, socket)
        @channel = channel
        @socket = socket
      end

      def run
        ziti_to_app = Thread.new { forward(inbound, @socket) { @socket.close_write } }
        forward(@socket, outbound) { @channel.shutdown_output }
        ziti_to_app.join
      ensure
        close
      end

      private

      def inbound = Java::JavaNioChannels::Channels.new_input_stream(@channel).to_io

      def outbound = Java::JavaNioChannels::Channels.new_output_stream(@channel).to_io.tap { it.sync = true }

      # readpartial passes on what has arrived. IO.copy_stream would wait for a full buffer.
      # A failed copy means a peer is gone: close both ends, so the other direction stops too.
      def forward(from, to)
        begin
          loop { to.write(from.readpartial(CHUNK)) }
        rescue EOFError
          nil
        end
        yield
      rescue IOError, SystemCallError, Java::JavaLang::Exception
        close
      end

      def close
        @socket.close
        @channel.close
      rescue IOError, SystemCallError, Java::JavaLang::Exception
        nil
      end
    end
  end
end
