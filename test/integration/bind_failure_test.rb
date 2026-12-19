require "integration_test"

class BindFailureTest < IntegrationTest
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

  # libziti threads open and close descriptors of their own, so allow some drift
  # but not one leaked socket per failed bind.
  def test_failed_binds_do_not_leak_file_descriptors
    open_fds = -> { Dir.children("/dev/fd").size }
    before = open_fds.call
    10.times { assert_raises(Ziti::Error) { Ziti::Server.bind(service: "no-such-service", identity: server_identity) } }

    assert_operator open_fds.call - before, :<, 5
  end
end
