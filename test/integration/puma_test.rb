require "integration_test"
require "puma_process"

class PumaTest < IntegrationTest
  CALLER_ID_APP = <<~RUBY
    run ->(env) { [200, {"content-type" => "text/plain"}, [env["puma.socket"].caller_id.to_s]] }
  RUBY

  def teardown
    @puma&.cleanup
  end

  def test_single_mode_serves_http_over_ziti_and_tells_the_app_who_called
    start_puma(CALLER_ID_APP)

    assert_equal [200, "ruby-client"], http_get
    assert_includes @puma.log, "Listening on ziti://#{ZitiNetwork::SERVICE}"
  end

  def test_cluster_mode_serves_http_over_ziti_but_workers_cannot_tell_who_called
    skip "Puma has no cluster mode on JRuby: the JVM cannot fork" if RUBY_ENGINE == "jruby"

    start_puma(CALLER_ID_APP, workers: 2)

    assert_equal [200, ""], http_get
  end

  private

  def start_puma(rackup, workers: 0)
    @puma = PumaProcess.new(rackup:, identity: server_identity, service: ZitiNetwork::SERVICE, workers:).start
  end
end
