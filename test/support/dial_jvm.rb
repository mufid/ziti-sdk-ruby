require "ziti"
require "ziti/jvm"

module Dial
  Channels = Java::JavaNioChannels::Channels

  class Stream
    def initialize(channel)
      @channel = channel
      @in = Channels.new_input_stream(channel).to_io
      @out = Channels.new_output_stream(channel).to_io
    end

    def write(data)
      @out.write(data)
      @out.flush
    end

    def read(length = nil) = @in.read(length)

    def close_write = @channel.shutdown_output

    def close = @channel.close
  end

  def self.connect(service, identity:)
    channel = Ziti::Jvm.context(identity).open
    channel.connect(Ziti::Jvm::Address::Dial.new(service)).get
    Stream.new(channel)
  rescue Java::JavaUtilConcurrent::ExecutionException => e
    channel&.close
    raise Ziti::Error, "cannot dial #{service}: #{e.cause.message}"
  end
end
