require "socket"

# A loopback HTTP server for the download tests. Routes map a path to
# [status, headers, body].
class HttpFixture
  attr_reader :port

  def initialize(routes)
    @routes = routes
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @thread = Thread.new { serve }
  end

  def url(path) = "http://127.0.0.1:#{port}#{path}"

  def close
    @server.close
    @thread.join
  end

  private

  def serve
    while (client = @server.accept)
      path = client.gets.split[1]
      client.gets("\r\n\r\n")
      status, headers, body = @routes.fetch(path, [404, {}, "not found"])
      headers = headers.merge("content-length" => body.bytesize, "connection" => "close")
      client.write "HTTP/1.1 #{status} x\r\n#{headers.map { |k, v| "#{k}: #{v}\r\n" }.join}\r\n#{body}"
      client.close
    end
  rescue IOError, Errno::EBADF
    nil
  end
end
