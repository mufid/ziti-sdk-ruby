require "ziti"
require "puma"
require "puma/binder"
require "uri"

module Ziti
  # Lets Puma bind to a Ziti service: `bind "ziti://<service>?identity=<path>"`.
  module Puma
    Bind = Data.define(:service, :identity) do
      # identity falls back to ZITI_IDENTITY, which holds a path or the identity JSON itself.
      def self.parse(url, env: ENV)
        uri = URI.parse(url)
        raise ArgumentError, "not a ziti:// URL: #{url}" unless uri.scheme == "ziti"

        service = URI.decode_uri_component(uri.host.to_s)
        raise ArgumentError, "#{url} names no service: use ziti://<service>" if service.empty?

        identity = URI.decode_www_form(uri.query.to_s).to_h["identity"]
        identity = env["ZITI_IDENTITY"] if identity.to_s.empty?
        if identity.to_s.empty?
          raise ArgumentError, "#{url} needs an identity: add ?identity=<path> to the URL, " \
                               "or set ZITI_IDENTITY to a path or to the identity JSON"
        end

        new(service:, identity:)
      end
    end

    module Binder
      def parse(binds, log_writer = nil, log_msg = "Listening")
        ziti_binds, other_binds = binds.partition { it.start_with?("ziti://") }
        super(other_binds, log_writer, log_msg)
        ziti_binds.each { bind_ziti(it, log_writer || @log_writer, log_msg) }
      end

      private

      def bind_ziti(url, log_writer, log_msg)
        server = Ziti::Server.bind(**Bind.parse(url).to_h)
        @ios << server
        @listeners << [url, server]
        log_writer.log "* #{log_msg} on #{url}"
      end
    end
  end
end

::Puma::Binder.prepend(Ziti::Puma::Binder)
