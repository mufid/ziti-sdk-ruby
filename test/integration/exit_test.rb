require "integration_test"
require "open3"
require "rbconfig"

class ExitTest < IntegrationTest
  RUNS = 8
  EXIT_TIMEOUT = 20

  # The crash needs libziti's thread to wake up while the process is on its way out, which is a matter of
  # microseconds. An exit handler of libc that sleeps makes it happen on every run.
  SLOW_EXIT = <<~RUBY
    require "ffi"
    module LibC
      extend FFI::Library
      ffi_lib FFI::Library::LIBC
      attach_function :__cxa_atexit, [:pointer, :pointer, :pointer], :int
    end
    LibC.__cxa_atexit(LibC.ffi_libraries.first.find_function("usleep"), FFI::Pointer.new(300_000), nil)
  RUBY

  def test_a_process_that_loaded_an_identity_and_never_bound_exits_cleanly
    assert_clean_exits(<<~RUBY)
      #{SLOW_EXIT}
      Ziti::Native.context(#{server_identity.inspect})
    RUBY
  end

  def test_a_process_exits_while_a_thread_accepts
    assert_clean_exits(<<~RUBY, runs: 1)
      server = #{bind}
      Thread.new { loop { server.accept.close } }
      sleep 0.2
    RUBY
  end

  def test_an_exit_handler_older_than_the_library_can_still_close_the_server
    assert_clean_exits(<<~RUBY, runs: 1)
      at_exit { @server.close }
      @server = #{bind}
    RUBY
  end

  def test_a_process_that_closed_its_server_or_shut_the_library_down_itself_exits_cleanly
    assert_clean_exits(<<~RUBY, runs: 1)
      #{bind}.close
      2.times { Ziti::Native.Ziti_lib_shutdown() }
    RUBY
  end

  def test_a_process_that_loaded_the_library_and_no_identity_exits_cleanly_and_so_does_its_fork
    assert_clean_exits(<<~RUBY, runs: 1)
      Ziti::Native.version
      _, status = Process.wait2(fork { exit 3 })
      abort "the fork ended with \#{status}" unless status.exitstatus == 3
    RUBY
  end

  def test_a_process_exits_when_the_controller_never_answers
    silent = TCPServer.new("127.0.0.1", 0)
    identity = JSON.parse(File.read(server_identity)).merge("ztAPI" => "https://127.0.0.1:#{silent.addr[1]}")
    identity.delete("ztAPIs")

    assert_clean_exits(<<~RUBY, runs: 1)
      code = Ziti::Native.Ziti_load_context_with_timeout(FFI::MemoryPointer.new(:uint32), #{JSON.generate(identity).inspect}, 500)
      abort "the controller answered" if code.zero?
    RUBY
  ensure
    silent&.close
  end

  private

  def bind = "Ziti::Server.bind(service: #{ZitiNetwork::SERVICE.inspect}, identity: #{server_identity.inspect})"

  # Exit status 7 tells an exit the script asked for from any other one.
  def assert_clean_exits(script, runs: RUNS)
    lib = File.expand_path("../../lib", __dir__)
    results = Array.new(runs) do
      Thread.new { ruby_within(EXIT_TIMEOUT, "-I", lib, "-r", "ziti", "-e", "#{script}\nexit 7") }
    end.map(&:value)

    failed = results.reject { |_, status| status&.exitstatus == 7 }
    assert_empty failed.map { |output, status| "#{status || "still running after #{EXIT_TIMEOUT}s"}: #{output.lines.first(3).join}" },
                 "#{failed.size} of #{runs} processes did not exit cleanly"
  end

  def ruby_within(seconds, *args)
    Open3.popen2e(RbConfig.ruby, *args) do |_, output, process|
      reader = Thread.new { output.read }
      status = process.join(seconds)&.value
      Process.kill("KILL", process.pid) unless status
      [reader.value, status]
    end
  end
end
