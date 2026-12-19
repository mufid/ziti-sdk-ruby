require "integration_test"

# Stubs the libziti calls of the CRuby Ziti::Server. The JVM Server has no such call.
class LibzitiAcceptTest < IntegrationTest
  def setup
    super
    @server = Ziti::Server.bind(service: ZitiNetwork::SERVICE, identity: server_identity)
  end

  def teardown
    @server&.close
  end

  def test_a_transient_accept_error_raises_its_errno_and_keeps_the_pending_client
    client = dial
    IO.select([@server], nil, nil, 5) or flunk "no connection reached the listener"

    failing_accept(Errno::ECONNABORTED) { assert_raises(Errno::ECONNABORTED) { @server.accept_nonblock } }

    assert_equal "ruby-client", @server.accept.caller_id
  ensure
    client&.close
  end

  private

  # Makes Ziti_accept fail as libziti reports an accept(2) error: -1, and the errno from Ziti_last_error.
  def failing_accept(errno)
    accept = Ziti::Native.method(:Ziti_accept)
    last_error = Ziti::Native.method(:Ziti_last_error)
    Ziti::Native.define_singleton_method(:Ziti_accept) { |*| -1 }
    Ziti::Native.define_singleton_method(:Ziti_last_error) { errno::Errno }
    yield
  ensure
    Ziti::Native.define_singleton_method(:Ziti_accept, accept)
    Ziti::Native.define_singleton_method(:Ziti_last_error, last_error)
  end
end
