require "test_helper"
require "dial"
require "ziti_network"

class IntegrationTest < Minitest::Test
  def setup
    skip "the `ziti` CLI is not on PATH: integration tests need `ziti edge quickstart`" unless ZitiNetwork.available?
    @network = default_network
  end

  def default_network = ZitiNetwork.instance

  def after_teardown
    @network&.wait_until_service_is_unhosted
    super
  end

  def server_identity = @network.identity("ruby-server")

  def client_identity = @network.identity("ruby-client")

  def dial(service = ZitiNetwork::SERVICE, identity: client_identity)
    @network.wait_until_service_is_hosted
    Dial.connect(service, identity:)
  end

  # HTTP/1.0 keeps the response free of chunking.
  def http_get(path = "/", service: ZitiNetwork::SERVICE)
    socket = dial(service)
    socket.write("GET #{path} HTTP/1.0\r\nHost: #{service}\r\n\r\n")
    response = socket.read
    raise EOFError, "#{service} closed the connection without a reply" if response.empty?

    head, body = response.split("\r\n\r\n", 2)
    [head[%r{\AHTTP/1\.\d (\d+)}, 1].to_i, body]
  ensure
    socket&.close
  end
end
