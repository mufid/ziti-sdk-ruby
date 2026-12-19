require "integration_test"

class BindFailureTest < IntegrationTest
  # The SDK waits 5s for the controller to list a service before it refuses the bind, so 6 binds take 30s.
  FAILED_BINDS = RUBY_ENGINE == "jruby" ? 6 : 30

  def test_binding_a_service_without_a_bind_policy_raises_an_error_naming_the_service
    error = assert_raises(Ziti::Error) do
      Ziti::Server.bind(service: ZitiNetwork::SERVICE, identity: @network.identity("ruby-nobind"))
    end

    assert_includes error.message, ZitiNetwork::SERVICE
  end

  def test_binding_an_unknown_service_raises_an_error_naming_the_service
    error = assert_raises(Ziti::Error) { Ziti::Server.bind(service: "no-such-service", identity: server_identity) }

    assert_includes error.message, "no-such-service"
  end

  # One leaked socket per failed bind would add FAILED_BINDS. libziti's own socket churn has added 6 at most.
  def test_failed_binds_do_not_leak_file_descriptors
    open_fds = -> { Dir.children("/dev/fd").size }
    assert_raises(Ziti::Error) { Ziti::Server.bind(service: "no-such-service", identity: server_identity) }
    sleep 0.5
    before = open_fds.call
    FAILED_BINDS.times { assert_raises(Ziti::Error) { Ziti::Server.bind(service: "no-such-service", identity: server_identity) } }

    assert_operator open_fds.call - before, :<, FAILED_BINDS / 2
  end
end
