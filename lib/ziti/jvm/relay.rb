require "socket"

module Ziti
  module Jvm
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

      # JRuby's IO.copy_stream locks the socket for the whole blocking read,
      # so a write to it from the other thread would wait.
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
