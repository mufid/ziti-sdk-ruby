# ziti

Serve a Rails or Rack app on an [OpenZiti](https://openziti.io) service through Puma.
The app opens no TCP port to the network. Ziti clients reach it through the overlay.

On CRuby the gem calls the prebuilt libziti (ziti-sdk-c 1.25.0) over FFI. On JRuby it calls
ziti-sdk-jvm 0.36.1, behind the same Ruby API (see [JRuby](#jruby)). It only hosts a service.
It has no dial API, no intercepts and no enrollment API. Use the `ziti` CLI for those.

## Install

```ruby
# Gemfile
gem "ziti", require: false
```

The gem needs Ruby 4.0 or newer. On JRuby see [JRuby](#jruby). On CRuby, `gem install` runs an extension
that downloads libziti for your platform (macOS or Linux, arm64 or x86_64) and checks its sha256. The
download needs no `unzip`. The file goes to `vendor/libziti/<version>/` inside the installed gem.

- Offline or custom build: set `ZITI_LIBRARY` to the path of a libziti file. The install then
  skips the download, and the gem loads that file.
- Download later: `ruby -rziti -e 'Ziti::Libziti.fetch!'`.
- `gem "ziti", path: "..."` builds no extension. Run `bundle exec rake libziti` in the checkout,
  or set `ZITI_LIBRARY`.

`require "ziti"` does not load libziti. The library loads when the app first binds a service.

## Use with Rails

```ruby
# config/puma.rb
plugin :ziti
bind "ziti://my-app"
# Delete `port ENV.fetch("PORT", 3000)` to stop listening on TCP at all.
```

```sh
ZITI_IDENTITY=/run/secrets/my-app-host.json bundle exec puma -C config/puma.rb
```

Only Rails in development checks the Host header. Production starts with an empty `config.hosts`.
In development, add the intercept name of the service (see below) to `config.hosts`, or set
`RAILS_DEVELOPMENT_HOSTS=my-app.ziti`.

`bin/rails server` keeps the binds of `config/puma.rb` only when you run it without `-b` and `-p`.
Puma's rack handler clears the binds when it gets a host or a port.

## Use with plain Rack

```ruby
# config.ru
run ->(env) { [200, {"content-type" => "text/plain"}, ["Hello #{env["puma.socket"].caller_id}"]] }
```

```ruby
# config/puma.rb
plugin :ziti
bind "ziti://my-app?identity=/run/secrets/my-app-host.json"
```

```sh
bundle exec puma -C config/puma.rb config.ru
```

`env["puma.socket"].caller_id` is the name of the Ziti identity that dialed.
It is a `String`, or `nil` when libziti cannot tell (see Limits).

## Create the identity and the service

Run these with the `ziti` CLI, logged in to your controller as an admin.

```sh
# The intercept config lets Ziti Desktop Edge and ziti-edge-tunnel clients reach the service as my-app.ziti:80.
ziti edge create config my-app-intercept intercept.v1 \
  '{"protocols":["tcp"],"addresses":["my-app.ziti"],"portRanges":[{"low":80,"high":80}]}'
ziti edge create service my-app --configs my-app-intercept
ziti edge create identity my-app-host -a my-app.hosts -o my-app-host.jwt
ziti edge enroll my-app-host.jwt -o my-app-host.json

# The app identity may host the service.
ziti edge create service-policy my-app-bind Bind \
  --identity-roles '#my-app.hosts' --service-roles '@my-app'

# Your clients may dial it.
ziti edge create service-policy my-app-dial Dial \
  --identity-roles '#my-app.clients' --service-roles '@my-app'
```

The app identity also needs an edge router. Check that an edge router policy and a service edge
router policy cover the identity and the service. Quickstart networks have them.

`my-app-host.json` holds a private key. Keep it out of the repository.

## The URL

```
ziti://<service>[?identity=<path>]
```

- `<service>` is the URL host, percent-decoded. Write a space as `%20`.
- `identity` is a path to an enrolled identity file, percent-decoded.
- Without `identity`, the gem reads `ZITI_IDENTITY`. It holds a path, or the identity JSON itself,
  so a secret can live in the environment and not in a file.
- With neither, Puma stops at boot with an `ArgumentError` that names both.

A bind that fails raises `Ziti::Error`. Its message names the service, for example when the
identity has no Bind policy. Loading an identity gives up after 30 seconds when the controller
does not answer.

libziti prints its own log lines to stderr. `ZITI_LOG` sets their level.

## How it works

`Ziti::Server.bind` loads the identity and asks libziti for a socket bound to the service.
libziti makes it a real listening socket on `127.0.0.1` and, for every Ziti client, connects to
that port and bridges the Ziti connection to it.
The Puma bind scheme adds this `Ziti::Server`, a `TCPServer`, to Puma's listeners, so Puma's
select and accept loop run unchanged.
In single mode, Puma's accept calls `Ziti_accept`, which returns the connection with the caller's
identity name and closes any connection that libziti did not make, such as a local process that
dials the loopback port. In cluster mode, a forked worker cannot call libziti, so its
`Ziti_accept` is a plain `accept(2)` with no caller name and no filter.
The accepted `Ziti::Connection` is a `TCPSocket`, so Puma reads and writes it like any socket.

## Limits

- Puma only. The gem prepends to `Puma::Binder#parse`. It is tested with Puma 8.2.
- In Puma cluster mode (`workers` above 0), `caller_id` is `nil`, and any local process can reach
  the app through the loopback port, as with ziti-edge-tunnel in host mode in front of an app on
  127.0.0.1. libziti runs its loop in the parent, and a forked worker can only accept. Requests
  are served as usual. Inside a container the loopback is the container's own. Use single mode
  (threads) on a host shared with untrusted local processes.
- Hosting only. There is no dial API, no intercept and no enrollment API.
- The loopback port is open to local processes. In single mode they are dropped at accept, but
  they can connect. `Ziti::Server` has no `sysaccept` for this reason.
- On CRuby, the prebuilt Linux library links `libssl.so.3`.
- A client that dials in the first moment after the bind (under 50 ms on a local network) fails,
  because the controller does not know the new host yet, so retry the first dial.
- If the identity loses its Bind permission, or the service is deleted, the listener stops for good.
  Puma logs one `Ziti::Error` that says so and serves nothing more. Restart the app. In cluster
  workers nothing is logged.
- A controller or router restart needs no app restart. libziti rebinds on its own (tested, up to
  20 seconds), and clients that dial meanwhile fail.

## JRuby

On JRuby the gem runs on [ziti-sdk-jvm](https://github.com/openziti/ziti-sdk-jvm) 0.36.1 with the same Ruby API:
`plugin :ziti`, `bind "ziti://<service>"`, `ZITI_IDENTITY`, `Ziti::Server` and `Connection#caller_id`.
JRuby cannot adopt the native file descriptor that libziti hands out, so the FFI path is not open to it.

- It needs JRuby 10.1 (Ruby 4.0) and JDK 21 or newer. It is tested on JRuby 10.1.3.1 with Temurin 25.
- RubyGems and Bundler pick the java platform gem. It has no extension and no dependency. It carries
  32 jars (27 MB, a 25 MB gem), so `gem install` downloads nothing more. `ziti-jars.lock` pins the jar tree.
- Puma single mode only. Puma has no cluster mode on JRuby.
- `Ziti::Server` is a `TCPServer` on `127.0.0.1`, as on CRuby. A bridge thread relays every Ziti
  connection to it, so each byte is copied one more time and each connection takes two threads.
  A local process can dial the loopback port and accept drops it, as on CRuby.
- The SDK logs through slf4j-simple to stderr at warn level. Set
  `JRUBY_OPTS="-J-Dorg.slf4j.simpleLogger.defaultLogLevel=debug"` for more. `ZITI_LOG` is libziti's setting
  and does nothing here.
- On JDK 24 and newer, JNA prints a "restricted method" warning once. `JRUBY_OPTS="-J--enable-native-access=ALL-UNNAMED"`
  silences it.

The SDK reacts more slowly than libziti in two cases. Measured against a local quickstart network:

| | libziti (CRuby) | ziti-sdk-jvm (JRuby) |
| --- | --- | --- |
| `Ziti::Server.bind` with no Bind policy, or an unknown service, raises `Ziti::Error` after | 0.1 to 0.2 s | 5 s |
| a bound listener notices that its Bind policy is gone, wakes `select` and raises `Ziti::Error` after | 1 s | 65 s |

After a lost service the contract is the same: one `Ziti::Error` that names the service, then nothing more
wakes `select`. A controller or router restart needs no app restart: the SDK rebinds on its own, and in
one run a dial worked again 28 seconds after the restart.

## Development

```sh
bundle install
bundle exec rake test
```

On JRuby, `rake test` first runs `rake jars`, which vendors the SDK jars into `lib/ziti/jars` (ignored by git)
and rewrites `ziti-jars.lock`. The gemspec builds a different gem on each engine, so delete `Gemfile.lock` when you switch
between CRuby and JRuby. The libziti unit tests and the Puma cluster test run on CRuby only.

The integration tests need the `ziti` CLI on `PATH`. They skip with a message when it is missing.
They start `ziti edge quickstart` on free loopback ports with a temporary `HOME`, create identities
and a service, and stop everything when the suite ends.

## Release

Bump `Ziti::VERSION`, commit, then run under CRuby:

```sh
bundle exec rake build
```

It builds `pkg/ziti-<version>.gem` and `pkg/ziti-<version>-java.gem` from HEAD. The java gem is built with
`rvm jruby-10.1.3.1 do` (set `JRUBY` for another rvm JRuby) and `JAVA_HOME` from sdkman unless you set it.
The task then prints the `gem push` and `git tag` commands. Run them yourself: the gem requires MFA, so
`gem push` asks for your one-time code.

## License

Apache-2.0, like ziti-sdk-c.
