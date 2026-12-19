require "integration_test"

class ListenerFailureTest < IntegrationTest
  # libziti notices the lost Bind policy within seconds. The SDK rechecks the service every 30s and
  # then waits up to 5s for its answer: the first failure arrived 65s after the policy was deleted.
  LOST_SERVICE_TIMEOUT = RUBY_ENGINE == "jruby" ? 120 : 15

  def teardown
    @server&.close
  end

  def test_a_listener_that_loses_its_bind_policy_fails_once_and_stops_waking_select
    @server = Ziti::Server.bind(service: ZitiNetwork::REVOKE_SERVICE, identity: server_identity)
    @network.delete_service_policy(ZitiNetwork::REVOKE_BIND_POLICY)

    assert IO.select([@server], nil, nil, LOST_SERVICE_TIMEOUT), "the listener never woke after its Bind policy was deleted"
    error = assert_raises(Ziti::Error) { @server.accept_nonblock }

    assert_includes error.message, ZitiNetwork::REVOKE_SERVICE
    assert_includes error.message, "until the app restarts and binds again"
    assert_nil IO.select([@server], nil, nil, 2), "the listener keeps waking select after it failed"
  end
end
