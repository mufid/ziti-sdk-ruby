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

  def test_a_failed_bind_leaves_no_file_descriptor_behind
    open_fds = -> { Dir.children("/dev/fd").size }
    before = open_fds.call
    5.times { assert_raises(Ziti::Error) { Ziti::Server.bind(service: "no-such-service", identity: server_identity) } }

    assert_equal before, open_fds.call
  end
end
