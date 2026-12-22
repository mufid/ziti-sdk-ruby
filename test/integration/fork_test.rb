require "integration_test"
require "open3"
require "rbconfig"

class ForkTest < IntegrationTest
  CHILDREN = 5

  def test_children_of_a_process_that_bound_keep_their_exit_status_at_exit_blocks_and_buffered_output
    output, status = Open3.capture2e(RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), "-r", "ziti", "-e", <<~RUBY)
      server = Ziti::Server.bind(service: #{ZitiNetwork::SERVICE.inspect}, identity: #{server_identity.inspect})
      #{CHILDREN}.times do
        reader, writer = IO.pipe
        pid = fork do
          at_exit { writer.print "at_exit" }
          writer.print "buffered, "
          exit 7
        end
        writer.close
        written = reader.read
        _, status = Process.wait2(pid)
        puts "child: \#{written}, \#{status.termsig ? "signal \#{status.termsig}" : "exit \#{status.exitstatus}"}"
      end
      server.close
      $stdout.flush
      exit! 0
    RUBY

    assert status.success?, output
    assert_equal ["child: buffered, at_exit, exit 7"] * CHILDREN, output.lines(chomp: true).grep(/^child: /)
  end
end
