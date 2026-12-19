require "test_helper"
require "dial"
require "ziti_network"

# Base class of the tests that need a Ziti network. They skip without the `ziti` CLI.
class IntegrationTest < Minitest::Test
  def setup
    skip "the `ziti` CLI is not on PATH: integration tests need `ziti edge quickstart`" unless ZitiNetwork.available?
    @network = start_network
  end

  # The tests share one network. A test that restarts it starts its own.
  def start_network = ZitiNetwork.instance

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

  # [status, body] of a GET over Ziti. HTTP/1.0 keeps the response free of chunking.
  def http_get(path = "/", service: ZitiNetwork::SERVICE)
    socket = dial(service)
    socket.write("GET #{path} HTTP/1.0\r\nHost: #{service}\r\n\r\n")
    head, body = socket.read.split("\r\n\r\n", 2)
    [head[%r{\AHTTP/1\.\d (\d+)}, 1].to_i, body]
  ensure
    socket&.close
  end
end
