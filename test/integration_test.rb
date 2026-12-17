require "test_helper"
require "dial"
require "ziti_network"

# Base class of the tests that need a Ziti network. They skip without the `ziti` CLI.
class IntegrationTest < Minitest::Test
  def setup
    skip "the `ziti` CLI is not on PATH: integration tests need `ziti edge quickstart`" unless ZitiNetwork.available?
    @network = ZitiNetwork.instance
  end

  def server_identity = @network.identity("ruby-server")

  def client_identity = @network.identity("ruby-client")

  def dial(service = ZitiNetwork::SERVICE, identity: client_identity) = Dial.connect(service, identity:)
end
