require "integration_test"

# A one-host network restarts its controller and router with the host, and the
# app keeps running.
class RestartTest < IntegrationTest
  REBIND_TIMEOUT = 90

  def teardown
    @acceptor&.kill
    @server&.close
  end

  def after_teardown
    super
  ensure
    @network&.stop
  end

  def start_network = ZitiNetwork.new.tap(&:start)

  def test_the_same_server_serves_again_after_the_controller_and_router_restart
    @server = Ziti::Server.bind(service: ZitiNetwork::SERVICE, identity: server_identity)
    @acceptor = Thread.new { greet_every_client }
    assert_equal "pong", ping

    @network.restart

    assert_equal "pong", ping
  end

  private

  def greet_every_client
    loop do
      connection = @server.accept
      connection.write("pong")
    rescue SystemCallError
      nil # the client went down with the old network
    ensure
      connection&.close
    end
  end

  # libziti rebinds on its own, and the controller learns of the new host a while after the router is back.
  # A dial in that window fails, or is reset, and the controller may list a terminator of the old bind
  # meanwhile, so retry instead of waiting for a terminator.
  def ping
    deadline = Time.now + REBIND_TIMEOUT
    begin
      client = Dial.connect(ZitiNetwork::SERVICE, identity: client_identity)
      client.read(4)
    rescue Ziti::Error, SystemCallError
      raise if Time.now > deadline

      sleep 0.5
      retry
    ensure
      client&.close
    end
  end
end
