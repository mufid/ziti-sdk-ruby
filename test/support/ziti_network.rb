require "fileutils"
require "json"
require "open3"
require "socket"
require "timeout"
require "tmpdir"

# A throwaway Ziti network (controller and router in one `ziti edge quickstart`
# process) with the identities and the service the tests need. It lives in a
# temp dir and loopback ports, and its HOME is a temp dir: the `ziti` CLI would
# otherwise read the logins in the real ~/.config/ziti.
class ZitiNetwork
  SERVICE = "ruby-test".freeze
  # Only the test that revokes its Bind policy hosts this one.
  REVOKE_SERVICE = "ruby-revoke".freeze
  REVOKE_BIND_POLICY = "ruby-revoke-bind".freeze
  IDENTITIES = {
    "ruby-server" => "ruby.servers",
    "ruby-client" => "ruby.clients",
    "ruby-nobind" => "ruby.nobind"
  }.freeze
  STARTUP_TIMEOUT = 90

  class << self
    def available? = ENV["PATH"].split(File::PATH_SEPARATOR).any? { File.executable?(File.join(it, "ziti")) }

    def instance
      @instance ||= new.tap do |network|
        Minitest.after_run { network.stop }
        network.start
      end
    end
  end

  attr_reader :dir

  def initialize
    @dir = Dir.mktmpdir("ziti-network")
    @env = {"HOME" => dir, "XDG_CONFIG_HOME" => File.join(dir, ".config")}
  end

  def start
    @ports = free_ports(2)
    spawn_quickstart
    wait_for_router
    create_entities
  rescue
    stop
    raise
  end

  # Stops the controller and the router and starts them again on the same home
  # and ports, as a reboot of the host does. Nothing is created again.
  def restart
    stop_quickstart
    spawn_quickstart
    wait_for_router
  end

  def stop
    stop_quickstart
  ensure
    FileUtils.remove_entry(dir) if File.directory?(dir)
  end

  def identity(name) = File.join(dir, "#{name}.json")

  # The controller learns of a terminator (a host of the service) a moment after
  # Ziti_bind returns, and forgets it a moment after the server closes. A dial in
  # between fails, so the tests wait for the service to be in the state they need.
  def wait_until_service_is_hosted = wait_until("the service has no terminator") { terminators.any? }

  def wait_until_service_is_unhosted = wait_until("the service still has a terminator") { terminators.empty? }

  def delete_service_policy(name) = cli("edge", "delete", "service-policy", name)

  def terminators = json("edge", "list", "terminators", "-j").fetch("data")

  private

  def log_path = File.join(dir, "quickstart.log")

  def spawn_quickstart
    controller_port, router_port = @ports
    @pid = Process.spawn(@env, "ziti", "edge", "quickstart", "--home", File.join(dir, "home"),
                         "--ctrl-address", "127.0.0.1", "--router-address", "127.0.0.1",
                         "--ctrl-port", controller_port.to_s, "--router-port", router_port.to_s,
                         out: [log_path, "a"], err: [log_path, "a"], pgroup: true)
  end

  def stop_quickstart
    return unless @pid

    Process.kill("TERM", -@pid)
    Timeout.timeout(15) { Process.wait(@pid) }
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  rescue Timeout::Error
    Process.kill("KILL", -@pid)
    Process.wait(@pid)
  ensure
    @pid = nil
  end

  def free_ports(count)
    servers = Array.new(count) { TCPServer.new("127.0.0.1", 0) }
    servers.map { it.addr[1] }.tap { servers.each(&:close) }
  end

  def cli(*args)
    output, status = Open3.capture2e(@env, "ziti", *args)
    raise "ziti #{args.join(" ")} failed: #{output}" unless status.success?

    output
  end

  def wait_until(complaint, timeout: 15)
    deadline = Time.now + timeout
    until yield
      raise "#{complaint} after #{timeout}s" if Time.now > deadline

      sleep 0.1
    end
  end

  # The CLI may print a notice (a token refresh) before the JSON.
  def json(*args) = JSON.parse(cli(*args).slice(/^\{.*\}\s*\z/m))

  def wait_for_router
    deadline = Time.now + STARTUP_TIMEOUT
    until router_online?
      raise "Ziti quickstart not ready after #{STARTUP_TIMEOUT}s:\n#{File.read(log_path).lines.last(20).join}" if Time.now > deadline

      sleep 0.5
    end
  end

  def router_online?
    cli("edge", "login", "127.0.0.1:#{@ports.first}", "-u", "admin", "-p", "admin", "-y")
    json("edge", "list", "edge-routers", "-j").fetch("data").any? { it["isOnline"] }
  rescue RuntimeError, JSON::ParserError
    false
  end

  def create_entities
    [SERVICE, REVOKE_SERVICE].each { cli("edge", "create", "service", it) }
    IDENTITIES.each do |name, role|
      jwt = File.join(dir, "#{name}.jwt")
      cli("edge", "create", "identity", name, "-a", role, "-o", jwt)
      cli("edge", "enroll", jwt, "--keyAlg", "EC", "-o", identity(name))
    end
    cli("edge", "create", "service-policy", "ruby-bind", "Bind", "--identity-roles", "#ruby.servers", "--service-roles", "@#{SERVICE}")
    cli("edge", "create", "service-policy", "ruby-dial", "Dial", "--identity-roles", "#ruby.clients", "--service-roles", "@#{SERVICE}")
    cli("edge", "create", "service-policy", REVOKE_BIND_POLICY, "Bind", "--identity-roles", "#ruby.servers", "--service-roles", "@#{REVOKE_SERVICE}")
    cli("edge", "create", "service-policy", "ruby-revoke-dial", "Dial", "--identity-roles", "#ruby.clients", "--service-roles", "@#{REVOKE_SERVICE}")
    cli("edge", "create", "edge-router-policy", "ruby-routers", "--identity-roles", "#all", "--edge-router-roles", "#all")
    cli("edge", "create", "service-edge-router-policy", "ruby-service-routers", "--service-roles", "#all", "--edge-router-roles", "#all")
  end
end
