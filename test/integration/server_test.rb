require "integration_test"

class ServerTest < IntegrationTest
  def setup
    super
    @server = Ziti::Server.bind(service: ZitiNetwork::SERVICE, identity: server_identity)
  end

  def teardown
    @server&.close
  end

  def test_bytes_round_trip_and_the_connection_names_its_caller
    payload = Random.bytes(300_000)
    echo = Thread.new do
      connection = @server.accept
      connection.write(connection.read(payload.bytesize))
      [connection.class, connection.caller_id].tap { connection.close }
    end

    client = dial
    client.write(payload)
    echoed = client.read(payload.bytesize)
    client.close

    assert_equal payload, echoed
    assert_equal [Ziti::Connection, "ruby-client"], echo.value
  end

  def test_a_plain_tcp_connection_is_dropped_and_a_ziti_client_still_gets_through
    accepted = Thread.new { @server.accept.tap { it.write("hi") } }

    intruder = TCPSocket.new("127.0.0.1", @server.addr[1])
    assert dropped?(intruder), "the plain connection was kept open"
    refute accepted.join(0.5), "accept returned the plain connection"

    client = dial
    assert_equal "hi", client.read(2)
    assert_equal "ruby-client", accepted.value.caller_id
  end

  def test_closing_the_server_releases_the_service_for_a_new_bind_and_a_second_close_is_harmless
    @network.wait_until_service_is_hosted

    @server.close
    @server.close

    assert_predicate @server, :closed?
    @network.wait_until_service_is_unhosted

    @server = Ziti::Server.bind(service: ZitiNetwork::SERVICE, identity: server_identity)
    accepted = Thread.new { @server.accept.tap { it.write("hi") } }

    client = dial
    assert_equal "hi", client.read(2)
    assert_equal "ruby-client", accepted.value.caller_id
  ensure
    client&.close
  end

  def test_a_client_that_stops_sending_still_gets_its_reply
    upcase = Thread.new do
      connection = @server.accept
      connection.write(connection.read.upcase)
      connection.close
    end

    client = dial
    client.write("hello")
    client.close_write

    assert_equal "HELLO", client.read
    assert upcase.join(5), "the server never saw the end of the request"
  ensure
    client&.close
  end

  def test_binds_with_the_identity_json_in_place_of_its_path
    @server.close
    @network.wait_until_service_is_unhosted
    @server = Ziti::Server.bind(service: ZitiNetwork::SERVICE, identity: File.read(server_identity))
    accepted = Thread.new { @server.accept.tap { it.write("hi") } }

    client = dial
    assert_equal "hi", client.read(2)
    assert_equal "ruby-client", accepted.value.caller_id
  ensure
    client&.close
  end

  def test_accept_nonblock_reports_that_nothing_waits
    assert_equal :wait_readable, @server.accept_nonblock(exception: false)
    assert_raises(IO::WaitReadable) { @server.accept_nonblock }
  end

  private

  def dropped?(socket)
    socket.wait_readable(5) && socket.read(1).nil?
  rescue Errno::ECONNRESET
    true
  end
end
