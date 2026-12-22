require "integration_test"
require "puma_process"

class PumaTest < IntegrationTest
  RESTART_TIMEOUT = 60
  WORKER_PID_APP = 'run ->(env) { [200, {"content-type" => "text/plain"}, [Process.pid.to_s]] }'.freeze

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

  def test_a_phased_restart_replaces_the_cluster_workers_while_they_serve_and_none_of_them_crashes
    skip "Puma has no cluster mode on JRuby: the JVM cannot fork" if RUBY_ENGINE == "jruby"

    start_puma(WORKER_PID_APP, workers: 2, config: <<~'RUBY')
      preload_app! false
      after_worker_shutdown { |worker| warn "worker ended: #{worker.process_status}" }
    RUBY
    old_workers = @puma.worker_pids
    assert_includes old_workers, answering_worker

    @puma.phased_restart
    during_restart = []
    Timeout.timeout(RESTART_TIMEOUT) { during_restart << answering_worker_unless_it_stops until (@puma.worker_pids - old_workers).size == 2 }
    new_workers = @puma.worker_pids - old_workers
    assert_includes new_workers, answering_worker
    assert_empty during_restart.compact - old_workers - new_workers

    @puma.stop
    assert_equal (old_workers + new_workers).map { "worker ended: pid #{it} exit 0" }.sort,
                 @puma.log.scan(/^worker ended: .*/).sort
  end

  private

  def answering_worker
    status, pid = http_get
    assert_equal 200, status
    pid.to_i
  end

  # A worker that stops closes a connection whose request has not arrived yet. Puma does that on TCP too.
  def answering_worker_unless_it_stops
    answering_worker
  rescue EOFError, Errno::ECONNRESET
    nil
  end

  def start_puma(rackup, workers: 0, config: "")
    @puma = PumaProcess.new(rackup:, identity: server_identity, service: ZitiNetwork::SERVICE, workers:, config:).start
  end
end
