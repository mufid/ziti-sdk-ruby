require "java"

module Ziti
  # The only code that talks to ziti-sdk-jvm: it loads the vendored jars and the identities, and
  # turns the exceptions of the SDK into Ziti::Error.
  module Jvm
    JARS = File.expand_path("jars", __dir__)
    LOAD_TIMEOUT = 30

    # The SDK logs its OIDC login request at INFO, and slf4j-simple prints INFO by default.
    SLF4J_LEVEL = "org.slf4j.simpleLogger.defaultLogLevel"
    java.lang.System.set_property(SLF4J_LEVEL, "warn") unless java.lang.System.get_property(SLF4J_LEVEL)

    jars = Dir[File.join(JARS, "**/*.jar")].sort
    if jars.empty?
      raise Error, "the ziti-sdk-jvm jars are not in #{JARS}. " \
                   "Run `rake jars` in a checkout, or install the java platform build of the ziti gem."
    end
    jars.each { require it }

    Sdk = Java::OrgOpenziti::Ziti
    Address = Java::OrgOpenziti::ZitiAddress
    Identity = Java::OrgOpenziti::IdentityConfig

    autoload :Relay, "ziti/jvm/relay"

    @contexts = {}
    @contexts_lock = Mutex.new

    class << self
      # An identity is a path to an enrolled identity file, or the JSON itself.
      def context(identity)
        @contexts_lock.synchronize { @contexts[identity] ||= load_context(identity) }
      end

      def bind(context, service, backlog)
        server = context.open_server
        server.bind(Address::Bind.new(service), backlog)
        server
      rescue Java::JavaNet::BindException => e
        server&.close
        raise Error, "cannot bind Ziti service #{service.inspect}: #{e.message}"
      end

      private

      def load_context(identity)
        context = Sdk.new_context(identity_config(identity))
        wait_until_active(context, identity)
        context
      end

      def identity_config(identity)
        raise Error, "cannot load Ziti identity #{identity.inspect}: no such file" unless inline?(identity) || File.file?(identity)

        Identity.load(identity)
      rescue Java::JavaLang::Exception => e
        raise Error, "cannot load Ziti identity #{describe(identity)}#{": #{e.message}" unless inline?(identity)}"
      end

      def wait_until_active(context, identity)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + LOAD_TIMEOUT
        until context.status.to_s == "Active"
          if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
            context.destroy
            raise Error, "cannot load Ziti identity #{describe(identity)}: " \
                         "no answer from the controller after #{LOAD_TIMEOUT}s (status #{context.status})"
          end

          sleep 0.05
        end
      end

      def inline?(identity) = identity.lstrip.start_with?("{")

      # The error text of Jackson quotes the JSON it cannot read, and the JSON holds a private key.
      def describe(identity) = inline?(identity) ? "(inline JSON)" : identity.inspect
    end
  end
end
