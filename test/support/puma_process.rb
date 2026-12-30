require "fileutils"
require "timeout"
require "uri"
require "rbconfig"
require "tmpdir"

class PumaProcess
  BOOT_TIMEOUT = 90

  def initialize(rackup:, identity:, service:, workers: 0, config: "")
    @dir = Dir.mktmpdir("ziti-puma")
    File.write(config_ru, rackup)
    File.write(puma_rb, <<~RUBY)
      plugin :ziti
      bind "ziti://#{service}?identity=#{URI.encode_www_form_component(identity)}"
      workers #{workers}
      threads 1, 4
      #{config}
    RUBY
    @workers = workers
  end

  def start
    @pid = Process.spawn(RbConfig.ruby, Gem.bin_path("puma", "puma"), "-C", puma_rb, config_ru,
                         chdir: @dir, out: log_path, err: %i[child out], pgroup: true)
    wait_until_booted
    self
  rescue
    stop
    raise
  end

  def phased_restart = Process.kill("USR1", @pid)

  def stop
    return unless @pid

    Process.kill("TERM", @pid)
    Timeout.timeout(20) { Process.wait(@pid) }
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  rescue Timeout::Error
    Process.kill("KILL", -@pid)
    Process.wait(@pid)
  ensure
    @pid = nil
  end

  def log = File.exist?(log_path) ? File.read(log_path) : ""

  # In boot order, the replaced workers of a phased restart included.
  def worker_pids = log.scan(/^\[\d+\] - Worker \d+ \(PID: (\d+)\) booted in/).flatten.map(&:to_i)

  def cleanup
    stop
    FileUtils.remove_entry(@dir)
  end

  private

  def config_ru = File.join(@dir, "config.ru")

  def puma_rb = File.join(@dir, "puma.rb")

  def log_path = File.join(@dir, "puma.log")

  def wait_until_booted
    deadline = Time.now + BOOT_TIMEOUT
    until booted?
      raise "Puma exited during boot:\n#{log}" if Process.wait(@pid, Process::WNOHANG)
      raise "Puma not ready after #{BOOT_TIMEOUT}s:\n#{log}" if Time.now > deadline

      sleep 0.2
    end
  end

  def booted?
    log.include?("Use Ctrl-C to stop") && log.scan("booted in").size >= @workers
  end
end
